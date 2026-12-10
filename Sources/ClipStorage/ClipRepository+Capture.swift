import Foundation
import ClipCore

/// Extensões usadas pelas capturas de tela (ClipScreenshot). Sem mudança de esquema:
/// o texto do OCR vive em `preview_text` (já indexado pelo FTS5 via trigger) e a origem fixa marca a captura.
extension ClipRepository {
    /// Guarda o texto reconhecido no item (reindexa no FTS5 pelo trigger `items_au`). Texto vazio limpa.
    public func setRecognizedText(_ text: String, for id: UUID) throws {
        try db.execute("UPDATE items SET preview_text = ? WHERE id = ?",
                       [text.isEmpty ? .null : .text(text), .text(id.uuidString)])
    }

    /// Soma dos bytes das capturas ativas (para o teto de espaço).
    public func captureBytes() throws -> Int64 {
        try db.query("SELECT COALESCE(SUM(byte_size), 0) FROM items WHERE source_bundle_id = ? AND deleted_at IS NULL",
                     [.text(CaptureSource.bundleID)]) { $0.int(0) }.first ?? 0
    }

    /// Capturas não fixadas, da mais antiga para a mais nova: candidatas a sair quando passa do teto.
    public func evictableCaptures() throws -> [(id: UUID, bytes: Int64)] {
        try db.query("""
            SELECT id, byte_size FROM items
            WHERE source_bundle_id = ? AND deleted_at IS NULL AND id NOT IN (SELECT item_id FROM pins)
            ORDER BY created_at ASC
            """, [.text(CaptureSource.bundleID)]) { r in (UUID(uuidString: r.text(0) ?? ""), r.int(1)) }
            .compactMap { id, bytes in id.map { (id: $0, bytes: bytes) } }
    }
}
