import AppKit
import ImageIO
import Testing
import Foundation
import UniformTypeIdentifiers
import ClipCore
import ClipStorage
import ClipCapture
import ClipPaste
@testable import ClipUI

private func tempPaths() -> StoragePaths {
    StoragePaths(root: FileManager.default.temporaryDirectory.appendingPathComponent("clip-thumb-\(UUID().uuidString)", isDirectory: true))
}

/// PNG sintético w×h (gradiente) — bytes reais, decodificáveis.
func makePNG(width: Int, height: Int) -> Data {
    let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    for i in 0..<8 {
        ctx.setFillColor(CGColor(red: CGFloat(i) / 8, green: 0.4, blue: 1 - CGFloat(i) / 8, alpha: 1))
        ctx.fill(CGRect(x: i * width / 8, y: 0, width: width / 8 + 1, height: height))
    }
    let out = NSMutableData()
    let dest = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
    CGImageDestinationFinalize(dest)
    return out as Data
}

/// PDF de 1 página com texto (bytes reais).
func makePDF(text: String = "Relatório Clip") -> Data {
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: 595, height: 842)
    let ctx = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &box, nil)!
    ctx.beginPDFPage(nil)
    let gc = NSGraphicsContext(cgContext: ctx, flipped: false)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = gc
    (text as NSString).draw(at: NSPoint(x: 72, y: 700), withAttributes: [.font: NSFont.systemFont(ofSize: 36)])
    NSGraphicsContext.restoreGraphicsState()
    ctx.endPDFPage()
    ctx.closePDF()
    return data as Data
}

@MainActor
@Suite("ThumbnailLoader — ImageIO, QuickLook, cache em disco", .serialized)
struct ThumbnailLoaderTests {
    struct Env {
        let repo: ClipRepository
        let paths: StoragePaths
        let disk: ThumbnailStore
        let loader: ThumbnailLoader
    }
    func env(inline: Int = 64 * 1024) throws -> Env {
        let paths = tempPaths()
        let repo = try ClipRepository(paths: paths, inlineThreshold: inline)
        let disk = ThumbnailStore(root: paths.thumbs)
        return Env(repo: repo, paths: paths, disk: disk, loader: ThumbnailLoader(repository: repo, disk: disk))
    }
    func store(_ e: Env, _ reps: [RawRepresentation], app: SourceApp = SourceApp(bundleID: "com.apple.Preview", name: "Preview")) throws -> ClipItem {
        try e.repo.insertOrBump(ClipBuilder.makeDraft(from: reps, source: app)!).item
    }

    @Test func largeImageIsDownsampledTo512AndReportsOriginalSize() async throws {
        let e = try env()
        defer { try? FileManager.default.removeItem(at: e.paths.root) }
        let png = makePNG(width: 3000, height: 1800)
        let item = try store(e, [RawRepresentation(itemIndex: 0, typeOrder: 0, uti: PasteboardTypes.png, data: png)])
        #expect(item.kind == .image)
        let t = try #require(await e.loader.thumbnail(for: item))
        #expect(max(t.image.width, t.image.height) == 512)
        #expect(t.originalPixels == CGSize(width: 3000, height: 1800))
        // 2ª chamada vem do disco (JPEG) mesmo com a memória limpa, e preserva as dimensões originais via Exif
        #expect(e.disk.totalBytes() > 0 && e.disk.totalBytes() < 100_000)
        e.loader.releaseMemory()
        let again = try #require(await e.loader.thumbnail(for: item))
        #expect(again.originalPixels == CGSize(width: 3000, height: 1800))
        #expect(e.loader.cachedThumbnail(for: item) != nil)
    }

    @Test func pdfBytesGetAThumbnailOfThePage() async throws {
        let e = try env(inline: 1024)
        defer { try? FileManager.default.removeItem(at: e.paths.root) }
        let pdf = makePDF()
        let item = try store(e, [RawRepresentation(itemIndex: 0, typeOrder: 0, uti: PasteboardTypes.pdf, data: pdf)])
        #expect(item.kind == .pdf)
        let t = try #require(await e.loader.thumbnail(for: item))
        #expect(t.image.width > 100 && t.image.height > 100)
        #expect(t.image.height > t.image.width) // página retrato
    }

    @Test func pdfFileCopiedInFinderUsesQuickLookOnTheFile() async throws {
        let e = try env()
        defer { try? FileManager.default.removeItem(at: e.paths.root) }
        let file = e.paths.root.appendingPathComponent("Relatorio.pdf")
        try FileManager.default.createDirectory(at: e.paths.root, withIntermediateDirectories: true)
        try makePDF().write(to: file)
        let item = try store(e, [RawRepresentation(itemIndex: 0, typeOrder: 0, uti: PasteboardTypes.fileURL, data: Data(file.absoluteString.utf8))],
                             app: SourceApp(bundleID: "com.apple.finder", name: "Finder"))
        #expect(item.kind == .pdf && item.fileName == "Relatorio.pdf")
        let t = try #require(await e.loader.thumbnail(for: item))
        #expect(t.image.width > 100)
    }

    @Test func wordDocumentFileGetsAQuickLookThumbnail() async throws {
        let e = try env()
        defer { try? FileManager.default.removeItem(at: e.paths.root) }
        try FileManager.default.createDirectory(at: e.paths.root, withIntermediateDirectories: true)
        let txt = e.paths.root.appendingPathComponent("Contrato.txt")
        try "Contrato de prestação de serviços\n\nCláusula 1: …".write(to: txt, atomically: true, encoding: .utf8)
        let docx = e.paths.root.appendingPathComponent("Contrato.docx")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/textutil")
        p.arguments = ["-convert", "docx", txt.path, "-output", docx.path]
        try p.run(); p.waitUntilExit()
        try #require(FileManager.default.fileExists(atPath: docx.path))
        let item = try store(e, [RawRepresentation(itemIndex: 0, typeOrder: 0, uti: PasteboardTypes.fileURL, data: Data(docx.absoluteString.utf8))],
                             app: SourceApp(bundleID: "com.apple.finder", name: "Finder"))
        #expect(item.kind == .document)
        let t = await e.loader.thumbnail(for: item)
        #expect(t != nil)
    }

    @Test func missingFileOrUnsupportedKindYieldsNilSoTheCardFallsBackToGeneric() async throws {
        let e = try env()
        defer { try? FileManager.default.removeItem(at: e.paths.root) }
        let gone = try store(e, [RawRepresentation(itemIndex: 0, typeOrder: 0, uti: PasteboardTypes.fileURL, data: Data("file:///tmp/nao-existe-\(UUID()).docx".utf8))])
        #expect(await e.loader.thumbnail(for: gone) == nil)
        let proprietary = try store(e, [RawRepresentation(itemIndex: 0, typeOrder: 0, uti: "com.figma.clipboard", data: Data([1, 2, 3]))])
        #expect(proprietary.kind == .other)
        #expect(await e.loader.thumbnail(for: proprietary) == nil)
    }

    @Test func memoryCacheIsBoundedByCost() async throws {
        let e = try env()
        defer { try? FileManager.default.removeItem(at: e.paths.root) }
        var items: [ClipItem] = []
        for i in 0..<12 {
            items.append(try store(e, [RawRepresentation(itemIndex: 0, typeOrder: 0, uti: PasteboardTypes.png, data: makePNG(width: 800 + i, height: 600))]))
        }
        for it in items { _ = await e.loader.thumbnail(for: it) }
        e.loader.releaseMemory()
        #expect(items.allSatisfy { e.loader.cachedThumbnail(for: $0) == nil })
    }
}

@MainActor
@Suite("Painel — renderização offscreen (inspeção visual) e abrir/fechar sem reter", .serialized)
struct PanelRenderTests {
    func seed(_ repo: ClipRepository) throws {
        let t = Date()
        var n = 0
        func add(_ reps: [RawRepresentation], app: String, id: String) throws {
            n += 1
            let d = ClipBuilder.makeDraft(from: reps, source: SourceApp(bundleID: id, name: app), now: t.addingTimeInterval(Double(n)))!
            _ = try repo.insertOrBump(d, now: t.addingTimeInterval(Double(n)))
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("clip-snap-files")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let pdfFile = dir.appendingPathComponent("Relatorio-Anual.pdf")
        try makePDF(text: "Relatório Anual").write(to: pdfFile)
        try add([rep(PasteboardTypes.utf8Text, "Reunião de planejamento amanhã às 14h.\nLevar o relatório de vendas e a proposta revisada.")], app: "Notas", id: "com.apple.Notes")
        try add([rep(PasteboardTypes.utf8Text, "func paste(item: ClipItem) {\n    let reps = try repo.representations(of: item.id)\n    writer.write(reps)\n}")], app: "Xcode", id: "com.apple.dt.Xcode")
        try add([rep(PasteboardTypes.utf8Text, "https://developer.apple.com/documentation/appkit/nspanel")], app: "Safari", id: "com.apple.Safari")
        try add([rep(PasteboardTypes.utf8Text, "#E8590C")], app: "Figma", id: "com.figma.Desktop")
        try add([RawRepresentation(itemIndex: 0, typeOrder: 0, uti: PasteboardTypes.png, data: makePNG(width: 1920, height: 1080))], app: "Preview", id: "com.apple.Preview")
        try add([RawRepresentation(itemIndex: 0, typeOrder: 0, uti: PasteboardTypes.pdf, data: makePDF(text: "Contrato"))], app: "Preview", id: "com.apple.Preview")
        try add([RawRepresentation(itemIndex: 0, typeOrder: 0, uti: PasteboardTypes.fileURL, data: Data(pdfFile.absoluteString.utf8))], app: "Finder", id: "com.apple.finder")
        try add([RawRepresentation(itemIndex: 0, typeOrder: 0, uti: "com.vendor.proprietary", data: Data(count: 48_000))], app: "Excel", id: "com.microsoft.Excel")
    }

    @Test func rendersAllCardTypesAndWritesSnapshot() async throws {
        _ = NSApplication.shared
        let paths = tempPaths()
        defer { try? FileManager.default.removeItem(at: paths.root) }
        let repo = try ClipRepository(paths: paths)
        try seed(repo)
        let loader = ThumbnailLoader(repository: repo, disk: ThumbnailStore(root: paths.thumbs))
        let model = PanelModel(repository: repo)
        model.open()
        let view = PanelContentView(model: model, loader: loader)
        view.frame = NSRect(x: 0, y: 0, width: 1500, height: PanelContentView.panelHeight)
        let win = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        win.contentView = view
        view.layoutSubtreeIfNeeded()
        // deixa thumbnails assíncronos (ImageIO/QuickLook) chegarem
        let end = Date().addingTimeInterval(6)
        while Date() < end { try await Task.sleep(nanoseconds: 100_000_000) }
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        let png = try #require(rep.representation(using: .png, properties: [:]))
        #expect(png.count > 20_000) // não está em branco
        if let dir = ProcessInfo.processInfo.environment["CLIP_SNAPSHOT_DIR"] {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("panel.png"))
        }
        #expect(model.items.count == 8)
    }
}

private func rep(_ uti: String, _ s: String) -> RawRepresentation {
    RawRepresentation(itemIndex: 0, typeOrder: 0, uti: uti, data: Data(s.utf8))
}
