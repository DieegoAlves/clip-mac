import AppKit
import ImageIO
import PDFKit
import QuickLookThumbnailing
import UniformTypeIdentifiers
import ClipCore
import ClipStorage

/// Thumbnail pronto para exibir (+ dimensões do original, quando conhecidas).
public final class Thumbnail: @unchecked Sendable {
    public let image: CGImage
    public let originalPixels: CGSize?
    init(image: CGImage, originalPixels: CGSize?) {
        self.image = image
        self.originalPixels = originalPixels
    }
    var cost: Int { image.width * image.height * 4 }
}

/// Gate de concorrência: no máximo N gerações simultâneas (plano: concorrência 1–2, baixa prioridade).
actor ConcurrencyGate {
    private let limit: Int
    private var running = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []
    init(limit: Int) { self.limit = limit }
    func acquire() async {
        if running < limit { running += 1; return }
        await withCheckedContinuation { waiters.append($0) }
    }
    func release() {
        if waiters.isEmpty { running -= 1 } else { waiters.removeFirst().resume() }
    }
}

/// Thumbnails dos cards (plano 3.14.2): NSCache com teto de custo → cache em disco (JPEG 512 px, LRU) →
/// geração sob demanda: imagem por ImageIO (downsample sem decodificar o original), PDF e documentos por
/// QuickLookThumbnailing (processo do sistema), PDFKit só como fallback. Só os cards visíveis pedem.
public final class ThumbnailLoader: @unchecked Sendable {
    public static let maxPixel = 512
    private let repository: ClipRepository
    var repositoryForPreview: ClipRepository { repository }
    private let disk: ThumbnailStore
    private let memory = NSCache<NSString, Thumbnail>()
    private let gate = ConcurrencyGate(limit: 2)
    private let failedLock = NSLock()
    private var failed = Set<String>()
    private let tmpDir: URL

    public init(repository: ClipRepository, disk: ThumbnailStore) {
        self.repository = repository
        self.disk = disk
        memory.totalCostLimit = 28 * 1024 * 1024
        memory.countLimit = 120
        tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("ClipThumbTmp-\(getpid())", isDirectory: true)
    }

    /// Solta tudo que está em RAM (painel fechado / pressão de memória). O disco permanece.
    public func releaseMemory() {
        memory.removeAllObjects()
        failedLock.withLock { failed.removeAll() }
        try? FileManager.default.removeItem(at: tmpDir)
    }

    public func cachedThumbnail(for item: ClipItem) -> Thumbnail? { memory.object(forKey: item.contentHash as NSString) }

    public func thumbnail(for item: ClipItem) async -> Thumbnail? {
        let key = item.contentHash
        if let hit = memory.object(forKey: key as NSString) { return hit }
        let known = failedLock.withLock { failed.contains(key) }
        if known { return nil }
        await gate.acquire()
        defer { Task { await gate.release() } }
        if Task.isCancelled { return nil }
        if let hit = memory.object(forKey: key as NSString) { return hit }

        var result: Thumbnail?
        if let data = disk.data(for: key) { result = Self.decodeStored(data) }
        if result == nil {
            result = await generate(for: item)
            if let r = result, let jpeg = Self.encodeJPEG(r) { disk.store(jpeg, for: key) }
        }
        guard let result else {
            failedLock.withLock { _ = failed.insert(key) }
            return nil
        }
        memory.setObject(result, forKey: key as NSString, cost: result.cost)
        return result
    }

    // MARK: - Geração

    private func generate(for item: ClipItem) async -> Thumbnail? {
        switch item.kind {
        case .image: return imageThumbnail(item)
        case .pdf: return await pdfThumbnail(item)
        case .document: return await fileThumbnail(item)
        default: return nil
        }
    }

    private func fileURLs(_ item: ClipItem) -> [URL] {
        let srcs = (try? repository.sources(of: item.id) { $0 == PasteboardTypes.fileURL }) ?? []
        return srcs.compactMap { s -> URL? in
            guard case .inline(let d) = s.location, let str = String(data: d, encoding: .utf8),
                  let url = URL(string: str.trimmingCharacters(in: .whitespacesAndNewlines)), url.isFileURL else { return nil }
            return url
        }
    }

    private func imageThumbnail(_ item: ClipItem) -> Thumbnail? {
        let srcs = (try? repository.sources(of: item.id) { PasteboardTypes.imageTypes.contains($0) }) ?? []
        let preferred = [PasteboardTypes.png, PasteboardTypes.jpeg, PasteboardTypes.heic, PasteboardTypes.tiff]
        let ordered = srcs.sorted { (preferred.firstIndex(of: $0.uti) ?? 9) < (preferred.firstIndex(of: $1.uti) ?? 9) }
        for s in ordered {
            let opts = [kCGImageSourceShouldCache: false] as CFDictionary
            let source: CGImageSource?
            switch s.location {
            case .inline(let d): source = CGImageSourceCreateWithData(d as CFData, opts)
            case .blob(let url): source = CGImageSourceCreateWithURL(url as CFURL, opts)
            }
            if let source, let t = Self.downsample(source) { return t }
        }
        for url in fileURLs(item) where FileManager.default.fileExists(atPath: url.path) {
            if let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
               let t = Self.downsample(source) { return t }
        }
        return nil
    }

    private func pdfThumbnail(_ item: ClipItem) async -> Thumbnail? {
        // (ii) arquivo .pdf copiado no Finder
        for url in fileURLs(item) where FileManager.default.fileExists(atPath: url.path) {
            if let t = await Self.quickLook(url) { return t }
        }
        // (i) página/seleção de PDF: bytes com `com.adobe.pdf` (blob em disco ou inline)
        guard let src = ((try? repository.sources(of: item.id) { $0 == PasteboardTypes.pdf }) ?? []).first else { return nil }
        let file: URL
        var temp: URL?
        switch src.location {
        case .inline(let d):
            file = try! makeTemp(named: item.contentHash + ".pdf")
            guard (try? d.write(to: file)) != nil else { return nil }
            temp = file
        case .blob(let blob):
            // O blob não tem extensão: um hard link com `.pdf` dá ao QuickLook o tipo certo sem copiar bytes.
            file = try! makeTemp(named: item.contentHash + ".pdf")
            try? FileManager.default.removeItem(at: file)
            if (try? FileManager.default.linkItem(at: blob, to: file)) == nil {
                guard (try? FileManager.default.copyItem(at: blob, to: file)) != nil else { return nil }
            }
            temp = file
        }
        defer { if let temp { try? FileManager.default.removeItem(at: temp) } }
        if let t = await Self.quickLook(file) { return t }
        return Self.pdfKitFirstPage(file) // fallback
    }

    private func fileThumbnail(_ item: ClipItem) async -> Thumbnail? {
        for url in fileURLs(item) where FileManager.default.fileExists(atPath: url.path) {
            if let t = await Self.quickLook(url) { return t }
        }
        return nil
    }

    private func makeTemp(named: String) throws -> URL {
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        return tmpDir.appendingPathComponent(named)
    }

    // MARK: - Primitivas (estáticas, testáveis)

    /// ImageIO: decodifica só o necessário (thumbnail ≤ 512 px), nunca a imagem inteira em cache.
    static func downsample(_ source: CGImageSource, maxPixel: Int = ThumbnailLoader.maxPixel) -> Thumbnail? {
        var original: CGSize?
        if let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int {
            original = CGSize(width: w, height: h)
        }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true, // só o thumbnail; o original não é retido
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, opts as CFDictionary) else { return nil }
        return Thumbnail(image: cg, originalPixels: original)
    }

    static func quickLook(_ url: URL, maxPixel: Int = ThumbnailLoader.maxPixel) async -> Thumbnail? {
        let req = QLThumbnailGenerator.Request(
            fileAt: url, size: CGSize(width: maxPixel, height: maxPixel), scale: 1, representationTypes: .thumbnail)
        guard let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: req) else { return nil }
        return Thumbnail(image: rep.cgImage, originalPixels: nil)
    }

    static func pdfKitFirstPage(_ url: URL, maxPixel: Int = ThumbnailLoader.maxPixel) -> Thumbnail? {
        guard let doc = PDFDocument(url: url), let page = doc.page(at: 0) else { return nil }
        let img = page.thumbnail(of: CGSize(width: maxPixel, height: maxPixel), for: .mediaBox)
        guard let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        return Thumbnail(image: cg, originalPixels: nil)
    }

    /// JPEG ~0,7 sobre fundo branco (transparência vira branco); dimensões originais vão no Exif.
    static func encodeJPEG(_ t: Thumbnail) -> Data? {
        let cg = t.image
        guard let ctx = CGContext(data: nil, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        guard let flat = ctx.makeImage() else { return nil }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        var props: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.7]
        if let o = t.originalPixels {
            props[kCGImagePropertyExifDictionary] = [kCGImagePropertyExifPixelXDimension: Int(o.width),
                                                     kCGImagePropertyExifPixelYDimension: Int(o.height)]
        }
        CGImageDestinationAddImage(dest, flat, props as CFDictionary)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }

    static func decodeStored(_ data: Data) -> Thumbnail? {
        guard let src = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let cg = CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        else { return nil }
        var original: CGSize?
        if let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
           let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any],
           let w = exif[kCGImagePropertyExifPixelXDimension] as? Int, let h = exif[kCGImagePropertyExifPixelYDimension] as? Int {
            original = CGSize(width: w, height: h)
        }
        return Thumbnail(image: cg, originalPixels: original)
    }
}

/// Ícone do app de origem (32 pt), em cache pequeno.
@MainActor
public enum AppIcons {
    private static let cache = NSCache<NSString, NSImage>()

    public static func icon(forBundleID id: String?) -> NSImage? {
        guard let id else { return nil }
        if let hit = cache.object(forKey: id as NSString) { return hit }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
        let img = NSWorkspace.shared.icon(forFile: url.path)
        img.size = NSSize(width: 32, height: 32)
        cache.setObject(img, forKey: id as NSString)
        return img
    }

    public static func icon(forFileType uti: String?) -> NSImage {
        let type = uti.flatMap { UTType($0) } ?? .data
        let img = NSWorkspace.shared.icon(for: type)
        img.size = NSSize(width: 64, height: 64)
        return img
    }

    public static func clear() { cache.removeAllObjects() }
}
