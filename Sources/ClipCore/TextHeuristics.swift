import Foundation

/// Heurísticas baratas de apresentação (sem I/O).
public enum TextHeuristics {
    /// Parece código? (para o card de texto usar fonte monoespaçada). Conservadora: prefere falso-negativo.
    public static func looksLikeCode(_ s: String) -> Bool {
        let lines = s.split(separator: "\n", omittingEmptySubsequences: true).prefix(24)
        guard lines.count >= 2 else {
            let t = s.trimmingCharacters(in: .whitespaces)
            return t.hasPrefix("<") && t.hasSuffix(">") || t.contains("=>") || t.contains("();")
        }
        var score = 0
        for l in lines {
            let t = l.trimmingCharacters(in: .whitespaces)
            if t.hasSuffix(";") || t.hasSuffix("{") || t.hasSuffix("}") || t.hasSuffix(")") && t.contains("(") { score += 1 }
            if l.hasPrefix("    ") || l.hasPrefix("\t") { score += 1 }
            for kw in ["func ", "let ", "var ", "const ", "import ", "class ", "def ", "return ", "if (", "for (", "#include", "</", "=> "] where t.contains(kw) {
                score += 1
                break
            }
        }
        return Double(score) / Double(lines.count) >= 0.6
    }

    /// Texto de preview para RTF/HTML sem texto puro: remove tags e entidades comuns (HTML) —
    /// RTF é decodificado no UI (AppKit). Devolve `nil` se não sobrar nada.
    public static func stripHTML(_ html: String, maxBytes: Int = 2048) -> String? {
        var out = ""
        var inTag = false
        for ch in html {
            if ch == "<" { inTag = true; continue }
            if ch == ">" { inTag = false; out.append(" "); continue }
            if !inTag { out.append(ch) }
        }
        for (k, v) in ["&nbsp;": " ", "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'"] {
            out = out.replacingOccurrences(of: k, with: v)
        }
        let collapsed = out.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        guard !collapsed.isEmpty else { return nil }
        return ClipBuilder.truncateUTF8(collapsed, maxBytes: maxBytes)
    }

    /// `#RGB`/`#RRGGBB`/`#RRGGBBAA` → componentes 0…1 (para o swatch do card de cor).
    public static func hexColor(_ s: String) -> (r: Double, g: Double, b: Double, a: Double)? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.hasPrefix("#") else { return nil }
        var hex = String(t.dropFirst())
        if hex.count == 3 || hex.count == 4 { hex = hex.map { "\($0)\($0)" }.joined() }
        guard hex.count == 6 || hex.count == 8, let v = UInt64(hex, radix: 16) else { return nil }
        let hasAlpha = hex.count == 8
        let r = Double((v >> (hasAlpha ? 24 : 16)) & 0xFF) / 255
        let g = Double((v >> (hasAlpha ? 16 : 8)) & 0xFF) / 255
        let b = Double((v >> (hasAlpha ? 8 : 0)) & 0xFF) / 255
        let a = hasAlpha ? Double(v & 0xFF) / 255 : 1
        return (r, g, b, a)
    }
}
