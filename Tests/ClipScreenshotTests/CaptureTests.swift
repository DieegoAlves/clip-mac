import Testing
import Foundation
import AppKit
import ImageIO
import ClipCore
import ClipStorage
@testable import ClipScreenshot

private func tempPaths() -> StoragePaths {
    StoragePaths(root: FileManager.default.temporaryDirectory.appendingPathComponent("clip-shot-\(UUID().uuidString)", isDirectory: true))
}

/// PNG sintético: fundo de uma cor + texto grande (para o OCR ler).
private func makePNG(width: Int = 800, height: Int = 240, text: String? = nil, seed: UInt8 = 0) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor(calibratedWhite: 1, alpha: 1).setFill()
    NSRect(x: 0, y: 0, width: width, height: height).fill()
    NSColor(calibratedRed: CGFloat(seed) * 40 / 255, green: 0.2, blue: 0.5, alpha: 1).setFill()
    NSRect(x: 0, y: 0, width: 20, height: 20).fill() // varia o hash por semente
    if let text {
        (text as NSString).draw(at: NSPoint(x: 30, y: 80), withAttributes: [
            .font: NSFont.systemFont(ofSize: 72, weight: .bold), .foregroundColor: NSColor.black,
        ])
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

@Suite("Capturas de tela — histórico, dedupe, OCR e teto")
struct CaptureTests {
    @Test func captureEntersHistoryAsMarkedImage() throws {
        let paths = tempPaths(); defer { try? FileManager.default.removeItem(at: paths.root) }
        let repo = try ClipRepository(paths: paths)
        let store = CaptureStore(repository: repo)
        let s = try store.store(png: makePNG())
        #expect(!s.wasDuplicate)
        #expect(s.item.kind == .image && s.item.primaryUTI == "public.png")
        #expect(CaptureSource.isCapture(s.item))
        #expect(try repo.count() == 1)
        let reps = try repo.representations(of: s.item.id)
        #expect(reps.count == 1 && reps[0].data == s.representation.data)
        #expect(try repo.search("captura").map(\.id) == [s.item.id]) // origem “Captura” está no FTS
    }

    @Test func sameCaptureTwiceDedupes() throws {
        let paths = tempPaths(); defer { try? FileManager.default.removeItem(at: paths.root) }
        let repo = try ClipRepository(paths: paths)
        let store = CaptureStore(repository: repo)
        let png = makePNG()
        let a = try store.store(png: png)
        let b = try store.store(png: png)
        #expect(b.wasDuplicate && b.item.id == a.item.id)
        #expect(try repo.count() == 1)
    }

    @Test func hashMatchesWhatTheClipboardMonitorWouldComputeSoNoDuplicate() throws {
        // O monitor lê do pasteboard só o PNG (escrevemos só PNG): mesmo hash → mesmo item, nunca um segundo.
        let paths = tempPaths(); defer { try? FileManager.default.removeItem(at: paths.root) }
        let repo = try ClipRepository(paths: paths)
        let png = makePNG()
        let a = try CaptureStore(repository: repo).store(png: png)
        let monitorRep = RawRepresentation(itemIndex: 0, typeOrder: 0, uti: PasteboardTypes.png, data: png)
        let monitorDraft = ClipBuilder.makeDraft(from: [monitorRep], source: SourceApp(bundleID: "com.apple.screencaptureui", name: "screencaptureui"))!
        let r = try repo.insertOrBump(monitorDraft)
        #expect(r.wasDuplicate && r.item.id == a.item.id)
        #expect(try repo.count() == 1)
    }

    @Test func ocrTextBecomesSearchableAndClearable() throws {
        let paths = tempPaths(); defer { try? FileManager.default.removeItem(at: paths.root) }
        let repo = try ClipRepository(paths: paths)
        let s = try CaptureStore(repository: repo).store(png: makePNG())
        #expect(try repo.search("girassol").isEmpty)
        try repo.setRecognizedText("recibo do girassol azul", for: s.item.id)
        #expect(try repo.search("girassol").map(\.id) == [s.item.id])
        #expect(try repo.item(id: s.item.id)?.previewText == "recibo do girassol azul")
        try repo.setRecognizedText("", for: s.item.id)
        #expect(try repo.search("girassol").isEmpty)
    }

    @Test func visionReadsTextOnDemand() throws {
        let text = try TextRecognizer.recognize(data: makePNG(width: 900, height: 240, text: "Clip OCR 2026"))
        #expect(text.lowercased().contains("clip"))
    }

    @Test func notAnImageIsRejected() throws {
        let paths = tempPaths(); defer { try? FileManager.default.removeItem(at: paths.root) }
        let store = CaptureStore(repository: try ClipRepository(paths: paths))
        #expect(throws: CaptureStore.StoreError.notAnImage) { try store.store(png: Data("não sou png".utf8)) }
    }

    @Test func oversizedPNGIsReencodedAndLimitIsEnforced() throws {
        let paths = tempPaths(); defer { try? FileManager.default.removeItem(at: paths.root) }
        let repo = try ClipRepository(paths: paths)
        var policy = CaptureStoragePolicy()
        policy.pngKeepLimit = 1 // força o reencode
        let store = CaptureStore(repository: repo, policy: policy)
        let big = makePNG(width: 1600, height: 900, text: "grande")
        let s = try store.store(png: big)
        #expect(s.item.primaryUTI == "public.jpeg" && s.representation.data.count < big.count)
        store.maxItemBytes = 10
        do { _ = try store.store(png: makePNG(seed: 9)); Issue.record("deveria recusar") }
        catch CaptureStore.StoreError.tooLarge { /* esperado */ }
    }

    @Test func budgetEvictsOldestUnpinnedAndKeepsNewest() throws {
        let paths = tempPaths(); defer { try? FileManager.default.removeItem(at: paths.root) }
        let repo = try ClipRepository(paths: paths)
        var policy = CaptureStoragePolicy()
        let one = makePNG(seed: 1)
        policy.budgetBytes = Int64(one.count) * 2 + 10 // cabem ~2
        let store = CaptureStore(repository: repo, policy: policy)
        let t = Date()
        let a = try store.store(png: makePNG(seed: 1), now: t)
        let pinned = try store.store(png: makePNG(seed: 2), now: t + 1)
        let board = try repo.createPinboard(name: "x")
        try repo.pin(item: pinned.item.id, to: board.id)
        let c = try store.store(png: makePNG(seed: 3), now: t + 2)
        let d = try store.store(png: makePNG(seed: 4), now: t + 3)
        let ids = Set(try repo.recent().map(\.id))
        #expect(!ids.contains(a.item.id))          // a mais antiga saiu
        #expect(ids.contains(pinned.item.id))       // fixada nunca sai
        #expect(ids.contains(d.item.id))            // a nova nunca sai
        _ = c
    }

    @Test func nonCaptureItemsAreNeverEvicted() throws {
        let paths = tempPaths(); defer { try? FileManager.default.removeItem(at: paths.root) }
        let repo = try ClipRepository(paths: paths)
        let reps = [RawRepresentation(itemIndex: 0, typeOrder: 0, uti: PasteboardTypes.png, data: makePNG(seed: 50))]
        let copied = try repo.insertOrBump(ClipBuilder.makeDraft(from: reps, source: SourceApp(bundleID: "com.apple.Preview", name: "Preview"))!)
        var policy = CaptureStoragePolicy(); policy.budgetBytes = 1
        let store = CaptureStore(repository: repo, policy: policy)
        _ = try store.store(png: makePNG(seed: 51))
        #expect(try repo.item(id: copied.item.id) != nil)
    }
}

@Suite("Atalhos e política de captura (puro)")
struct CapturePolicyTests {
    @Test func defaultsDoNotCollideWithSystemShortcuts() {
        for m in CaptureMode.allCases {
            #expect(!CaptureShortcutStore.isSystemScreenshotShortcut(m.defaultShortcut))
            #expect(m.defaultShortcut.isValid)
        }
        #expect(Set(CaptureMode.allCases.map { $0.defaultShortcut.stored }).count == 3)
        #expect(CaptureShortcutStore.isSystemScreenshotShortcut(KeyShortcut(keyCode: 21, modifiers: KeyShortcut.cmdKey | KeyShortcut.shiftKey))) // ⇧⌘4
    }

    @Test func validationRejectsSystemPanelAndDuplicates() {
        let d = UserDefaults(suiteName: "clip-test-\(UUID().uuidString)")!
        let s = CaptureShortcutStore(d)
        let panel = KeyShortcut.default
        #expect(s.validate(KeyShortcut(keyCode: 20, modifiers: KeyShortcut.cmdKey | KeyShortcut.shiftKey), for: .area, panel: panel) != nil)
        #expect(s.validate(panel, for: .area, panel: panel) != nil)
        #expect(s.validate(CaptureMode.window.defaultShortcut, for: .area, panel: panel) != nil)
        #expect(s.validate(KeyShortcut(keyCode: 0, modifiers: KeyShortcut.cmdKey | KeyShortcut.controlKey), for: .area, panel: panel) == nil)
        let custom = KeyShortcut(keyCode: 0, modifiers: KeyShortcut.cmdKey | KeyShortcut.controlKey)
        s.set(custom, for: .area)
        #expect(s.shortcut(for: .area) == custom)
        s.reset(.area)
        #expect(s.shortcut(for: .area) == CaptureMode.area.defaultShortcut)
    }

    @Test func screencaptureArguments() {
        #expect(CaptureMode.area.screencaptureArguments.contains("-s"))
        #expect(CaptureMode.window.screencaptureArguments.contains("-W"))
        #expect(!CaptureMode.fullScreen.screencaptureArguments.contains("-i"))
    }

    @Test func evictionsPickOldestUntilUnderBudgetAndSpareProtected() {
        var p = CaptureStoragePolicy(); p.budgetBytes = 100
        let ids = (0..<4).map { _ in UUID() }
        let list = ids.map { (id: $0, bytes: Int64(40)) }
        #expect(p.evictions(totalBytes: 160, oldestFirst: list, protecting: nil) == [ids[0], ids[1]])
        #expect(p.evictions(totalBytes: 160, oldestFirst: list, protecting: ids[0]) == [ids[1], ids[2]])
        #expect(p.evictions(totalBytes: 90, oldestFirst: list).isEmpty)
        #expect(p.plan(pngBytes: 1024) == .keepPNG && p.plan(pngBytes: 9 * 1024 * 1024) == .reencodeJPEG)
    }

    @Test func recognizedTextNormalizeAndTruncate() {
        #expect(RecognizedText.normalize(lines: ["  a ", "", "b"]) == "a\nb")
        #expect(RecognizedText.normalize(lines: [String(repeating: "x", count: 20_000)]).utf8.count <= RecognizedText.maxBytes)
    }
}

@Suite("Anotações")
struct AnnotationTests {
    @Test func arrowHeadGeometry() {
        let (l, r) = Annotation.arrowHead(from: .zero, to: CGPoint(x: 100, y: 0), size: 20)!
        #expect(l.x < 100 && r.x < 100 && abs(l.y + r.y) < 0.001) // simétrica, atrás da ponta
        #expect(Annotation.arrowHead(from: .zero, to: .zero, size: 20) == nil)
    }

    @Test func normalizedRectClampsAndAcceptsAnyDirection() {
        let r = Annotation.normalizedRect(from: CGPoint(x: 90, y: 90), to: CGPoint(x: -10, y: 20), within: CGSize(width: 80, height: 100))
        #expect(r == CGRect(x: 0, y: 20, width: 80, height: 70))
    }

    @Test func pixelateChangesOnlyTheRegionAndRenderKeepsSize() throws {
        // Base: metade esquerda branca, metade direita preta; pixelizar a região da borda mistura só ali.
        let png = makePNG(width: 200, height: 100, text: "AB")
        let src = CGImageSourceCreateWithData(png as CFData, nil)!
        let base = CGImageSourceCreateImageAtIndex(src, 0, nil)!
        let out = try #require(AnnotationRenderer.renderPNG(base: base, annotations: [.pixelate(CGRect(x: 20, y: 20, width: 150, height: 60)), .rectangle(CGRect(x: 5, y: 5, width: 40, height: 20)), .arrow(from: CGPoint(x: 10, y: 90), to: CGPoint(x: 150, y: 90)), .text(at: CGPoint(x: 100, y: 5), "ok")]))
        let size = try #require(CaptureStore.pixelSize(of: out))
        #expect(size == CGSize(width: 200, height: 100))
        #expect(out != png)
        let none = try #require(AnnotationRenderer.renderPNG(base: base, annotations: []))
        let a = NSBitmapImageRep(data: none)!, b = NSBitmapImageRep(data: out)!
        // canto inferior direito, longe das anotações, idêntico
        #expect(a.colorAt(x: 195, y: 5) == b.colorAt(x: 195, y: 5))
    }
}
