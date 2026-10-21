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

@Suite("ClipRepository — F2: lista/busca com filtros, pinboards, exclusão com desfazer")
struct PanelStorageTests {
    private func repoWithItems() throws -> (ClipRepository, StoragePaths, [String: UUID]) {
        let paths = tempPaths()
        let repo = try ClipRepository(paths: paths)
        var ids: [String: UUID] = [:]
        let t = Date(timeIntervalSince1970: 10_000)
        func add(_ key: String, _ reps: [RawRepresentation], source: SourceApp, at offset: TimeInterval) throws {
            ids[key] = try repo.insertOrBump(draft(reps, source: source, now: t + offset), now: t + offset).item.id
        }
        try add("texto", [rep(PasteboardTypes.utf8Text, "receita de bolo de cenoura")], source: safari, at: 0)
        try add("coracao", [rep(PasteboardTypes.utf8Text, "coração partido")], source: safari, at: 1)
        try add("pdf", [RawRepresentation(itemIndex: 0, typeOrder: 0, uti: PasteboardTypes.fileURL,
                                          data: Data(URL(fileURLWithPath: "/tmp/Relatorio-Anual.pdf").absoluteString.utf8))], source: SourceApp(bundleID: "com.apple.finder", name: "Finder"), at: 2)
        try add("imagem", [RawRepresentation(itemIndex: 0, typeOrder: 0, uti: PasteboardTypes.png, data: Data([137, 80, 78, 71, 1]))], source: preview, at: 3)
        return (repo, paths, ids)
    }

    @Test func searchFindsTextByContentAndOthersByFileNameAndSourceApp() throws {
        let (repo, paths, ids) = try repoWithItems()
        defer { try? FileManager.default.removeItem(at: paths.root) }
        #expect(try repo.list(query: "cenoura").map(\.id) == [ids["texto"]!])           // conteúdo
        #expect(try repo.list(query: "relatorio").map(\.id) == [ids["pdf"]!])           // nome de arquivo (sem acento/caixa)
        #expect(try repo.list(query: "Preview").map(\.id) == [ids["imagem"]!])          // app de origem (imagem)
        #expect(try repo.list(query: "coracao").map(\.id) == [ids["coracao"]!])         // remove_diacritics
        #expect(try repo.list(query: "bo cen").map(\.id) == [ids["texto"]!])            // termos em AND, prefixo
        #expect(try repo.list(query: "safari").map(\.id) == [ids["coracao"]!, ids["texto"]!]) // mais recente primeiro
        #expect(try repo.list(query: "").count == 4)                                    // vazio = tudo
        #expect(try repo.list(query: "\" OR *").isEmpty)                                // entrada nunca vira sintaxe FTS
    }

    @Test func listPaginatesByRecency() throws {
        let (repo, paths, ids) = try repoWithItems()
        defer { try? FileManager.default.removeItem(at: paths.root) }
        #expect(try repo.list(limit: 2, offset: 0).map(\.id) == [ids["imagem"]!, ids["pdf"]!])
        #expect(try repo.list(limit: 2, offset: 2).map(\.id) == [ids["coracao"]!, ids["texto"]!])
    }

    @Test func pinboardsFilterAndPersist() throws {
        let (repo, paths, ids) = try repoWithItems()
        defer { try? FileManager.default.removeItem(at: paths.root) }
        let work = try repo.createPinboard(name: "  Trabalho ")
        let home = try repo.createPinboard(name: "Casa")
        #expect(work.name == "Trabalho" && work.position == 0 && home.position == 1)
        try repo.pin(item: ids["pdf"]!, to: work.id)
        try repo.pin(item: ids["texto"]!, to: work.id)
        try repo.pin(item: ids["texto"]!, to: work.id)            // idempotente
        try repo.pin(item: ids["texto"]!, to: home.id)
        #expect(Set(try repo.list(pinboard: work.id).map(\.id)) == [ids["pdf"]!, ids["texto"]!])
        #expect(try repo.list(pinboard: home.id).map(\.id) == [ids["texto"]!])
        #expect(try repo.list(query: "cenoura", pinboard: home.id).count == 1)   // busca dentro do pinboard
        #expect(try repo.list(query: "cenoura", pinboard: work.id).count == 1)
        #expect(try repo.list(query: "Preview", pinboard: work.id).isEmpty)
        #expect(try repo.pinboardIDs(of: ids["texto"]!) == [work.id, home.id])
        #expect(try repo.pinnedItemIDs() == [ids["pdf"]!, ids["texto"]!])

        try repo.unpin(item: ids["texto"]!, from: work.id)
        #expect(try repo.list(pinboard: work.id).map(\.id) == [ids["pdf"]!])

        // persiste ao reabrir
        let reopened = try ClipRepository(paths: paths)
        #expect(try reopened.pinboards().map(\.name) == ["Trabalho", "Casa"])
        #expect(try reopened.list(pinboard: work.id).map(\.id) == [ids["pdf"]!])
    }

    @Test func deletingPinboardKeepsItemsInHistory() throws {
        let (repo, paths, ids) = try repoWithItems()
        defer { try? FileManager.default.removeItem(at: paths.root) }
        let board = try repo.createPinboard(name: "Temp")
        try repo.pin(item: ids["texto"]!, to: board.id)
        try repo.deletePinboard(id: board.id)
        #expect(try repo.pinboards().isEmpty)
        #expect(try repo.count() == 4)
        #expect(try repo.pinnedItemIDs().isEmpty)
    }

    @Test func emptyPinboardNameIsRejected() throws {
        let (repo, paths, _) = try repoWithItems()
        defer { try? FileManager.default.removeItem(at: paths.root) }
        #expect(throws: (any Error).self) { try repo.createPinboard(name: "   ") }
    }

    @Test func softDeleteHidesAndRestoreBringsBackWithPinsAndBytes() throws {
        let (repo, paths, ids) = try repoWithItems()
        defer { try? FileManager.default.removeItem(at: paths.root) }
        let board = try repo.createPinboard(name: "Fixos")
        try repo.pin(item: ids["texto"]!, to: board.id)
        try repo.softDelete(id: ids["texto"]!)
        #expect(try repo.count() == 3)
        #expect(try repo.list(query: "cenoura").isEmpty)
        #expect(try repo.list(pinboard: board.id).isEmpty)
        try repo.restore(id: ids["texto"]!)
        #expect(try repo.count() == 4)
        #expect(try repo.list(query: "cenoura").map(\.id) == [ids["texto"]!])
        #expect(try repo.list(pinboard: board.id).map(\.id) == [ids["texto"]!])
        #expect(try repo.representations(of: ids["texto"]!).count == 1)
    }

    @Test func purgeSoftDeletedRemovesRowsAndOrphanBlobsButKeepsLiveOnes() throws {
        let paths = tempPaths()
        defer { try? FileManager.default.removeItem(at: paths.root) }
        let repo = try ClipRepository(paths: paths, inlineThreshold: 16)
        let big = RawRepresentation(itemIndex: 0, typeOrder: 0, uti: PasteboardTypes.png, data: Data(repeating: 7, count: 4096))
        let gone = try repo.insertOrBump(draft([big])).item.id
        let live = try repo.insertOrBump(draft([rep(PasteboardTypes.utf8Text, "fica")])).item.id
        try repo.softDelete(id: gone)
        try repo.purgeSoftDeleted()
        #expect(try repo.item(id: gone) == nil)
        #expect(try repo.item(id: live) != nil)
        let blobFiles = (FileManager.default.enumerator(at: paths.blobs, includingPropertiesForKeys: [.isRegularFileKey])?.allObjects as? [URL] ?? [])
            .filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
        #expect(blobFiles.isEmpty)
    }

    @Test func copyingAgainResurrectsSoftDeletedItem() throws {
        let (repo, paths, ids) = try repoWithItems()
        defer { try? FileManager.default.removeItem(at: paths.root) }
        try repo.softDelete(id: ids["texto"]!)
        let again = try repo.insertOrBump(draft([rep(PasteboardTypes.utf8Text, "receita de bolo de cenoura")]))
        #expect(again.wasDuplicate && again.item.id == ids["texto"]!)
        #expect(try repo.count() == 4)
    }

    @Test func sourcesReturnBlobURLsWithoutReadingBytes() throws {
        let paths = tempPaths()
        defer { try? FileManager.default.removeItem(at: paths.root) }
        let repo = try ClipRepository(paths: paths, inlineThreshold: 16)
        let png = RawRepresentation(itemIndex: 0, typeOrder: 0, uti: PasteboardTypes.png, data: Data(repeating: 9, count: 1000))
        let txt = rep(PasteboardTypes.utf8Text, "x", order: 1)
        let id = try repo.insertOrBump(draft([png, txt])).item.id
        let imgs = try repo.sources(of: id) { PasteboardTypes.imageTypes.contains($0) }
        #expect(imgs.count == 1)
        guard case .blob(let url) = imgs[0].location else { Issue.record("esperava blob"); return }
        #expect(try Data(contentsOf: url) == png.data)
        let small = try repo.sources(of: id) { $0 == PasteboardTypes.utf8Text }
        #expect(small[0].location == .inline(Data("x".utf8)))
    }

    @Test func migrationFromSchemaV1KeepsExistingItems() throws {
        let paths = tempPaths()
        defer { try? FileManager.default.removeItem(at: paths.root) }
        // Cria um banco no esquema v1 "à mão" (como o app do F1 deixou) e abre com o código novo.
        try FileManager.default.createDirectory(at: paths.root, withIntermediateDirectories: true)
        let v1 = try SQLiteDatabase(path: paths.database.path)
        try v1.execute("""
            CREATE TABLE items (id TEXT PRIMARY KEY NOT NULL, created_at REAL NOT NULL, last_used_at REAL NOT NULL,
              use_count INTEGER NOT NULL DEFAULT 1, kind TEXT NOT NULL, primary_uti TEXT, is_truncated INTEGER NOT NULL DEFAULT 0,
              title TEXT, preview_text TEXT, file_name TEXT, file_uti TEXT, content_hash TEXT NOT NULL UNIQUE,
              source_bundle_id TEXT, source_name TEXT, byte_size INTEGER NOT NULL DEFAULT 0)
            """)
        try v1.execute("""
            CREATE TABLE representations (item_id TEXT NOT NULL REFERENCES items(id) ON DELETE CASCADE, item_index INTEGER NOT NULL,
              type_order INTEGER NOT NULL, uti TEXT NOT NULL, byte_size INTEGER NOT NULL, inline_data BLOB, blob_hash TEXT,
              PRIMARY KEY (item_id, item_index, type_order))
            """)
        try v1.execute("""
            CREATE VIRTUAL TABLE items_fts USING fts5(title, preview_text, file_name, source_name, content='items',
              content_rowid='rowid', tokenize='unicode61 remove_diacritics 2', prefix='2 3')
            """)
        try v1.execute("""
            CREATE TRIGGER items_ai AFTER INSERT ON items BEGIN
              INSERT INTO items_fts(rowid, title, preview_text, file_name, source_name)
              VALUES (new.rowid, new.title, new.preview_text, new.file_name, new.source_name); END
            """)
        try v1.execute("INSERT INTO items (id, created_at, last_used_at, kind, content_hash, preview_text) VALUES ('11111111-1111-1111-1111-111111111111', 1, 1, 'text', 'h1', 'antigo item')")
        try v1.execute("PRAGMA user_version = 1")

        let repo = try ClipRepository(paths: paths)
        #expect(try repo.count() == 1)
        #expect(try repo.list(query: "antigo").count == 1)
        let board = try repo.createPinboard(name: "Novo")
        try repo.pin(item: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!, to: board.id)
        #expect(try repo.list(pinboard: board.id).count == 1)
    }
}

@Suite("ThumbnailStore — cache em disco limitado (LRU)")
struct ThumbnailStoreTests {
    @Test func storesReadsAndEvictsOldestBeyondTheLimit() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("thumbs-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ThumbnailStore(root: dir, limitBytes: 10_000)
        let blob = Data(repeating: 1, count: 3_000)
        store.store(blob, for: "a"); Thread.sleep(forTimeInterval: 0.02)
        store.store(blob, for: "b"); Thread.sleep(forTimeInterval: 0.02)
        store.store(blob, for: "c"); Thread.sleep(forTimeInterval: 0.02)
        #expect(store.data(for: "a") == blob)             // acerto: "a" vira o mais recente
        Thread.sleep(forTimeInterval: 0.02)
        store.store(blob, for: "d")                       // 12 000 > 10 000
        store.trim()
        #expect(store.totalBytes() <= 8_000)
        #expect(store.data(for: "b") == nil)              // o mais antigo (sem acerto) caiu
        #expect(store.data(for: "a") != nil && store.data(for: "d") != nil)
    }
}
