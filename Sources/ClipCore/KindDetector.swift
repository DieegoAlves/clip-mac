import Foundation
import UniformTypeIdentifiers

/// Detecção determinística de `ClipKind`, na ordem de prioridade do plano (3.3):
/// arquivo(s) → documento de app → PDF → imagem → cor → link → rich text → texto → other.
public enum KindDetector {
    public static let documentExtensions: Set<String> = [
        "docx", "doc", "dotx", "pages", "xlsx", "xls", "numbers", "key", "pptx", "ppt",
        "odt", "ods", "odp", "rtfd",
    ]

    public static func detect(_ reps: [RawRepresentation]) -> ClipKind {
        let utis = Set(reps.map(\.uti))

        let fileURLs = fileURLs(in: reps)
        if !fileURLs.isEmpty {
            let kinds = Set(fileURLs.map(kindForFile))
            return kinds.count == 1 ? kinds.first! : .file
        }
        if utis.contains(where: isProprietaryDocumentType) { return .document }
        if utis.contains(PasteboardTypes.pdf) { return .pdf }
        if !utis.isDisjoint(with: PasteboardTypes.imageTypes) { return .image }
        if utis.contains(PasteboardTypes.color) { return .color }

        let plain = plainText(in: reps)
        if let plain, isHexColor(plain) { return .color }
        let hasRich = !utis.isDisjoint(with: PasteboardTypes.richTextTypes)
        if !hasRich {
            if utis.contains(PasteboardTypes.url) { return .link }
            if let plain, isSingleWebURL(plain) { return .link }
        }
        if hasRich { return .richText }
        if plain != nil || !utis.isDisjoint(with: PasteboardTypes.plainTextTypes) { return .text }
        return .other
    }

    // MARK: - Arquivos

    public static func fileURLs(in reps: [RawRepresentation]) -> [URL] {
        reps.filter { $0.uti == PasteboardTypes.fileURL }.compactMap { rep in
            guard let s = String(data: rep.data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !s.isEmpty, let url = URL(string: s), url.isFileURL else { return nil }
            return url
        }
    }

    public static func kindForFile(_ url: URL) -> ClipKind {
        let ext = url.pathExtension.lowercased()
        if ext == "pdf" { return .pdf }
        if documentExtensions.contains(ext) { return .document }
        if let type = UTType(filenameExtension: ext) {
            if type.conforms(to: .pdf) { return .pdf }
            if type.conforms(to: .image) { return .image }
            if type.conforms(to: .presentation) || type.conforms(to: .spreadsheet) { return .document }
        }
        return .file
    }

    public static func fileUTI(for url: URL) -> String? {
        UTType(filenameExtension: url.pathExtension.lowercased())?.identifier
    }

    static func isProprietaryDocumentType(_ uti: String) -> Bool {
        let u = uti.lowercased()
        return u.hasPrefix("com.apple.iwork.") || u.hasPrefix("com.microsoft.word")
            || u.hasPrefix("com.microsoft.excel") || u.hasPrefix("com.microsoft.powerpoint")
            || u.hasPrefix("org.openxmlformats.")
    }

    // MARK: - Texto

    public static func plainText(in reps: [RawRepresentation]) -> String? {
        for type in [PasteboardTypes.utf8Text, PasteboardTypes.plainText, PasteboardTypes.legacyString] {
            if let rep = reps.first(where: { $0.uti == type }), let s = String(data: rep.data, encoding: .utf8) {
                return s
            }
        }
        return nil
    }

    static func isHexColor(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.hasPrefix("#"), [4, 5, 7, 9].contains(t.count) else { return false }
        return t.dropFirst().allSatisfy(\.isHexDigit)
    }

    static func isSingleWebURL(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              let url = URL(string: t), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", url.host?.isEmpty == false else { return false }
        return true
    }
}
