import Foundation

/// Cache de thumbnails em disco (`Thumbs/<chave>.jpg`), regenerável, com teto de tamanho e despejo LRU
/// por data de modificação (atualizada a cada acerto). Plano 3.14.2: gerar uma vez, nunca a cada exibição.
public final class ThumbnailStore: @unchecked Sendable {
    public static let defaultLimitBytes: Int64 = 200 * 1024 * 1024

    public let root: URL
    private let limitBytes: Int64
    private let lock = NSLock()
    private var writesSinceTrim = 0
    private let fm = FileManager.default

    public init(root: URL, limitBytes: Int64 = ThumbnailStore.defaultLimitBytes) {
        self.root = root
        self.limitBytes = limitBytes
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)
    }

    public func url(for key: String) -> URL { root.appendingPathComponent(key + ".jpg") }

    /// Acerto marca o arquivo como recém-usado (LRU).
    public func data(for key: String) -> Data? {
        let u = url(for: key)
        guard let d = try? Data(contentsOf: u) else { return nil }
        try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: u.path)
        return d
    }

    /// Metadado minúsculo ao lado do JPEG (ex.: dimensões do original "w×h"); removido junto com ele.
    public func meta(for key: String) -> String? {
        try? String(contentsOf: root.appendingPathComponent(key + ".meta"), encoding: .utf8)
    }

    public func store(_ data: Data, for key: String, meta: String? = nil) {
        try? data.write(to: url(for: key), options: .atomic)
        if let meta { try? meta.write(to: root.appendingPathComponent(key + ".meta"), atomically: true, encoding: .utf8) }
        lock.lock()
        writesSinceTrim += 1
        let due = writesSinceTrim >= 32
        if due { writesSinceTrim = 0 }
        lock.unlock()
        if due { trim() }
    }

    public func totalBytes() -> Int64 {
        entries().reduce(0) { $0 + $1.size }
    }

    /// Remove os mais antigos até ficar em ≤ 80 % do teto.
    public func trim() {
        var list = entries()
        var total = list.reduce(Int64(0)) { $0 + $1.size }
        guard total > limitBytes else { return }
        let target = limitBytes / 10 * 8
        list.sort { $0.date < $1.date }
        for e in list where total > target {
            try? fm.removeItem(at: e.url)
            try? fm.removeItem(at: e.url.deletingPathExtension().appendingPathExtension("meta"))
            total -= e.size
        }
    }

    public func removeAll() {
        try? fm.removeItem(at: root)
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)
    }

    private func entries() -> [(url: URL, size: Int64, date: Date)] {
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        guard let files = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: keys) else { return [] }
        return files.compactMap { u in
            guard u.pathExtension == "jpg", let v = try? u.resourceValues(forKeys: Set(keys)) else { return nil }
            return (u, Int64(v.fileSize ?? 0), v.contentModificationDate ?? .distantPast)
        }
    }
}
