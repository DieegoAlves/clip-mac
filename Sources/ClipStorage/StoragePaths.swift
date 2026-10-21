import Foundation

public struct StoragePaths: Sendable {
    public let root: URL
    public var database: URL { root.appendingPathComponent("clip.sqlite") }
    public var blobs: URL { root.appendingPathComponent("Blobs", isDirectory: true) }
    public var thumbs: URL { root.appendingPathComponent("Thumbs", isDirectory: true) }

    public init(root: URL) { self.root = root }

    /// `~/Library/Application Support/Clip` (ou `CLIP_DATA_DIR`, para testes/dev).
    public static func `default`() -> StoragePaths {
        if let override = ProcessInfo.processInfo.environment["CLIP_DATA_DIR"], !override.isEmpty {
            return StoragePaths(root: URL(fileURLWithPath: override, isDirectory: true))
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return StoragePaths(root: base.appendingPathComponent("Clip", isDirectory: true))
    }
}
