import AppKit
import ClipCore

/// Preview de texto para itens rich sem `public.utf8-plain-text` (só RTF/HTML): lê só a UTI rica, uma vez,
/// só para o card visível.
enum RichTextPreview {
    @MainActor
    static func text(for item: ClipItem, loader: ThumbnailLoader) -> String? {
        let srcs = (try? loader.repositoryForPreview.sources(of: item.id) { PasteboardTypes.richTextTypes.contains($0) }) ?? []
        for s in srcs {
            guard case .inline(let data) = s.location, data.count < 256 * 1024 else { continue }
            switch s.uti {
            case PasteboardTypes.rtf:
                if let a = NSAttributedString(rtf: data, documentAttributes: nil) {
                    return ClipBuilder.truncateUTF8(a.string, maxBytes: ClipBuilder.previewByteLimit)
                }
            case PasteboardTypes.html:
                if let html = String(data: data, encoding: .utf8), let t = TextHeuristics.stripHTML(html) { return t }
            default: continue
            }
        }
        return nil
    }
}
