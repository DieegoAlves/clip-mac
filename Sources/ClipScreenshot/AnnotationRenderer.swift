import AppKit
import CoreGraphics
import ClipCore

/// Desenha anotações sobre a imagem. Usado ao vivo (canvas) e na exportação, com coordenadas em pixels da imagem
/// (origem no canto superior esquerdo — o contexto é invertido para isso).
public enum AnnotationRenderer {
    public static let strokeColor = NSColor.systemRed
    static func lineWidth(for size: CGSize) -> CGFloat { max(3, max(size.width, size.height) / 400) }
    static func fontSize(for size: CGSize) -> CGFloat { max(16, max(size.width, size.height) / 55) }
    static func pixelBlock(for size: CGSize) -> CGFloat { max(8, max(size.width, size.height) / 120) }

    /// `ctx` já está com origem no topo-esquerda e escala 1 = 1 pixel da imagem.
    public static func draw(base: CGImage, annotations: [Annotation], in ctx: CGContext) {
        let size = CGSize(width: base.width, height: base.height)
        ctx.saveGState()
        // A base é desenhada "em pé" mesmo com o contexto invertido.
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(base, in: CGRect(origin: .zero, size: size))
        ctx.restoreGState()

        let lw = lineWidth(for: size)
        for a in annotations {
            switch a {
            case .pixelate(let r): pixelate(base: base, rect: r, block: pixelBlock(for: size), in: ctx)
            case .rectangle(let r):
                ctx.setStrokeColor(strokeColor.cgColor)
                ctx.setLineWidth(lw)
                ctx.stroke(r)
            case .arrow(let from, let to):
                ctx.setStrokeColor(strokeColor.cgColor)
                ctx.setLineWidth(lw)
                ctx.setLineCap(.round)
                ctx.move(to: from)
                ctx.addLine(to: to)
                if let (l, r) = Annotation.arrowHead(from: from, to: to, size: lw * 6) {
                    ctx.move(to: l); ctx.addLine(to: to); ctx.addLine(to: r)
                }
                ctx.strokePath()
            case .text(let p, let s):
                drawText(s, at: p, size: fontSize(for: size), in: ctx)
            }
        }
    }

    private static func drawText(_ s: String, at p: CGPoint, size: CGFloat, in ctx: CGContext) {
        let font = NSFont.boldSystemFont(ofSize: size)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: strokeColor]
        let str = NSAttributedString(string: s, attributes: attrs)
        let prev = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        // Contorno branco leve para legibilidade em qualquer fundo.
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.white.withAlphaComponent(0.9)
        shadow.shadowBlurRadius = size / 8
        shadow.shadowOffset = .zero
        let withShadow = NSMutableAttributedString(attributedString: str)
        withShadow.addAttribute(.shadow, value: shadow, range: NSRange(location: 0, length: withShadow.length))
        withShadow.draw(at: p)
        NSGraphicsContext.current = prev
    }

    /// Pixelização: recorta, reduz a blocos e amplia sem interpolação.
    static func pixelate(base: CGImage, rect: CGRect, block: CGFloat, in ctx: CGContext) {
        let r = rect.integral.intersection(CGRect(x: 0, y: 0, width: base.width, height: base.height))
        guard r.width >= 1, r.height >= 1, let crop = base.cropping(to: r) else { return }
        let sw = max(1, Int((r.width / block).rounded(.up))), sh = max(1, Int((r.height / block).rounded(.up)))
        guard let small = CGContext(data: nil, width: sw, height: sh, bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        small.interpolationQuality = .medium
        small.draw(crop, in: CGRect(x: 0, y: 0, width: sw, height: sh))
        guard let tiny = small.makeImage() else { return }
        ctx.saveGState()
        ctx.interpolationQuality = .none
        ctx.translateBy(x: r.minX, y: r.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(tiny, in: CGRect(x: 0, y: 0, width: r.width, height: r.height))
        ctx.restoreGState()
    }

    /// Exporta a imagem final em PNG (tamanho original).
    public static func renderPNG(base: CGImage, annotations: [Annotation]) -> Data? {
        guard let ctx = CGContext(data: nil, width: base.width, height: base.height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(base.height))
        ctx.scaleBy(x: 1, y: -1)
        draw(base: base, annotations: annotations, in: ctx)
        guard let img = ctx.makeImage() else { return nil }
        let rep = NSBitmapImageRep(cgImage: img)
        return rep.representation(using: .png, properties: [:])
    }
}
