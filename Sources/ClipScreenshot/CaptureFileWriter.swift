import AppKit
import ClipCore

/// Codifica e grava a captura em arquivo (PNG ou JPEG), sem sobrescrever nada.
public enum CaptureFileWriter {
    public enum WriteError: Error { case encodeFailed, writeFailed(String) }

    public static func encode(_ image: CGImage, format: ImageFileFormat, jpegQuality: Double = 0.9) -> Data? {
        switch format {
        case .png: AnnotationRenderer.png(image)
        case .jpeg: AnnotationRenderer.jpeg(image, quality: jpegQuality)
        }
    }

    /// Salva na pasta padrão com nome de data/hora; cria a pasta se preciso.
    @discardableResult
    public static func save(_ image: CGImage, settings: CaptureSaveSettings, now: Date = Date()) throws -> URL {
        guard let data = encode(image, format: settings.format, jpegQuality: settings.jpegQuality) else { throw WriteError.encodeFailed }
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: settings.folder, withIntermediateDirectories: true)
            let url = SaveNaming.uniqueURL(in: settings.folder, fileName: SaveNaming.fileName(date: now, format: settings.format)) { fm.fileExists(atPath: $0.path) }
            try data.write(to: url, options: .withoutOverwriting)
            return url
        } catch { throw WriteError.writeFailed("\(error.localizedDescription)") }
    }

    /// Grava em um caminho escolhido (NSSavePanel); o formato vem da extensão (.jpg/.jpeg → JPEG, senão PNG).
    public static func write(_ image: CGImage, to url: URL, jpegQuality: Double = 0.9) throws {
        let ext = url.pathExtension.lowercased()
        let format: ImageFileFormat = (ext == "jpg" || ext == "jpeg") ? .jpeg : .png
        guard let data = encode(image, format: format, jpegQuality: jpegQuality) else { throw WriteError.encodeFailed }
        do { try data.write(to: url, options: .atomic) } catch { throw WriteError.writeFailed("\(error.localizedDescription)") }
    }
}
