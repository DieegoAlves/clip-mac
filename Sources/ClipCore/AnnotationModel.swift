import Foundation
import CoreGraphics

public struct RGBAColor: Equatable, Sendable {
    public var r: Double, g: Double, b: Double, a: Double
    public init(r: Double, g: Double, b: Double, a: Double = 1) { self.r = r; self.g = g; self.b = b; self.a = a }

    public static let red = RGBAColor(r: 1, g: 0.231, b: 0.188)
    public static let orange = RGBAColor(r: 1, g: 0.584, b: 0)
    public static let yellow = RGBAColor(r: 1, g: 0.8, b: 0)
    public static let green = RGBAColor(r: 0.204, g: 0.78, b: 0.349)
    public static let blue = RGBAColor(r: 0, g: 0.478, b: 1)
    public static let purple = RGBAColor(r: 0.686, g: 0.322, b: 0.871)
    public static let white = RGBAColor(r: 1, g: 1, b: 1)
    public static let black = RGBAColor(r: 0.08, g: 0.08, b: 0.08)
    public static let palette: [RGBAColor] = [.red, .orange, .yellow, .green, .blue, .purple, .white, .black]

    /// "RRGGBBAA" em hexadecimal.
    public var hex: String {
        func c(_ v: Double) -> Int { Int((max(0, min(1, v)) * 255).rounded()) }
        return String(format: "%02X%02X%02X%02X", c(r), c(g), c(b), c(a))
    }

    public init?(hex: String) {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard s.count == 8 || s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        if s.count == 8 {
            self.init(r: Double((v >> 24) & 255) / 255, g: Double((v >> 16) & 255) / 255, b: Double((v >> 8) & 255) / 255, a: Double(v & 255) / 255)
        } else {
            self.init(r: Double((v >> 16) & 255) / 255, g: Double((v >> 8) & 255) / 255, b: Double(v & 255) / 255)
        }
    }
}

public struct AnnotationStyle: Equatable, Sendable {
    public var color: RGBAColor
    public var lineWidth: CGFloat
    public var fontSize: CGFloat
    public init(color: RGBAColor = .red, lineWidth: CGFloat = 4, fontSize: CGFloat = 28) {
        self.color = color; self.lineWidth = lineWidth; self.fontSize = fontSize
    }
    public static let widths: [CGFloat] = [2, 4, 6, 10]
    public static let fontSizes: [CGFloat] = [16, 22, 28, 40, 56]
}

/// Lembra a última cor/espessura/fonte usadas (UserDefaults; lido só quando o editor abre).
public struct AnnotationStyleStore {
    private let d: UserDefaults
    public init(_ defaults: UserDefaults = .standard) { d = defaults }

    public func load() -> AnnotationStyle {
        var s = AnnotationStyle()
        if let h = d.string(forKey: "editor.color"), let c = RGBAColor(hex: h) { s.color = c }
        let w = d.double(forKey: "editor.lineWidth"); if w >= 1 && w <= 40 { s.lineWidth = w }
        let f = d.double(forKey: "editor.fontSize"); if f >= 8 && f <= 200 { s.fontSize = f }
        return s
    }

    public func save(_ s: AnnotationStyle) {
        d.set(s.color.hex, forKey: "editor.color")
        d.set(Double(s.lineWidth), forKey: "editor.lineWidth")
        d.set(Double(s.fontSize), forKey: "editor.fontSize")
    }
}

public enum AnnotationKind: String, CaseIterable, Sendable {
    case arrow, line, rectangle, ellipse, highlight, blur, pixelate, text, step

    public var title: String {
        switch self {
        case .arrow: "Seta"
        case .line: "Linha"
        case .rectangle: "Retângulo"
        case .ellipse: "Elipse"
        case .highlight: "Destaque"
        case .blur: "Desfoque"
        case .pixelate: "Pixelizar"
        case .text: "Texto"
        case .step: "Passo numerado"
        }
    }
    /// Dois pontos (extremidades) em vez de um retângulo.
    public var isLinear: Bool { self == .arrow || self == .line }
}

/// Uma anotação. Geometria em pixels da imagem (origem no topo-esquerdo): `start`/`end` são as extremidades de
/// seta/linha, ou dois cantos opostos dos demais (texto e passo guardam o tamanho medido em `end`).
public struct AnnotationItem: Equatable, Identifiable, Sendable {
    public var id = UUID()
    public var kind: AnnotationKind
    public var start: CGPoint
    public var end: CGPoint
    public var style: AnnotationStyle
    public var text: String = ""
    public var number: Int = 0

    public init(kind: AnnotationKind, start: CGPoint, end: CGPoint, style: AnnotationStyle, text: String = "", number: Int = 0) {
        self.kind = kind; self.start = start; self.end = end; self.style = style; self.text = text; self.number = number
    }

    public var bounds: CGRect {
        CGRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y))
    }

    /// Diâmetro do círculo de passo (proporcional à fonte).
    public static func stepDiameter(for fontSize: CGFloat) -> CGFloat { fontSize * 1.5 }

    public func translated(by d: CGVector) -> AnnotationItem {
        var c = self
        c.start = CGPoint(x: start.x + d.dx, y: start.y + d.dy)
        c.end = CGPoint(x: end.x + d.dx, y: end.y + d.dy)
        return c
    }

    /// Alças editáveis: seta/linha = as duas pontas (usam `.topLeft` = início e `.bottomRight` = fim); texto = só o canto
    /// inferior direito (escala a fonte); passo = canto inferior direito (escala o círculo); demais = as 8.
    public var handles: [SelectionHandle] {
        switch kind {
        case .arrow, .line: [.topLeft, .bottomRight]
        case .text, .step: [.bottomRight]
        default: SelectionHandle.allCases
        }
    }

    public func handlePoint(_ h: SelectionHandle) -> CGPoint {
        if kind.isLinear { return h == .topLeft ? start : end }
        return SelectionGeometry.handlePoint(h, in: bounds)
    }

    /// Resultado de arrastar a alça `h` até `p`, preso a `bounds`.
    public func resized(handle h: SelectionHandle, to p: CGPoint, within area: CGRect) -> AnnotationItem {
        var c = self
        let q = CGPoint(x: max(area.minX, min(area.maxX, p.x)), y: max(area.minY, min(area.maxY, p.y)))
        switch kind {
        case .arrow, .line:
            if h == .topLeft { c.start = q } else { c.end = q }
        case .text:
            let b = bounds
            guard b.width > 1 else { return c }
            let newW = max(12, q.x - b.minX)
            let k = newW / b.width
            c.style.fontSize = max(8, min(200, style.fontSize * k))
            c.end = CGPoint(x: b.minX + b.width * k, y: b.minY + b.height * k)
        case .step:
            let b = bounds
            let d = max(12, min(q.x - b.minX, q.y - b.minY))
            c.style.fontSize = d / 1.5
            c.end = CGPoint(x: b.minX + d, y: b.minY + d)
        default:
            let r = SelectionGeometry.resize(bounds, handle: h, to: q, within: area, minSide: 4)
            c.start = r.origin
            c.end = CGPoint(x: r.maxX, y: r.maxY)
        }
        return c
    }

    /// Distância mínima ao desenho (para clicar/selecionar): traço = perto da linha; preenchidos/texto = dentro.
    public func hit(_ p: CGPoint, tolerance t: CGFloat) -> Bool {
        let slop = t + style.lineWidth / 2
        switch kind {
        case .arrow, .line:
            return Self.distance(from: p, toSegment: start, end) <= slop
        case .rectangle:
            let b = bounds
            return b.insetBy(dx: -slop, dy: -slop).contains(p) && !b.insetBy(dx: slop, dy: slop).contains(p)
        case .ellipse:
            let b = bounds
            guard b.width > 0, b.height > 0 else { return false }
            let nx = (p.x - b.midX) / (b.width / 2), ny = (p.y - b.midY) / (b.height / 2)
            let rho = hypot(nx, ny)
            let tol = slop / max(1, min(b.width, b.height) / 2)
            return abs(rho - 1) <= tol
        case .highlight, .blur, .pixelate, .text, .step:
            return bounds.insetBy(dx: -t, dy: -t).contains(p)
        }
    }

    static func distance(from p: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let len2 = dx * dx + dy * dy
        guard len2 > 0 else { return hypot(p.x - a.x, p.y - a.y) }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / len2))
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }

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
}

/// Lista de anotações com desfazer/refazer por instantâneos (a lista é pequena; instantâneo = cópia barata).
public struct AnnotationDocument: Equatable, Sendable {
    public private(set) var items: [AnnotationItem] = []
    private var undoStack: [[AnnotationItem]] = []
    private var redoStack: [[AnnotationItem]] = []

    public init(items: [AnnotationItem] = []) { self.items = items }

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    /// Guarda o estado atual como ponto de desfazer (chame uma vez antes de uma mudança ou de um gesto inteiro).
    public mutating func checkpoint() {
        undoStack.append(items)
        redoStack.removeAll()
        if undoStack.count > 200 { undoStack.removeFirst() }
    }

    /// Gesto que terminou sem alterar nada: descarta o ponto de desfazer.
    public mutating func discardCheckpointIfUnchanged() {
        if undoStack.last == items { undoStack.removeLast() }
    }

    public mutating func undo() {
        guard let prev = undoStack.popLast() else { return }
        redoStack.append(items)
        items = prev
    }

    public mutating func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(items)
        items = next
    }

    /// Próximo número de passo (1, 2, 3…): maior existente + 1.
    public var nextStepNumber: Int { (items.filter { $0.kind == .step }.map(\.number).max() ?? 0) + 1 }

    public mutating func add(_ item: AnnotationItem) { checkpoint(); items.append(item) }

    /// Atualiza sem criar ponto de desfazer (use dentro de um gesto já com `checkpoint()`).
    public mutating func replaceLive(_ item: AnnotationItem) {
        if let i = items.firstIndex(where: { $0.id == item.id }) { items[i] = item }
    }
    public mutating func appendLive(_ item: AnnotationItem) { items.append(item) }
    public mutating func removeLive(id: UUID) { items.removeAll { $0.id == id } }

    public mutating func update(_ item: AnnotationItem) {
        guard items.contains(where: { $0.id == item.id }) else { return }
        checkpoint()
        replaceLive(item)
    }

    public mutating func delete(id: UUID) {
        guard items.contains(where: { $0.id == id }) else { return }
        checkpoint()
        removeLive(id: id)
    }

    public func item(id: UUID) -> AnnotationItem? { items.first { $0.id == id } }

    /// Anotação mais acima (a última desenhada) sob o ponto.
    public func hitTest(_ p: CGPoint, tolerance: CGFloat) -> UUID? {
        items.last { $0.hit(p, tolerance: tolerance) }?.id
    }
}
