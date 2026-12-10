import AppKit
import CoreGraphics
import ClipCore

extension RGBAColor {
    var cgColor: CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }
    var nsColor: NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: a) }
    init(_ c: NSColor) {
        let s = c.usingColorSpace(.sRGB) ?? NSColor.red
        self.init(r: Double(s.redComponent), g: Double(s.greenComponent), b: Double(s.blueComponent), a: Double(s.alphaComponent))
    }
    /// Luminância percebida (0…1), para escolher texto claro/escuro por cima.
    var luminance: Double { 0.299 * r + 0.587 * g + 0.114 * b }
}

/// Desenha anotações sobre a imagem. Usado ao vivo (editor) e na exportação, sempre em pixels da imagem
/// (origem no canto superior esquerdo: o contexto é y-para-baixo).
public enum AnnotationRenderer {
    static func font(_ size: CGFloat) -> NSFont { .systemFont(ofSize: size, weight: .bold) }

    public static func textSize(_ s: String, fontSize: CGFloat) -> CGSize {
        let z = (s as NSString).size(withAttributes: [.font: font(fontSize)])
        return CGSize(width: ceil(z.width), height: ceil(z.height))
    }

    /// Só as anotações (a base é usada apenas por desfoque/pixelização).
    public static func drawItems(_ items: [AnnotationItem], base: CGImage, in ctx: CGContext) {
        for it in items { draw(it, base: base, in: ctx) }
    }

    /// Base + anotações.
    public static func draw(base: CGImage, items: [AnnotationItem], in ctx: CGContext) {
        let size = CGSize(width: base.width, height: base.height)
        ctx.saveGState()
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(base, in: CGRect(origin: .zero, size: size))
        ctx.restoreGState()
        drawItems(items, base: base, in: ctx)
    }

    public static func draw(_ it: AnnotationItem, base: CGImage, in ctx: CGContext) {
        let color = it.style.color.cgColor
        let lw = it.style.lineWidth
        let b = it.bounds
        ctx.saveGState()
        defer { ctx.restoreGState() }
        switch it.kind {
        case .arrow:
            let head = max(lw * 4, 14)
            ctx.setStrokeColor(color); ctx.setFillColor(color)
            ctx.setLineWidth(lw); ctx.setLineCap(.round); ctx.setLineJoin(.round)
            if let (l, r) = AnnotationItem.arrowHead(from: it.start, to: it.end, size: head) {
                let mid = CGPoint(x: (l.x + r.x) / 2, y: (l.y + r.y) / 2)
                ctx.move(to: it.start); ctx.addLine(to: mid); ctx.strokePath()
                ctx.move(to: it.end); ctx.addLine(to: l); ctx.addLine(to: r); ctx.closePath(); ctx.fillPath()
            }
        case .line:
            ctx.setStrokeColor(color); ctx.setLineWidth(lw); ctx.setLineCap(.round)
            ctx.move(to: it.start); ctx.addLine(to: it.end); ctx.strokePath()
        case .rectangle:
            ctx.setStrokeColor(color); ctx.setLineWidth(lw); ctx.setLineJoin(.round)
            ctx.stroke(b.insetBy(dx: lw / 2, dy: lw / 2))
        case .ellipse:
            ctx.setStrokeColor(color); ctx.setLineWidth(lw)
            ctx.strokeEllipse(in: b.insetBy(dx: lw / 2, dy: lw / 2))
        case .highlight:
            ctx.setFillColor(it.style.color.nsColor.withAlphaComponent(0.4).cgColor)
            ctx.fill(b)
        case .blur:
            soften(base: base, rect: b, block: max(8, max(CGFloat(base.width), CGFloat(base.height)) / 160), smooth: true, in: ctx)
        case .pixelate:
            soften(base: base, rect: b, block: max(8, max(CGFloat(base.width), CGFloat(base.height)) / 120), smooth: false, in: ctx)
        case .text:
            drawText(it.text, at: b.origin, size: it.style.fontSize, color: it.style.color, in: ctx)
        case .step:
            ctx.setFillColor(color)
            ctx.fillEllipse(in: b)
            let fg = it.style.color.luminance > 0.62 ? RGBAColor.black : RGBAColor.white
            let s = "\(it.number)"
            let fs = b.height * 0.56
            let z = textSize(s, fontSize: fs)
            drawText(s, at: CGPoint(x: b.midX - z.width / 2, y: b.midY - z.height / 2), size: fs, color: fg, halo: false, in: ctx)
        }
    }

    private static func drawText(_ s: String, at p: CGPoint, size: CGFloat, color: RGBAColor, halo: Bool = true, in ctx: CGContext) {
        let prev = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        defer { NSGraphicsContext.current = prev }
        var attrs: [NSAttributedString.Key: Any] = [.font: font(size), .foregroundColor: color.nsColor]
        if halo {
            let shadow = NSShadow()
            shadow.shadowColor = (color.luminance > 0.55 ? NSColor.black : NSColor.white).withAlphaComponent(0.55)
            shadow.shadowBlurRadius = size / 10
            shadow.shadowOffset = .zero
            attrs[.shadow] = shadow
        }
        (s as NSString).draw(at: p, withAttributes: attrs)
    }

    /// Desfoque (reduz e amplia suavizando) ou pixelização (amplia sem interpolação) do recorte sob `rect`.
    static func soften(base: CGImage, rect: CGRect, block: CGFloat, smooth: Bool, in ctx: CGContext) {
        let r = rect.integral.intersection(CGRect(x: 0, y: 0, width: base.width, height: base.height))
        guard r.width >= 1, r.height >= 1, let crop = base.cropping(to: r) else { return }
        let sw = max(1, Int((r.width / block).rounded(.up))), sh = max(1, Int((r.height / block).rounded(.up)))
        guard let small = CGContext(data: nil, width: sw, height: sh, bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        small.interpolationQuality = .high
        small.draw(crop, in: CGRect(x: 0, y: 0, width: sw, height: sh))
        guard let tiny = small.makeImage() else { return }
        ctx.saveGState()
        ctx.clip(to: r)
        ctx.interpolationQuality = smooth ? .high : .none
        ctx.translateBy(x: r.minX, y: r.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(tiny, in: CGRect(x: 0, y: 0, width: r.width, height: r.height))
        ctx.restoreGState()
    }

    /// Recorta `crop` (pixels) da base com as anotações já desenhadas.
    public static func render(base: CGImage, crop: CGRect? = nil, items: [AnnotationItem]) -> CGImage? {
        let full = CGRect(x: 0, y: 0, width: base.width, height: base.height)
        let r = (crop ?? full).integral.intersection(full)
        guard r.width >= 1, r.height >= 1 else { return nil }
        let space = base.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: Int(r.width), height: Int(r.height), bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.translateBy(x: 0, y: r.height)
        ctx.scaleBy(x: 1, y: -1)          // y para baixo
        ctx.translateBy(x: -r.minX, y: -r.minY)
        draw(base: base, items: items, in: ctx)
        return ctx.makeImage()
    }

    public static func png(_ image: CGImage) -> Data? {
        NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }
    public static func jpeg(_ image: CGImage, quality: Double) -> Data? {
        NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: quality])
    }

    /// Compatibilidade: PNG da imagem inteira com as anotações.
    public static func renderPNG(base: CGImage, items: [AnnotationItem]) -> Data? {
        render(base: base, items: items).flatMap(png)
    }
}
