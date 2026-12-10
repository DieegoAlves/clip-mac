import AppKit
import ClipCore

enum CardMetrics {
    static let width: CGFloat = 208
    static let height: CGFloat = 228
    static let headerHeight: CGFloat = 30
    static let footerHeight: CGFloat = 26
    static let radius: CGFloat = 12
}

enum CardStyle {
    case text, image, pdf, document, link, color, generic
    init(_ kind: ClipKind) {
        switch kind {
        case .text, .richText: self = .text
        case .image: self = .image
        case .pdf: self = .pdf
        case .document: self = .document
        case .link: self = .link
        case .color: self = .color
        case .file, .other: self = .generic
        }
    }
}

enum CardFormat {
    nonisolated(unsafe) static let relative: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .short
        return f
    }()
    nonisolated(unsafe) static let bytes: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.countStyle = .file
        return f
    }()

    static func kindLabel(_ kind: ClipKind) -> String {
        switch kind {
        case .text: "Texto"
        case .richText: "Texto rico"
        case .image: "Imagem"
        case .pdf: "PDF"
        case .document: "Documento"
        case .file: "Arquivo"
        case .link: "Link"
        case .color: "Cor"
        case .other: "Outro"
        }
    }

    /// Cor estável por app de origem (barra do topo do card): matiz do hash do bundle id, escura o bastante
    /// para texto branco com contraste ≥ 4,5:1.
    static func headerColor(for bundleID: String?) -> NSColor {
        guard let id = bundleID, !id.isEmpty else { return NSColor(hue: 0.6, saturation: 0.08, brightness: 0.40, alpha: 1) }
        var h: UInt64 = 1469598103934665603
        for b in id.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return NSColor(hue: CGFloat(h % 360) / 360, saturation: 0.58, brightness: 0.46, alpha: 1)
    }
}

/// Card desenhado à mão numa única NSView (sem subviews): custo mínimo de RAM/CPU por card.
/// Layout (flipped): cabeçalho colorido (app de origem) · corpo por tipo · rodapé de metadados.
@MainActor
final class CardView: NSView {
    struct State {
        var item: ClipItem
        var selected = false
        var pinned = false
        var thumb: Thumbnail?
        var thumbLoaded = false
        var richText: String?
    }

    var state: State? { didSet { needsDisplay = true; updateAccessibility() } }
    var onClick: (() -> Void)?
    var onDoubleClick: (() -> Void)?
    var menuProvider: (() -> NSMenu?)?

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityRole(.button)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount >= 2 { onDoubleClick?() } else { onClick?() }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        onClick?() // seleciona o card sob o clique antes de abrir o menu
        return menuProvider?()
    }

    private func updateAccessibility() {
        guard let s = state else { return }
        let preview = s.item.previewText.map { String($0.prefix(120)) } ?? s.item.fileName ?? ""
        setAccessibilityLabel("\(CardFormat.kindLabel(s.item.kind)) de \(s.item.sourceName ?? "app desconhecido"). \(preview)")
        setAccessibilitySelected(s.selected)
    }

    // MARK: Desenho

    override func draw(_ dirtyRect: NSRect) {
        guard let s = state, let ctx = NSGraphicsContext.current else { return }
        let b = bounds.insetBy(dx: 1.5, dy: 1.5)
        let shape = NSBezierPath(roundedRect: b, xRadius: CardMetrics.radius, yRadius: CardMetrics.radius)

        ctx.saveGraphicsState()
        shape.addClip()
        NSColor.textBackgroundColor.setFill()
        b.fill()
        drawHeader(s, in: NSRect(x: b.minX, y: b.minY, width: b.width, height: CardMetrics.headerHeight))
        let body = NSRect(x: b.minX, y: b.minY + CardMetrics.headerHeight, width: b.width,
                          height: b.height - CardMetrics.headerHeight - CardMetrics.footerHeight)
        drawBody(s, in: body)
        drawFooter(s, in: NSRect(x: b.minX, y: b.maxY - CardMetrics.footerHeight, width: b.width, height: CardMetrics.footerHeight))
        ctx.restoreGraphicsState()

        // Contorno: seleção = anel de destaque grosso (não depende só de cor: também 3 pt vs 1 pt).
        if s.selected {
            NSColor.controlAccentColor.setStroke()
            let ring = NSBezierPath(roundedRect: b.insetBy(dx: 1.5, dy: 1.5), xRadius: CardMetrics.radius - 1, yRadius: CardMetrics.radius - 1)
            ring.lineWidth = 3
            ring.stroke()
        } else {
            NSColor.labelColor.withAlphaComponent(0.14).setStroke()
            let edge = NSBezierPath(roundedRect: b.insetBy(dx: 0.5, dy: 0.5), xRadius: CardMetrics.radius, yRadius: CardMetrics.radius)
            edge.lineWidth = 1
            edge.stroke()
        }
    }

    private func attrs(_ size: CGFloat, weight: NSFont.Weight = .regular, color: NSColor = .labelColor, mono: Bool = false,
                       align: NSTextAlignment = .left, lineBreak: NSLineBreakMode = .byTruncatingTail) -> [NSAttributedString.Key: Any] {
        let p = NSMutableParagraphStyle()
        p.alignment = align
        p.lineBreakMode = lineBreak
        let font = mono ? NSFont.monospacedSystemFont(ofSize: size, weight: weight) : NSFont.systemFont(ofSize: size, weight: weight)
        return [.font: font, .foregroundColor: color, .paragraphStyle: p]
    }

    private func drawText(_ text: String, in rect: NSRect, _ a: [NSAttributedString.Key: Any], multiline: Bool = false) {
        let str = NSAttributedString(string: text, attributes: a)
        var opts: NSString.DrawingOptions = [.usesLineFragmentOrigin]
        if multiline { opts.insert(.truncatesLastVisibleLine) }
        if multiline {
            str.draw(with: rect, options: opts, context: nil)
        } else {
            let h = str.size().height
            str.draw(with: NSRect(x: rect.minX, y: rect.minY + (rect.height - h) / 2, width: rect.width, height: h), options: opts, context: nil)
        }
    }

    private func drawHeader(_ s: State, in r: NSRect) {
        CardFormat.headerColor(for: s.item.sourceBundleID).setFill()
        r.fill()
        var x = r.minX + 10
        if let icon = AppIcons.icon(forBundleID: s.item.sourceBundleID) {
            icon.draw(in: NSRect(x: x, y: r.minY + 6, width: 18, height: 18), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            x += 24
        }
        let time = CardFormat.relative.localizedString(for: s.item.lastUsedAt, relativeTo: Date())
        let timeW: CGFloat = 62
        drawText(time, in: NSRect(x: r.maxX - timeW - 8, y: r.minY, width: timeW, height: r.height),
                 attrs(10, color: .white.withAlphaComponent(0.9), align: .right))
        let textW = r.maxX - timeW - 12 - x
        drawText(CardFormat.kindLabel(s.item.kind), in: NSRect(x: x, y: r.minY + 3, width: textW, height: 14), attrs(12, weight: .semibold, color: .white))
        drawText(s.item.sourceName ?? "App desconhecido", in: NSRect(x: x, y: r.minY + 16, width: textW, height: 12), attrs(10, color: .white.withAlphaComponent(0.88)))
    }

    private func drawBody(_ s: State, in r: NSRect) {
        switch CardStyle(s.item.kind) {
        case .text:
            let text = s.item.previewText ?? s.richText ?? ""
            let mono = TextHeuristics.looksLikeCode(text)
            let inner = r.insetBy(dx: 10, dy: 9)
            if text.isEmpty {
                drawText("(sem texto)", in: inner, attrs(12, color: .secondaryLabelColor), multiline: true)
            } else {
                drawText(String(text.prefix(700)), in: inner, attrs(mono ? 11 : 12, mono: mono, lineBreak: .byWordWrapping), multiline: true)
            }
        case .image:
            NSColor.labelColor.withAlphaComponent(0.06).setFill()
            r.fill()
            if let t = s.thumb { drawThumb(t, in: r, fill: true) } else if s.thumbLoaded { drawGeneric(s, in: r) }
        case .pdf, .document:
            NSColor.labelColor.withAlphaComponent(0.06).setFill()
            r.fill()
            if let t = s.thumb { drawThumb(t, in: r.insetBy(dx: 6, dy: 6), fill: false) } else if s.thumbLoaded { drawFileIcon(s, in: r) }
        case .link:
            let inner = r.insetBy(dx: 10, dy: 9)
            if let img = NSImage(systemSymbolName: "link", accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 22, weight: .regular)) {
                img.isTemplate = true
                tinted(img, color: .controlAccentColor).draw(in: NSRect(x: inner.minX, y: inner.minY, width: 24, height: 24), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            }
            drawText(s.item.previewText ?? "", in: NSRect(x: inner.minX, y: inner.minY + 32, width: inner.width, height: inner.height - 32),
                     attrs(12, color: .linkColor, lineBreak: .byCharWrapping), multiline: true)
        case .color:
            if let c = TextHeuristics.hexColor(s.item.previewText ?? "") {
                NSColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: c.a).setFill()
            } else {
                NSColor.labelColor.withAlphaComponent(0.06).setFill()
            }
            r.fill()
            let label = s.item.previewText ?? ""
            let w = min(r.width - 24, NSAttributedString(string: label, attributes: attrs(13, weight: .medium, mono: true)).size().width + 14)
            let chip = NSRect(x: r.midX - w / 2, y: r.midY - 11, width: w, height: 22)
            NSColor.windowBackgroundColor.withAlphaComponent(0.88).setFill()
            NSBezierPath(roundedRect: chip, xRadius: 6, yRadius: 6).fill()
            drawText(label, in: chip, attrs(13, weight: .medium, mono: true, align: .center))
        case .generic:
            drawGeneric(s, in: r)
        }
    }

    private func drawThumb(_ t: Thumbnail, in r: NSRect, fill: Bool) {
        let w = CGFloat(t.image.width), h = CGFloat(t.image.height)
        guard w > 0, h > 0 else { return }
        let scale = fill ? max(r.width / w, r.height / h) : min(r.width / w, r.height / h)
        let size = NSSize(width: w * scale, height: h * scale)
        let dest = NSRect(x: r.midX - size.width / 2, y: r.midY - size.height / 2, width: size.width, height: size.height)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: r).addClip()
        NSImage(cgImage: t.image, size: NSSize(width: w, height: h))
            .draw(in: dest, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
                  hints: [.interpolation: NSImageInterpolation.high])
        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawFileIcon(_ s: State, in r: NSRect) {
        AppIcons.icon(forFileType: s.item.fileUTI).draw(in: NSRect(x: r.midX - 28, y: r.minY + 30, width: 56, height: 56), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        if let name = s.item.fileName {
            drawText(name, in: NSRect(x: r.minX + 8, y: r.minY + 94, width: r.width - 16, height: 48), attrs(11, align: .center, lineBreak: .byCharWrapping), multiline: true)
        }
    }

    /// Fallback universal: ícone do app de origem + tipo + tamanho.
    private func drawGeneric(_ s: State, in r: NSRect) {
        var y = r.minY + 22
        if let icon = AppIcons.icon(forBundleID: s.item.sourceBundleID) {
            icon.draw(in: NSRect(x: r.midX - 24, y: y, width: 48, height: 48), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        } else if let sym = NSImage(systemSymbolName: "doc", accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 34, weight: .light)) {
            tinted(sym, color: .secondaryLabelColor).draw(in: NSRect(x: r.midX - 20, y: y, width: 40, height: 44), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        y += 58
        let name = s.item.fileName ?? s.item.primaryUTI ?? CardFormat.kindLabel(s.item.kind)
        drawText(name, in: NSRect(x: r.minX + 10, y: y, width: r.width - 20, height: 44), attrs(11, color: .secondaryLabelColor, align: .center, lineBreak: .byCharWrapping), multiline: true)
        y += 46
        drawText(CardFormat.bytes.string(fromByteCount: s.item.byteSize), in: NSRect(x: r.minX + 10, y: y, width: r.width - 20, height: 16), attrs(11, weight: .medium, align: .center))
        if s.item.isTruncated {
            drawText("parcial (acima do limite)", in: NSRect(x: r.minX + 10, y: y + 16, width: r.width - 20, height: 14), attrs(10, color: .systemOrange, align: .center))
        }
    }

    private func drawFooter(_ s: State, in r: NSRect) {
        NSColor.labelColor.withAlphaComponent(0.05).setFill()
        r.fill()
        drawText(metaText(s), in: NSRect(x: r.minX + 10, y: r.minY, width: r.width - (s.pinned ? 34 : 20), height: r.height),
                 attrs(10, color: .secondaryLabelColor))
        if s.pinned, let pin = NSImage(systemSymbolName: "pin.fill", accessibilityDescription: "Fixado")?.withSymbolConfiguration(.init(pointSize: 10, weight: .regular)) {
            tinted(pin, color: .controlAccentColor).draw(in: NSRect(x: r.maxX - 22, y: r.minY + 6, width: 12, height: 14), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
    }

    private func metaText(_ s: State) -> String {
        let item = s.item
        switch CardStyle(item.kind) {
        case .text:
            let n = (item.previewText ?? s.richText ?? "").count
            let more = item.byteSize > Int64(ClipBuilder.previewByteLimit) ? "+" : ""
            return n == 0 ? CardFormat.bytes.string(fromByteCount: item.byteSize) : "\(n)\(more) caracteres"
        case .image:
            if let p = s.thumb?.originalPixels { return "\(Int(p.width)) × \(Int(p.height)) · \(CardFormat.bytes.string(fromByteCount: item.byteSize))" }
            return item.fileName ?? CardFormat.bytes.string(fromByteCount: item.byteSize)
        case .pdf, .document, .generic: return item.fileName ?? CardFormat.bytes.string(fromByteCount: item.byteSize)
        case .link: return "Link"
        case .color: return "Cor"
        }
    }

    private func tinted(_ image: NSImage, color: NSColor) -> NSImage {
        let out = NSImage(size: image.size, flipped: false) { rect in
            image.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        return out
    }
}
