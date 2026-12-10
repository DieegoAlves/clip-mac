import Foundation
import CoreGraphics

/// Alças de redimensionamento de um retângulo (cantos e lados). Coordenadas com origem no topo-esquerdo (y cresce para baixo).
public enum SelectionHandle: CaseIterable, Sendable {
    case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left

    public var movesLeft: Bool { self == .topLeft || self == .left || self == .bottomLeft }
    public var movesRight: Bool { self == .topRight || self == .right || self == .bottomRight }
    public var movesTop: Bool { self == .topLeft || self == .top || self == .topRight }
    public var movesBottom: Bool { self == .bottomLeft || self == .bottom || self == .bottomRight }
}

public enum SelectionHit: Equatable, Sendable {
    case handle(SelectionHandle)
    case inside
    case outside
}

/// Geometria pura da seleção (arrastar, mover, redimensionar), em pixels da imagem congelada. Sem AppKit → testável.
public enum SelectionGeometry {
    public static let minimumSide: CGFloat = 8

    public static func handlePoint(_ h: SelectionHandle, in r: CGRect) -> CGPoint {
        let x: CGFloat = h.movesLeft ? r.minX : (h.movesRight ? r.maxX : r.midX)
        let y: CGFloat = h.movesTop ? r.minY : (h.movesBottom ? r.maxY : r.midY)
        return CGPoint(x: x, y: y)
    }

    /// Alça sob o ponto (tolerância `radius`), senão dentro/fora. Cantos têm prioridade sobre lados.
    public static func hitTest(_ p: CGPoint, rect r: CGRect, radius: CGFloat) -> SelectionHit {
        let order: [SelectionHandle] = [.topLeft, .topRight, .bottomRight, .bottomLeft, .top, .right, .bottom, .left]
        var best: (SelectionHandle, CGFloat)?
        for h in order {
            let hp = handlePoint(h, in: r)
            let d = hypot(p.x - hp.x, p.y - hp.y)
            if d <= radius, best == nil || d < best!.1 - 0.001 { best = (h, d) }
        }
        if let b = best { return .handle(b.0) }
        return r.contains(p) ? .inside : .outside
    }

    /// Retângulo do arrasto inicial (qualquer direção), preso a `bounds`.
    public static func rect(from a: CGPoint, to b: CGPoint, within bounds: CGRect) -> CGRect {
        let x0 = max(bounds.minX, min(a.x, b.x)), y0 = max(bounds.minY, min(a.y, b.y))
        let x1 = min(bounds.maxX, max(a.x, b.x)), y1 = min(bounds.maxY, max(a.y, b.y))
        return CGRect(x: x0, y: y0, width: max(0, x1 - x0), height: max(0, y1 - y0))
    }

    /// Move sem sair de `bounds` (o tamanho é preservado).
    public static func move(_ r: CGRect, by d: CGVector, within bounds: CGRect) -> CGRect {
        var o = CGPoint(x: r.minX + d.dx, y: r.minY + d.dy)
        o.x = max(bounds.minX, min(o.x, bounds.maxX - r.width))
        o.y = max(bounds.minY, min(o.y, bounds.maxY - r.height))
        return CGRect(origin: o, size: r.size)
    }

    /// Arrasta a alça `h` até `p`: só as bordas envolvidas mudam, nunca abaixo de `minSide` e nunca fora de `bounds`.
    public static func resize(_ r: CGRect, handle h: SelectionHandle, to p: CGPoint, within bounds: CGRect, minSide: CGFloat = minimumSide) -> CGRect {
        var l = r.minX, t = r.minY, rt = r.maxX, b = r.maxY
        if h.movesLeft { l = max(bounds.minX, min(p.x, rt - minSide)) }
        if h.movesRight { rt = min(bounds.maxX, max(p.x, l + minSide)) }
        if h.movesTop { t = max(bounds.minY, min(p.y, b - minSide)) }
        if h.movesBottom { b = min(bounds.maxY, max(p.y, t + minSide)) }
        return CGRect(x: l, y: t, width: rt - l, height: b - t)
    }

    /// “1280 × 720” (pixels reais).
    public static func dimensionsLabel(_ r: CGRect) -> String { "\(Int(r.width.rounded())) × \(Int(r.height.rounded()))" }

    /// Onde pôr a barra de ferramentas: abaixo da seleção; se não couber, acima; se não couber, dentro (rodapé).
    /// Sempre alinhada à direita da seleção e presa à área visível.
    public static func toolbarFrame(for selection: CGRect, size: CGSize, within bounds: CGRect, gap: CGFloat = 10) -> CGRect {
        var y = selection.maxY + gap
        if y + size.height > bounds.maxY {
            y = selection.minY - gap - size.height
            if y < bounds.minY { y = max(bounds.minY, selection.maxY - gap - size.height) }
        }
        var x = selection.maxX - size.width
        x = max(bounds.minX, min(x, bounds.maxX - size.width))
        return CGRect(x: x, y: y, width: size.width, height: size.height)
    }
}
