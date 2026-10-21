import Foundation

public enum PasteMode: Equatable, Sendable {
    /// Return: recola fiel — todas as UTIs, no agrupamento e na ordem originais.
    case original
    /// ⇧Return: só texto puro.
    case plainText
}

/// O que será escrito no pasteboard antes do ⌘V sintético.
public enum PastePlan: Equatable, Sendable {
    case representations([RawRepresentation])
    case plainText(String)
}

/// Decide (sem tocar em AppKit) o que recolar. Pura e testável.
public enum PastePlanner {
    public static func plan(reps: [RawRepresentation], mode: PasteMode) -> PastePlan {
        switch mode {
        case .original:
            return .representations(reps)
        case .plainText:
            if let text = plainText(from: reps) { return .plainText(text) }
            // Sem texto puro possível (imagem, PDF, proprietário): cola o original em vez de nada.
            return .representations(reps)
        }
    }

    /// Texto puro de um item: a UTI de texto se existir; senão, os caminhos dos arquivos copiados.
    public static func plainText(from reps: [RawRepresentation]) -> String? {
        if let text = KindDetector.plainText(in: reps) { return text }
        let files = KindDetector.fileURLs(in: reps)
        if !files.isEmpty { return files.map(\.path).joined(separator: "\n") }
        return nil
    }
}
