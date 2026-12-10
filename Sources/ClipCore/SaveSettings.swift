import Foundation

public enum ImageFileFormat: String, CaseIterable, Sendable {
    case png, jpeg
    public var fileExtension: String { self == .png ? "png" : "jpg" }
    public var title: String { self == .png ? "PNG" : "JPEG" }
}

/// Onde e como salvar uma captura em arquivo (Ajustes). Lido só quando o usuário salva/abre os Ajustes.
public struct CaptureSaveSettings: Equatable, Sendable {
    public var folder: URL
    public var format: ImageFileFormat
    public var jpegQuality: Double = 0.9

    public init(folder: URL, format: ImageFileFormat = .png) { self.folder = folder; self.format = format }

    /// `~/Pictures/Clip`.
    public static func defaultFolder(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        home.appendingPathComponent("Pictures", isDirectory: true).appendingPathComponent("Clip", isDirectory: true)
    }

    public static func load(_ d: UserDefaults = .standard, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> CaptureSaveSettings {
        let folder = d.string(forKey: "capture.saveFolder").flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) } ?? defaultFolder(home: home)
        let format = d.string(forKey: "capture.saveFormat").flatMap(ImageFileFormat.init(rawValue:)) ?? .png
        return CaptureSaveSettings(folder: folder, format: format)
    }

    public func save(_ d: UserDefaults = .standard) {
        d.set(folder.path, forKey: "capture.saveFolder")
        d.set(format.rawValue, forKey: "capture.saveFormat")
    }
}

public enum SaveNaming {
    /// “Clip 2026-12-10 14.32.05.png” (sem “:” — o Finder troca por “/”).
    public static func fileName(date: Date, format: ImageFileFormat, timeZone: TimeZone = .current) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = timeZone
        f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return "Clip \(f.string(from: date)).\(format.fileExtension)"
    }

    /// Não sobrescreve: se o nome existe, acrescenta “ 2”, “ 3”… antes da extensão.
    public static func uniqueURL(in folder: URL, fileName: String, exists: (URL) -> Bool) -> URL {
        let base = (fileName as NSString).deletingPathExtension
        let ext = (fileName as NSString).pathExtension
        var url = folder.appendingPathComponent(fileName)
        var n = 2
        while exists(url) {
            url = folder.appendingPathComponent("\(base) \(n).\(ext)")
            n += 1
        }
        return url
    }
}
