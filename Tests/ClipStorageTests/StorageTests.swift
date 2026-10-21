import Testing
import Foundation
import ClipCore
@testable import ClipStorage

private func tempPaths() -> StoragePaths {
    StoragePaths(root: FileManager.default.temporaryDirectory.appendingPathComponent("clip-tests-\(UUID().uuidString)", isDirectory: true))
}

private func rep(_ uti: String, _ s: String, item: Int = 0, order: Int = 0) -> RawRepresentation {
    RawRepresentation(itemIndex: item, typeOrder: order, uti: uti, data: Data(s.utf8))
}

private let safari = SourceApp(bundleID: "com.apple.Safari", name: "Safari")
private let preview = SourceApp(bundleID: "com.apple.Preview", name: "Preview")

private func draft(_ reps: [RawRepresentation], source: SourceApp = safari, now: Date = Date()) -> ClipDraft {
    ClipBuilder.makeDraft(from: reps, source: source, now: now)!
}

@Suite("ClipRepository — SQLite + FTS5 + blobs")
struct StorageTests {
    @Test func persistenceSurvivesReopeningTheDatabase() throws {
        let paths = tempPaths()
        defer { try? FileManager.default.removeItem(at: paths.root) }
        let reps = [rep(PasteboardTypes.html, "<b>persistente</b>", order: 0), rep(PasteboardTypes.utf8Text, "persistente", order: 1)]
        var savedID: UUID
        do {
            let repo = try ClipRepository(paths: paths)
            let r = try repo.insertOrBump(draft(reps))
            #expect(!r.wasDuplicate)
            savedID = r.item.id
            #expect(try repo.count() == 1)
        } // repo desalocado = banco fechado
        let reopened = try ClipRepository(paths: paths)
        #expect(try reopened.count() == 1)
        let item = try #require(try reopened.item(id: savedID))
        #expect(item.kind == .richText && item.previewText == "persistente" && item.sourceName == "Safari")
        #expect(try reopened.representations(of: savedID) == reps)
        #expect(try reopened.search("persist").map(\.id) == [savedID]) // FTS5 também sobrevive
    }

    @Test func duplicateBumpsExistingItemInsteadOfCreatingAnother() throws {
        let paths = tempPaths()
        defer { try? FileManager.default.removeItem(at: paths.root) }
        let repo = try ClipRepository(paths: paths)
        let t0 = Date(timeIntervalSince1970: 1_000)
        let t1 = Date(timeIntervalSince1970: 2_000)
        let first = try repo.insertOrBump(draft([rep(PasteboardTypes.utf8Text, "repetido")], now: t0), now: t0)
        let other = try repo.insertOrBump(draft([rep(PasteboardTypes.utf8Text, "outro")], now: t0 + 1), now: t0 + 1)
        let again = try repo.insertOrBump(draft([rep(PasteboardTypes.utf8Text, "  repetido \n")], now: t1), now: t1) // normalizado
        #expect(again.wasDuplicate)
        #expect(again.item.id == first.item.id)
        #expect(again.item.useCount == 2)
        #expect(again.item.createdAt == t0 && again.item.lastUsedAt == t1)
        #expect(try repo.count() == 2)
        #expect(try repo.recent().map(\.id) == [first.item.id, other.item.id]) // subiu para a frente
    }

    @Test func largeBlobRoundTripKeepsBytesUTIsAndOrder() throws {
        let paths = tempPaths()
        defer { try? FileManager.default.removeItem(at: paths.root) }
        let repo = try ClipRepository(paths: paths, inlineThreshold: 1024)
        var big = Data(count: 300_000)
        for i in 0..<big.count { big[i] = UInt8(truncatingIfNeeded: i &* 31 &+ 7) }
        let reps = [
            RawRepresentation(itemIndex: 0, typeOrder: 0, uti: PasteboardTypes.tiff, data: big),
            RawRepresentation(itemIndex: 0, typeOrder: 1, uti: PasteboardTypes.png, data: big.prefix(2_000)),
            RawRepresentation(itemIndex: 0, typeOrder: 2, uti: "com.vendor.proprietary", data: Data([0, 1, 2, 255])),
            RawRepresentation(itemIndex: 1, typeOrder: 0, uti: PasteboardTypes.utf8Text, data: Data("segundo item".utf8)),
        ]
        let r = try repo.insertOrBump(draft(reps, source: preview))
        let back = try repo.representations(of: r.item.id)
        #expect(back == reps) // mesmas UTIs, mesma ordem/agrupamento, mesmos bytes

        // blob em disco com nome = SHA-256 dos bytes; o pequeno ficou inline
        let hash = ContentHasher.sha256Hex(big)
        let blobURL = paths.blobs.appendingPathComponent(String(hash.prefix(2))).appendingPathComponent(hash)
        #expect(FileManager.default.fileExists(atPath: blobURL.path))
        #expect(try Data(contentsOf: blobURL) == big)
        let blobFiles = try FileManager.default.subpathsOfDirectory(atPath: paths.blobs.path).filter { $0.contains("/") }
        #expect(blobFiles.count == 2) // tiff (300 KB) + png (2 KB > 1 KB de limiar)
    }

    @Test func deleteRemovesRowsAndOnlyOrphanBlobs() throws {
        let paths = tempPaths()
        defer { try? FileManager.default.removeItem(at: paths.root) }
        let repo = try ClipRepository(paths: paths, inlineThreshold: 16)
        let shared = Data(repeating: 9, count: 500)
        let a = try repo.insertOrBump(draft([RawRepresentation(itemIndex: 0, typeOrder: 0, uti: PasteboardTypes.tiff, data: shared),
                                             rep(PasteboardTypes.utf8Text, "a", order: 1)]))
        let b = try repo.insertOrBump(draft([RawRepresentation(itemIndex: 0, typeOrder: 0, uti: PasteboardTypes.tiff, data: shared),
                                             rep(PasteboardTypes.utf8Text, "b", order: 1)]))
        let blob = paths.blobs.appendingPathComponent(String(ContentHasher.sha256Hex(shared).prefix(2)))
            .appendingPathComponent(ContentHasher.sha256Hex(shared))
        try repo.delete(id: a.item.id)
        #expect(FileManager.default.fileExists(atPath: blob.path)) // ainda referenciado por b
        try repo.delete(id: b.item.id)
        #expect(!FileManager.default.fileExists(atPath: blob.path))
        #expect(try repo.count() == 0)
        #expect(try repo.search("a").isEmpty) // FTS limpo pelo trigger
    }

    @Test func searchByContentFileNameAndSourceApp() throws {
        let paths = tempPaths()
        defer { try? FileManager.default.removeItem(at: paths.root) }
        let repo = try ClipRepository(paths: paths)
        let text = try repo.insertOrBump(draft([rep(PasteboardTypes.utf8Text, "Receita de bolo de cenoura com cobertura")]))
        let doc = try repo.insertOrBump(draft([rep(PasteboardTypes.fileURL, "file:///Users/x/Relat%C3%B3rio%20Anual.docx")], source: SourceApp(bundleID: "com.apple.finder", name: "Finder")))
        let img = try repo.insertOrBump(draft([RawRepresentation(itemIndex: 0, typeOrder: 0, uti: PasteboardTypes.png, data: Data([1, 2, 3]))], source: preview))
        #expect(try repo.search("cenoura").map(\.id) == [text.item.id])
        #expect(try repo.search("cobertura bolo").map(\.id) == [text.item.id])
        #expect(try repo.search("relatorio").map(\.id) == [doc.item.id]) // sem acento acha com acento
        #expect(try repo.search("anual").map(\.id) == [doc.item.id])
        #expect(try repo.search("Preview").map(\.id) == [img.item.id])
        #expect(try repo.search("cen").map(\.id) == [text.item.id]) // prefixo
        #expect(try repo.search("zzzz").isEmpty)
        // entrada do usuário nunca vira sintaxe FTS
        #expect(try repo.search("\"") .isEmpty)
        _ = try repo.search("AND OR NOT ( * ^ :")
        #expect(try repo.search("   ").count == 3)
    }

    @Test func eraseAllClearsRowsBlobsAndIndex() throws {
        let paths = tempPaths()
        defer { try? FileManager.default.removeItem(at: paths.root) }
        let repo = try ClipRepository(paths: paths, inlineThreshold: 8)
        _ = try repo.insertOrBump(draft([RawRepresentation(itemIndex: 0, typeOrder: 0, uti: PasteboardTypes.tiff, data: Data(count: 100)), rep(PasteboardTypes.utf8Text, "apagar", order: 1)]))
        try repo.eraseAll()
        #expect(try repo.count() == 0)
        #expect(try repo.search("apagar").isEmpty)
        #expect(try FileManager.default.subpathsOfDirectory(atPath: paths.blobs.path).isEmpty)
    }

    @Test func metadataOnlyItemWhenNothingFits() throws {
        let paths = tempPaths()
        defer { try? FileManager.default.removeItem(at: paths.root) }
        let repo = try ClipRepository(paths: paths)
        let big = RawRepresentation(itemIndex: 0, typeOrder: 0, uti: PasteboardTypes.tiff, data: Data(count: 5_000))
        let d = ClipBuilder.makeDraft(from: [big], source: preview, policy: CapturePolicy(maxItemBytes: 10))!
        let r = try repo.insertOrBump(d)
        #expect(r.item.isTruncated)
        #expect(try repo.representations(of: r.item.id).isEmpty)
        #expect(try repo.item(id: r.item.id)?.isTruncated == true)
    }
}
