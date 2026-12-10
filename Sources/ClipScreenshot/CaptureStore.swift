import Foundation
import ImageIO
import UniformTypeIdentifiers
import ClipCore
import ClipStorage

/// Lógica de gravar uma captura no histórico (sem UI): compressão, item novo, dedupe e teto de espaço.
public final class CaptureStore: @unchecked Sendable {
    public struct Stored: Sendable {
        public var item: ClipItem
        public var representation: RawRepresentation
        public var wasDuplicate: Bool
        public var evicted: Int
    }
    public enum StoreError: Error, Equatable { case notAnImage, tooLarge(Int) }

    private let repository: ClipRepository
    public var policy: CaptureStoragePolicy
    public var maxItemBytes: Int64

    public init(repository: ClipRepository, policy: CaptureStoragePolicy = CaptureStoragePolicy(), maxItemBytes: Int64 = 200 * 1024 * 1024) {
        self.repository = repository
        self.policy = policy
        self.maxItemBytes = maxItemBytes
    }

    /// PNG grande demais é reencodado em JPEG; acima do limite por item é recusado.
    public func prepare(png: Data) throws -> (data: Data, uti: String) {
        guard Self.pixelSize(of: png) != nil else { throw StoreError.notAnImage }
        var data = png, uti = PasteboardTypes.png
        if policy.plan(pngBytes: png.count) == .reencodeJPEG, let jpeg = Self.jpeg(from: png, quality: policy.jpegQuality), jpeg.count < png.count {
            data = jpeg
            uti = PasteboardTypes.jpeg
        }
        guard Int64(data.count) <= maxItemBytes else { throw StoreError.tooLarge(data.count) }
        return (data, uti)
    }

    @discardableResult
    public func store(png: Data, now: Date = Date()) throws -> Stored {
        let (data, uti) = try prepare(png: png)
        // Mesma forma de representação que o monitor leria do pasteboard → o hash coincide e nunca duplica.
        let rep = RawRepresentation(itemIndex: 0, typeOrder: 0, uti: uti, data: data)
        let item = ClipItem(
            createdAt: now, lastUsedAt: now, kind: .image, primaryUTI: uti,
            contentHash: ContentHasher.dedupHash(for: [rep], kind: .image),
            sourceBundleID: CaptureSource.bundleID, sourceName: CaptureSource.name, byteSize: Int64(data.count)
        )
        let result = try repository.insertOrBump(ClipDraft(item: item, representations: [rep]), now: now)
        let evicted = try enforceBudget(protecting: result.item.id)
        return Stored(item: result.item, representation: rep, wasDuplicate: result.wasDuplicate, evicted: evicted)
    }

    func enforceBudget(protecting id: UUID) throws -> Int {
        let total = try repository.captureBytes()
        let victims = policy.evictions(totalBytes: total, oldestFirst: try repository.evictableCaptures(), protecting: id)
        for v in victims { try repository.purge(id: v) }
        return victims.count
    }

    // MARK: ImageIO (sem decodificar o bitmap inteiro para ler o tamanho)

    public static func pixelSize(of data: Data) -> CGSize? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return CGSize(width: w, height: h)
    }

    static func jpeg(from data: Data, quality: Double) -> Data? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, img, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }
}
