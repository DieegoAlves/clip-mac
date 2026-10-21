import Foundation
import ClipCore

/// Persistência local: SQLite (WAL) + FTS5 externo (content=items) + blobs em disco.
/// Decisão (docs/DECISIONS.md D-03): SQLite direto via libsqlite3 do sistema, sem Core Data.
public final class ClipRepository: @unchecked Sendable {
    public static let defaultInlineThreshold = 64 * 1024
    static let schemaVersion = 1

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
            try db.execute("UPDATE items SET last_used_at = ?, use_count = use_count + 1 WHERE id = ?",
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

    public func delete(id: UUID) throws {
        let hashes = try db.query("SELECT blob_hash FROM representations WHERE item_id = ? AND blob_hash IS NOT NULL",
                                  [.text(id.uuidString)]) { $0.text(0)! }
        try db.execute("DELETE FROM items WHERE id = ?", [.text(id.uuidString)]) // cascade → representations
        try collectBlobs(hashes)
    }

    public func eraseAll() throws {
        try db.execute("DELETE FROM items")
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
        Int(try db.query("SELECT count(*) FROM items") { $0.int(0) }.first ?? 0)
    }

    public func item(id: UUID) throws -> ClipItem? {
        try db.query(Self.selectItems + " WHERE id = ?", [.text(id.uuidString)], map: Self.mapItem).first
    }

    func item(hash: String) throws -> ClipItem? {
        try db.query(Self.selectItems + " WHERE content_hash = ?", [.text(hash)], map: Self.mapItem).first
    }

    public func recent(limit: Int = 50, offset: Int = 0) throws -> [ClipItem] {
        try db.query(Self.selectItems + " ORDER BY last_used_at DESC LIMIT ? OFFSET ?",
                     [.int(Int64(limit)), .int(Int64(offset))], map: Self.mapItem)
    }

    /// Busca FTS5 por título, texto de preview, nome de arquivo e app de origem.
    public func search(_ query: String, limit: Int = 50) throws -> [ClipItem] {
        guard let match = Self.ftsQuery(query) else { return try recent(limit: limit) }
        return try db.query(Self.selectItems.replacingOccurrences(of: "FROM items", with: "FROM items")
                            + " WHERE rowid IN (SELECT rowid FROM items_fts WHERE items_fts MATCH ?) ORDER BY last_used_at DESC LIMIT ?",
                            [.text(match), .int(Int64(limit))], map: Self.mapItem)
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
