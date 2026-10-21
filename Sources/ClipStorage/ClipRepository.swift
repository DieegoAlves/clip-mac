import Foundation
import ClipCore

/// Persistência local: SQLite (WAL) + FTS5 externo (content=items) + blobs em disco.
/// Decisão (docs/DECISIONS.md D-03): SQLite direto via libsqlite3 do sistema, sem Core Data.
public final class ClipRepository: @unchecked Sendable {
    public static let defaultInlineThreshold = 64 * 1024
    static let schemaVersion = 2

    private let db: SQLiteDatabase
    private let blobs: BlobStore
    private let inlineThreshold: Int

    public init(paths: StoragePaths, inlineThreshold: Int = ClipRepository.defaultInlineThreshold) throws {
        try FileManager.default.createDirectory(at: paths.root, withIntermediateDirectories: true)
        db = try SQLiteDatabase(path: paths.database.path)
        blobs = try BlobStore(root: paths.blobs)
        self.inlineThreshold = inlineThreshold
        try configure()
        try migrate()
    }

    // MARK: - Escrita

    /// Dedup: hash já existente sobe o item existente (lastUsedAt/useCount) em vez de criar outro.
    public func insertOrBump(_ draft: ClipDraft, now: Date = Date()) throws -> InsertResult {
        if let existing = try item(hash: draft.item.contentHash) {
            try db.execute("UPDATE items SET last_used_at = ?, use_count = use_count + 1, deleted_at = NULL WHERE id = ?",
                           [.double(now.timeIntervalSince1970), .text(existing.id.uuidString)])
            return InsertResult(item: try item(id: existing.id) ?? existing, wasDuplicate: true)
        }

        // Blobs primeiro (fora da transação SQL): órfão no pior caso, limpo por GC futuro.
        var rows: [(RawRepresentation, Data?, String?)] = []
        for rep in draft.representations {
            if rep.data.count <= inlineThreshold {
                rows.append((rep, rep.data, nil))
            } else {
                rows.append((rep, nil, try blobs.write(rep.data)))
            }
        }

        let it = draft.item
        try db.transaction {
            try db.execute("""
                INSERT INTO items (id, created_at, last_used_at, use_count, kind, primary_uti, is_truncated, title,
                                   preview_text, file_name, file_uti, content_hash, source_bundle_id, source_name, byte_size)
                VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
                """, [
                .text(it.id.uuidString), .double(it.createdAt.timeIntervalSince1970),
                .double(it.lastUsedAt.timeIntervalSince1970), .int(Int64(it.useCount)), .text(it.kind.rawValue),
                it.primaryUTI.sql, .int(it.isTruncated ? 1 : 0), it.title.sql, it.previewText.sql, it.fileName.sql,
                it.fileUTI.sql, .text(it.contentHash), it.sourceBundleID.sql, it.sourceName.sql, .int(it.byteSize),
            ])
            for (rep, inline, blobHash) in rows {
                try db.execute("""
                    INSERT INTO representations (item_id, item_index, type_order, uti, byte_size, inline_data, blob_hash)
                    VALUES (?,?,?,?,?,?,?)
                    """, [
                    .text(it.id.uuidString), .int(Int64(rep.itemIndex)), .int(Int64(rep.typeOrder)), .text(rep.uti),
                    .int(Int64(rep.data.count)), inline.map { .blob($0) } ?? .null, blobHash.sql,
                ])
            }
        }
        return InsertResult(item: it, wasDuplicate: false)
    }

    /// Exclusão com janela de desfazer: esconde o item (não apaga linhas nem blobs). `restore` o traz de volta;
    /// `purge`/`purgeSoftDeleted` apagam de verdade. Memória do ⌘Z = só o id (os bytes ficam no disco).
    public func softDelete(id: UUID, now: Date = Date()) throws {
        try db.execute("UPDATE items SET deleted_at = ? WHERE id = ?", [.double(now.timeIntervalSince1970), .text(id.uuidString)])
    }

    public func restore(id: UUID) throws {
        try db.execute("UPDATE items SET deleted_at = NULL WHERE id = ?", [.text(id.uuidString)])
    }

    /// Apaga de vez os itens já escondidos (ao iniciar o app e quando a janela de desfazer expira).
    public func purgeSoftDeleted() throws {
        let ids = try db.query("SELECT id FROM items WHERE deleted_at IS NOT NULL") { $0.text(0)! }
        for id in ids { if let uuid = UUID(uuidString: id) { try purge(id: uuid) } }
    }

    public func purge(id: UUID) throws { try delete(id: id) }

    public func delete(id: UUID) throws {
        let hashes = try db.query("SELECT blob_hash FROM representations WHERE item_id = ? AND blob_hash IS NOT NULL",
                                  [.text(id.uuidString)]) { $0.text(0)! }
        try db.execute("DELETE FROM items WHERE id = ?", [.text(id.uuidString)]) // cascade → representations
        try collectBlobs(hashes)
    }

    public func eraseAll() throws {
        try db.execute("DELETE FROM items") // cascade: representations e pins; pinboards ficam (vazios)
        try? FileManager.default.removeItem(at: blobs.root)
        try FileManager.default.createDirectory(at: blobs.root, withIntermediateDirectories: true)
    }

    private func collectBlobs(_ hashes: [String]) throws {
        for h in Set(hashes) {
            let refs = try db.query("SELECT count(*) FROM representations WHERE blob_hash = ?", [.text(h)]) { $0.int(0) }
            if (refs.first ?? 0) == 0 { blobs.remove(h) }
        }
    }

    // MARK: - Leitura (metadados)

    public func count() throws -> Int {
        Int(try db.query("SELECT count(*) FROM items WHERE deleted_at IS NULL") { $0.int(0) }.first ?? 0)
    }

    public func item(id: UUID) throws -> ClipItem? {
        try db.query(Self.selectItems + " WHERE id = ?", [.text(id.uuidString)], map: Self.mapItem).first
    }

    func item(hash: String) throws -> ClipItem? {
        try db.query(Self.selectItems + " WHERE content_hash = ?", [.text(hash)], map: Self.mapItem).first
    }

    public func recent(limit: Int = 50, offset: Int = 0) throws -> [ClipItem] {
        try list(limit: limit, offset: offset)
    }

    /// Busca FTS5 por título, texto de preview, nome de arquivo e app de origem.
    public func search(_ query: String, limit: Int = 50, offset: Int = 0) throws -> [ClipItem] {
        try list(query: query, limit: limit, offset: offset)
    }

    /// Consulta do painel: texto (FTS5, prefixo por termo) + pinboard opcional, mais recente primeiro,
    /// paginada. Só as colunas do card; bytes nunca.
    public func list(query: String? = nil, pinboard: UUID? = nil, limit: Int = 50, offset: Int = 0) throws -> [ClipItem] {
        var params: [SQLValue] = []
        var clauses = ["deleted_at IS NULL"]
        if let query, let match = Self.ftsQuery(query) {
            clauses.append("rowid IN (SELECT rowid FROM items_fts WHERE items_fts MATCH ?)")
            params.append(.text(match))
        }
        if let pinboard {
            clauses.append("id IN (SELECT item_id FROM pins WHERE pinboard_id = ?)")
            params.append(.text(pinboard.uuidString))
        }
        let sql = Self.selectItems + " WHERE " + clauses.joined(separator: " AND ") + " ORDER BY last_used_at DESC LIMIT ? OFFSET ?"
        params += [.int(Int64(limit)), .int(Int64(offset))]
        return try db.query(sql, params, map: Self.mapItem)
    }

    /// Cada termo vira `"termo"*` (prefixo), com aspas escapadas — entrada do usuário nunca vira sintaxe FTS.
    static func ftsQuery(_ raw: String) -> String? {
        let terms = raw.split(whereSeparator: { $0.isWhitespace }).map { $0.replacingOccurrences(of: "\"", with: "\"\"") }
        guard !terms.isEmpty else { return nil }
        return terms.map { "\"\($0)\"*" }.joined(separator: " ")
    }

    // MARK: - Leitura de bytes (lazy: só ao colar)

    /// Representações na ordem original (item, posição); lê blobs do disco sob demanda.
    public func representations(of id: UUID) throws -> [RawRepresentation] {
        let rows = try db.query("""
            SELECT item_index, type_order, uti, inline_data, blob_hash FROM representations
            WHERE item_id = ? ORDER BY item_index, type_order
            """, [.text(id.uuidString)]) { r in
            (Int(r.int(0)), Int(r.int(1)), r.text(2) ?? "", r.blob(3), r.text(4))
        }
        return try rows.map { idx, order, uti, inline, hash in
            let data: Data
            if let hash { data = try blobs.read(hash) } else { data = inline ?? Data() }
            return RawRepresentation(itemIndex: idx, typeOrder: order, uti: uti, data: data)
        }
    }

    // MARK: - Setup

    private func configure() throws {
        // WAL + cache pequeno e fixo (≈4 MB) + mmap moderado: orçamento de RAM (plano 3.14.2).
        try db.execute("PRAGMA journal_mode = WAL")
        try db.execute("PRAGMA synchronous = NORMAL")
        try db.execute("PRAGMA cache_size = -4000")
        try db.execute("PRAGMA mmap_size = 8388608")
        try db.execute("PRAGMA foreign_keys = ON")
    }

    private func migrate() throws {
        let v = db.userVersion
        if v < 1 {
            try db.transaction {
                try db.execute("""
                    CREATE TABLE items (
                        id TEXT PRIMARY KEY NOT NULL,
                        created_at REAL NOT NULL,
                        last_used_at REAL NOT NULL,
                        use_count INTEGER NOT NULL DEFAULT 1,
                        kind TEXT NOT NULL,
                        primary_uti TEXT,
                        is_truncated INTEGER NOT NULL DEFAULT 0,
                        title TEXT,
                        preview_text TEXT,
                        file_name TEXT,
                        file_uti TEXT,
                        content_hash TEXT NOT NULL UNIQUE,
                        source_bundle_id TEXT,
                        source_name TEXT,
                        byte_size INTEGER NOT NULL DEFAULT 0
                    )
                    """)
                try db.execute("CREATE INDEX items_last_used ON items(last_used_at DESC)")
                try db.execute("""
                    CREATE TABLE representations (
                        item_id TEXT NOT NULL REFERENCES items(id) ON DELETE CASCADE,
                        item_index INTEGER NOT NULL,
                        type_order INTEGER NOT NULL,
                        uti TEXT NOT NULL,
                        byte_size INTEGER NOT NULL,
                        inline_data BLOB,
                        blob_hash TEXT,
                        PRIMARY KEY (item_id, item_index, type_order)
                    )
                    """)
                try db.execute("CREATE INDEX representations_blob ON representations(blob_hash) WHERE blob_hash IS NOT NULL")
                // FTS5 enxuto, índice externo sobre `items` (sem duplicar texto), prefixos 2 e 3.
                try db.execute("""
                    CREATE VIRTUAL TABLE items_fts USING fts5(
                        title, preview_text, file_name, source_name,
                        content='items', content_rowid='rowid',
                        tokenize='unicode61 remove_diacritics 2', prefix='2 3'
                    )
                    """)
                try db.execute("""
                    CREATE TRIGGER items_ai AFTER INSERT ON items BEGIN
                        INSERT INTO items_fts(rowid, title, preview_text, file_name, source_name)
                        VALUES (new.rowid, new.title, new.preview_text, new.file_name, new.source_name);
                    END
                    """)
                try db.execute("""
                    CREATE TRIGGER items_ad AFTER DELETE ON items BEGIN
                        INSERT INTO items_fts(items_fts, rowid, title, preview_text, file_name, source_name)
                        VALUES ('delete', old.rowid, old.title, old.preview_text, old.file_name, old.source_name);
                    END
                    """)
                try db.execute("""
                    CREATE TRIGGER items_au AFTER UPDATE OF title, preview_text, file_name, source_name ON items BEGIN
                        INSERT INTO items_fts(items_fts, rowid, title, preview_text, file_name, source_name)
                        VALUES ('delete', old.rowid, old.title, old.preview_text, old.file_name, old.source_name);
                        INSERT INTO items_fts(rowid, title, preview_text, file_name, source_name)
                        VALUES (new.rowid, new.title, new.preview_text, new.file_name, new.source_name);
                    END
                    """)
                try db.execute("PRAGMA user_version = 1")
            }
        }
        if v < 2 {
            // F2: exclusão com desfazer (soft delete) e pinboards (referências aos itens).
            try db.transaction {
                try db.execute("ALTER TABLE items ADD COLUMN deleted_at REAL")
                try db.execute("""
                    CREATE TABLE pinboards (
                        id TEXT PRIMARY KEY NOT NULL,
                        name TEXT NOT NULL,
                        position INTEGER NOT NULL,
                        created_at REAL NOT NULL
                    )
                    """)
                try db.execute("""
                    CREATE TABLE pins (
                        pinboard_id TEXT NOT NULL REFERENCES pinboards(id) ON DELETE CASCADE,
                        item_id TEXT NOT NULL REFERENCES items(id) ON DELETE CASCADE,
                        pinned_at REAL NOT NULL,
                        PRIMARY KEY (pinboard_id, item_id)
                    )
                    """)
                try db.execute("CREATE INDEX pins_item ON pins(item_id)")
                try db.execute("PRAGMA user_version = 2")
            }
        }
    }

    private static let selectItems = """
        SELECT id, created_at, last_used_at, use_count, kind, primary_uti, is_truncated, title, preview_text,
               file_name, file_uti, content_hash, source_bundle_id, source_name, byte_size FROM items
        """

    private static func mapItem(_ r: SQLiteDatabase.Row) throws -> ClipItem {
        ClipItem(
            id: UUID(uuidString: r.text(0) ?? "") ?? UUID(),
            createdAt: Date(timeIntervalSince1970: r.double(1)), lastUsedAt: Date(timeIntervalSince1970: r.double(2)),
            useCount: Int(r.int(3)), kind: ClipKind(rawValue: r.text(4) ?? "") ?? .other, primaryUTI: r.text(5),
            isTruncated: r.int(6) != 0, title: r.text(7), previewText: r.text(8), fileName: r.text(9),
            fileUTI: r.text(10), contentHash: r.text(11) ?? "", sourceBundleID: r.text(12), sourceName: r.text(13),
            byteSize: r.int(14)
        )
    }
}

// MARK: - Pinboards

extension ClipRepository {
    public func pinboards() throws -> [Pinboard] {
        try db.query("SELECT id, name, position, created_at FROM pinboards ORDER BY position, created_at") { r in
            Pinboard(id: UUID(uuidString: r.text(0) ?? "") ?? UUID(), name: r.text(1) ?? "", position: Int(r.int(2)),
                     createdAt: Date(timeIntervalSince1970: r.double(3)))
        }
    }

    @discardableResult
    public func createPinboard(name: String, now: Date = Date()) throws -> Pinboard {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw SQLiteError.message("nome do pinboard vazio") }
        let next = (try db.query("SELECT COALESCE(MAX(position), -1) + 1 FROM pinboards") { Int($0.int(0)) }.first) ?? 0
        let board = Pinboard(name: trimmed, position: next, createdAt: now)
        try db.execute("INSERT INTO pinboards (id, name, position, created_at) VALUES (?,?,?,?)",
                       [.text(board.id.uuidString), .text(board.name), .int(Int64(board.position)),
                        .double(now.timeIntervalSince1970)])
        return board
    }

    public func renamePinboard(id: UUID, name: String) throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        try db.execute("UPDATE pinboards SET name = ? WHERE id = ?", [.text(trimmed), .text(id.uuidString)])
    }

    /// Apaga o pinboard e as referências; os itens continuam no histórico.
    public func deletePinboard(id: UUID) throws {
        try db.execute("DELETE FROM pinboards WHERE id = ?", [.text(id.uuidString)])
    }

    public func pin(item: UUID, to board: UUID, now: Date = Date()) throws {
        try db.execute("INSERT OR IGNORE INTO pins (pinboard_id, item_id, pinned_at) VALUES (?,?,?)",
                       [.text(board.uuidString), .text(item.uuidString), .double(now.timeIntervalSince1970)])
    }

    public func unpin(item: UUID, from board: UUID) throws {
        try db.execute("DELETE FROM pins WHERE pinboard_id = ? AND item_id = ?", [.text(board.uuidString), .text(item.uuidString)])
    }

    /// Pinboards que contêm o item.
    public func pinboardIDs(of item: UUID) throws -> Set<UUID> {
        Set(try db.query("SELECT pinboard_id FROM pins WHERE item_id = ?", [.text(item.uuidString)]) { UUID(uuidString: $0.text(0) ?? "") }.compactMap { $0 })
    }

    /// Itens em algum pinboard (para o selo de "fixado" nos cards) — um SELECT barato.
    public func pinnedItemIDs() throws -> Set<UUID> {
        Set(try db.query("SELECT DISTINCT item_id FROM pins") { UUID(uuidString: $0.text(0) ?? "") }.compactMap { $0 })
    }
}

// MARK: - Fontes de bytes sem materializar tudo (thumbnails)

public struct RepresentationSource: Equatable, Sendable {
    public enum Location: Equatable, Sendable {
        case inline(Data)
        case blob(URL)
    }
    public var uti: String
    public var itemIndex: Int
    public var typeOrder: Int
    public var byteSize: Int64
    public var location: Location
}

extension ClipRepository {
    /// Representações cujo UTI passa em `matching`, sem ler blobs: blobs grandes voltam como URL
    /// (ImageIO/QuickLook leem do disco; nada de 200 MB em RAM só para gerar um thumbnail).
    public func sources(of id: UUID, matching: (String) -> Bool) throws -> [RepresentationSource] {
        let rows = try db.query("""
            SELECT item_index, type_order, uti, byte_size, inline_data, blob_hash FROM representations
            WHERE item_id = ? ORDER BY item_index, type_order
            """, [.text(id.uuidString)]) { r in
            (Int(r.int(0)), Int(r.int(1)), r.text(2) ?? "", r.int(3), r.blob(4), r.text(5))
        }
        return rows.compactMap { idx, order, uti, size, inline, hash in
            guard matching(uti) else { return nil }
            let loc: RepresentationSource.Location
            if let hash { loc = .blob(blobs.url(for: hash)) } else { loc = .inline(inline ?? Data()) }
            return RepresentationSource(uti: uti, itemIndex: idx, typeOrder: order, byteSize: size, location: loc)
        }
    }
}
