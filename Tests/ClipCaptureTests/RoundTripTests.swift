import AppKit
import Testing
import Foundation
import ClipCore
import ClipStorage
import ClipCapture

/// Round-trip com NSPasteboard de verdade, mas em pasteboards PRIVADOS (nunca o `.general` do usuário).
@Suite("Round-trip de blob bruto — recolar = mesmas UTIs e bytes", .serialized)
struct RoundTripTests {
    func privatePasteboard() -> NSPasteboard { NSPasteboard(name: NSPasteboard.Name("app.clip.tests.\(UUID().uuidString)")) }

    @Test func realPasteboardWriteThenReadKeepsUTIsOrderAndBytes() throws {
        let pb = privatePasteboard()
        defer { pb.releaseGlobally() }
        var tiffLike = Data(count: 200_000)
        for i in 0..<tiffLike.count { tiffLike[i] = UInt8(truncatingIfNeeded: i &* 13) }
        let reps = [
            RawRepresentation(itemIndex: 0, typeOrder: 0, uti: "public.html", data: Data("<b>oi</b>".utf8)),
            RawRepresentation(itemIndex: 0, typeOrder: 1, uti: "com.vendor.proprietary-blob", data: Data([0, 255, 1, 254])),
            RawRepresentation(itemIndex: 0, typeOrder: 2, uti: "public.utf8-plain-text", data: Data("oi".utf8)),
            RawRepresentation(itemIndex: 1, typeOrder: 0, uti: "public.png", data: pngBytes),
            RawRepresentation(itemIndex: 1, typeOrder: 1, uti: "public.tiff", data: tiffLike),
        ]
        PasteboardWriter(pb).write(reps)
        let back = SystemPasteboard(pb).readRepresentations()
        #expect(back.map(\.uti) == reps.map(\.uti))
        #expect(back.map(\.itemIndex) == reps.map(\.itemIndex))
        #expect(back.map(\.data) == reps.map(\.data))
    }

    @Test func fullChainCaptureStoreAndRepasteIsIdentical() throws {
        let source = privatePasteboard(), target = privatePasteboard()
        defer { source.releaseGlobally(); target.releaseGlobally() }
        let paths = tempPaths()
        defer { try? FileManager.default.removeItem(at: paths.root) }
        let repo = try ClipRepository(paths: paths, inlineThreshold: 1024) // força blob em disco
        let pipeline = CapturePipeline(repository: repo)

        let original = [
            RawRepresentation(itemIndex: 0, typeOrder: 0, uti: "com.adobe.pdf", data: pdfBytes + Data(count: 4_000)),
            RawRepresentation(itemIndex: 0, typeOrder: 1, uti: "com.figma.clipboard-like", data: Data((0..<3000).map { UInt8($0 % 251) })),
        ]
        PasteboardWriter(source).write(original)
        guard case .stored(let item, _) = pipeline.process(SystemPasteboard(source), source: SourceApp(bundleID: "com.apple.Preview", name: "Preview")) else {
            Issue.record("não capturou"); return
        }
        #expect(item.kind == .pdf)
        let stored = try repo.representations(of: item.id)
        PasteboardWriter(target).write(stored)
        let pasted = SystemPasteboard(target).readRepresentations()
        #expect(pasted.map(\.uti) == original.map(\.uti))
        #expect(pasted.map(\.data) == original.map(\.data))
        #expect(ContentHasher.sha256Hex(pasted[0].data) == ContentHasher.sha256Hex(original[0].data))
    }

    @Test func realPasteboardPrivacyTypesBlockCaptureOfRealSecrets() throws {
        let pb = privatePasteboard()
        defer { pb.releaseGlobally() }
        let paths = tempPaths()
        defer { try? FileManager.default.removeItem(at: paths.root) }
        let repo = try ClipRepository(paths: paths)
        let pipeline = CapturePipeline(repository: repo)
        let item = NSPasteboardItem()
        item.setString("hunter2", forType: .string)
        item.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        pb.clearContents()
        pb.writeObjects([item])
        guard case .skipped(.privacy(.concealed)) = pipeline.process(SystemPasteboard(pb), source: SourceApp(bundleID: "com.apple.Safari", name: "Safari")) else {
            Issue.record("concealed deveria ser barrado"); return
        }
        #expect(try repo.count() == 0)
    }
}
