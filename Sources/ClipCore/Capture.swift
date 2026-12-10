import Foundation
import CoreGraphics

/// Modos de captura de tela (domínio puro). Cada um tem seu atalho global configurável.
public enum CaptureMode: String, CaseIterable, Sendable {
    case area, window, fullScreen

    public var title: String {
        switch self {
        case .area: "Capturar área"
        case .window: "Capturar janela"
        case .fullScreen: "Capturar tela cheia"
        }
    }

    /// Padrões que não colidem com ⇧⌘3/4/5 do sistema: ⌃⌥⌘ + 4 (área), 5 (janela), 3 (tela cheia).
    public var defaultShortcut: KeyShortcut {
        let mods = KeyShortcut.cmdKey | KeyShortcut.optionKey | KeyShortcut.controlKey
        switch self {
        case .area: return KeyShortcut(keyCode: 21, modifiers: mods)
        case .window: return KeyShortcut(keyCode: 23, modifiers: mods)
        case .fullScreen: return KeyShortcut(keyCode: 20, modifiers: mods)
        }
    }

    /// Argumentos do utilitário `screencapture` do sistema (sempre `-x`: sem som; arquivo PNG no fim).
    public var screencaptureArguments: [String] {
        switch self {
        case .area: ["-i", "-s", "-x", "-t", "png"]
        case .window: ["-i", "-W", "-x", "-t", "png"]
        case .fullScreen: ["-x", "-t", "png"]
        }
    }
}

/// Atalhos de captura em UserDefaults (chaves `captureHotkey.<modo>`), lidos só pelos Ajustes e no lançamento.
public struct CaptureShortcutStore {
    private let d: UserDefaults
    public init(_ defaults: UserDefaults = .standard) { d = defaults }

    public func shortcut(for mode: CaptureMode) -> KeyShortcut {
        d.string(forKey: "captureHotkey.\(mode.rawValue)").flatMap(KeyShortcut.init(stored:)) ?? mode.defaultShortcut
    }

    public func set(_ shortcut: KeyShortcut, for mode: CaptureMode) {
        d.set(shortcut.stored, forKey: "captureHotkey.\(mode.rawValue)")
    }

    public func reset(_ mode: CaptureMode) { d.removeObject(forKey: "captureHotkey.\(mode.rawValue)") }

    /// `nil` = aceitável; senão o motivo (para a tela de Ajustes). `others` = atalhos já em uso no app.
    public func validate(_ candidate: KeyShortcut, for mode: CaptureMode, panel: KeyShortcut) -> String? {
        if Self.isSystemScreenshotShortcut(candidate) { return "\(candidate.displayString) é um atalho de captura do macOS." }
        if candidate == panel { return "\(candidate.displayString) já abre o painel do Clip." }
        for other in CaptureMode.allCases where other != mode && shortcut(for: other) == candidate {
            return "\(candidate.displayString) já é o atalho de “\(other.title)”."
        }
        return nil
    }

    /// ⇧⌘3, ⇧⌘4, ⇧⌘5 e ⇧⌘6 (com ou sem ⌃ para ir à área de transferência) são do sistema.
    public static func isSystemScreenshotShortcut(_ s: KeyShortcut) -> Bool {
        let base = KeyShortcut.cmdKey | KeyShortcut.shiftKey
        guard s.modifiers & base == base, s.modifiers & KeyShortcut.optionKey == 0 else { return false }
        return [20, 21, 23, 22].contains(s.keyCode) // teclas 3, 4, 5, 6
    }
}

/// Identidade das capturas no histórico (sem mudar o esquema): origem fixa → o card mostra “Captura” no cabeçalho
/// e a busca por “captura” as encontra (source_name está no FTS).
public enum CaptureSource {
    public static let bundleID = "app.clip.mac.capture"
    public static let name = "Captura"
    public static let source = SourceApp(bundleID: bundleID, name: name)
    public static func isCapture(_ item: ClipItem) -> Bool { item.sourceBundleID == bundleID && item.kind == .image }
}

/// Política de espaço/compressão das capturas (pura).
public struct CaptureStoragePolicy: Equatable, Sendable {
    /// PNG até este tamanho entra como está.
    public var pngKeepLimit: Int = 8 * 1024 * 1024
    /// Teto do total de capturas no disco; ao passar, as mais antigas (não fixadas) saem.
    public var budgetBytes: Int64 = 1024 * 1024 * 1024
    public var jpegQuality: Double = 0.85

    public init() {}

    public enum Plan: Equatable, Sendable { case keepPNG, reencodeJPEG }

    public func plan(pngBytes: Int) -> Plan { pngBytes <= pngKeepLimit ? .keepPNG : .reencodeJPEG }

    /// Quais capturas remover (as mais antigas primeiro) para o total caber no orçamento.
    /// `oldestFirst` = (id, bytes) já ordenado por data crescente e sem fixadas. Nunca remove `protecting`.
    public func evictions(totalBytes: Int64, oldestFirst: [(id: UUID, bytes: Int64)], protecting: UUID? = nil) -> [UUID] {
        guard totalBytes > budgetBytes else { return [] }
        var excess = totalBytes - budgetBytes
        var out: [UUID] = []
        for e in oldestFirst where e.id != protecting {
            if excess <= 0 { break }
            out.append(e.id)
            excess -= e.bytes
        }
        return out
    }
}

/// Texto reconhecido por OCR → texto de índice (limita o tamanho no banco, junta linhas).
public enum RecognizedText {
    public static let maxBytes = 8 * 1024

    public static func normalize(lines: [String]) -> String {
        let joined = lines.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: "\n")
        return ClipBuilder.truncateUTF8(joined, maxBytes: maxBytes)
    }
}

/// Anotações (coordenadas em pixels da imagem, origem no canto superior esquerdo).
public enum Annotation: Equatable, Sendable {
    case arrow(from: CGPoint, to: CGPoint)
    case rectangle(CGRect)
    case text(at: CGPoint, String)
    case pixelate(CGRect)

    /// Dois pontos da cabeça da seta (ponta em `to`), proporcionais ao comprimento, com mínimo legível.
    public static func arrowHead(from: CGPoint, to: CGPoint, size: CGFloat) -> (CGPoint, CGPoint)? {
        let dx = to.x - from.x, dy = to.y - from.y
        let len = (dx * dx + dy * dy).squareRoot()
        guard len > 1 else { return nil }
        let head = min(size, len * 0.6)
        let angle = atan2(dy, dx)
        let spread = CGFloat.pi / 7
        func point(_ a: CGFloat) -> CGPoint { CGPoint(x: to.x - head * cos(a), y: to.y - head * sin(a)) }
        return (point(angle - spread), point(angle + spread))
    }

    /// Retângulo normalizado (aceita arrasto em qualquer direção) e preso aos limites da imagem.
    public static func normalizedRect(from a: CGPoint, to b: CGPoint, within size: CGSize) -> CGRect {
        let x0 = max(0, min(a.x, b.x)), y0 = max(0, min(a.y, b.y))
        let x1 = min(size.width, max(a.x, b.x)), y1 = min(size.height, max(a.y, b.y))
        return CGRect(x: x0, y: y0, width: max(0, x1 - x0), height: max(0, y1 - y0))
    }
}
