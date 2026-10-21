import Foundation
import CryptoKit
import ClipCore

/// Blobs grandes em arquivos com nome = SHA-256 do conteúdo, em `Blobs/<2 chars>/<hash>`.
/// Escrita atômica (tmp + rename); mesmo conteúdo = mesmo arquivo (dedup natural).
struct BlobStore: Sendable {
    let root: URL

    init(root: URL) throws {
        self.root = root
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    func url(for hash: String) -> URL {
        root.appendingPathComponent(String(hash.prefix(2)), isDirectory: true).appendingPathComponent(hash)
    }

    /// Grava e devolve o hash (nome do arquivo).
    func write(_ data: Data) throws -> String {
        let hash = ContentHasher.sha256Hex(data)
        let dest = url(for: hash)
        if FileManager.default.fileExists(atPath: dest.path) { return hash }
        try FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        let tmp = dest.deletingLastPathComponent().appendingPathComponent(".tmp-\(UUID().uuidString)")
        try data.write(to: tmp, options: [])
        try FileManager.default.moveItem(at: tmp, to: dest)
        return hash
    }

    func read(_ hash: String) throws -> Data {
        try Data(contentsOf: url(for: hash), options: .mappedIfSafe)
    }

    func remove(_ hash: String) {
        try? FileManager.default.removeItem(at: url(for: hash))
    }
}
