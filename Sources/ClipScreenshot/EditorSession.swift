import AppKit
import ClipCore

/// Estado de uma sessão de edição (overlay de captura ou janela de edição): imagem-base, seleção, anotações,
/// ferramenta e estilo. Vive só enquanto o editor está aberto.
@MainActor
public final class EditorSession {
    public let base: CGImage
    public private(set) var doc = AnnotationDocument()
    /// `nil` = modo seleção (mover/redimensionar o que já existe).
    public var tool: AnnotationKind? { didSet { if tool != nil { selectedID = nil }; changed() } }
    public private(set) var style: AnnotationStyle
    public var selectedID: UUID?
    /// Região recortada, em pixels da imagem. `nil` = ainda não selecionada.
    public var selection: CGRect?
    /// No editor de janela a região é a imagem inteira e não pode ser mexida.
    public let selectionLocked: Bool
    public var onChange: (() -> Void)?
    private let styleStore: AnnotationStyleStore

    public init(base: CGImage, selectionLocked: Bool, styleStore: AnnotationStyleStore = AnnotationStyleStore()) {
        self.base = base
        self.selectionLocked = selectionLocked
        self.styleStore = styleStore
        style = styleStore.load()
        if selectionLocked { selection = CGRect(x: 0, y: 0, width: base.width, height: base.height) }
    }

    public var imageBounds: CGRect { CGRect(x: 0, y: 0, width: base.width, height: base.height) }
    public var items: [AnnotationItem] { doc.items }
    public var selectedItem: AnnotationItem? { selectedID.flatMap { doc.item(id: $0) } }
    public var canUndo: Bool { doc.canUndo }
    public var canRedo: Bool { doc.canRedo }

    func changed() { onChange?() }

    // MARK: Edição do documento

    func beginGesture() { doc.checkpoint() }
    func endGesture() { doc.discardCheckpointIfUnchanged(); changed() }
    func liveReplace(_ i: AnnotationItem) { doc.replaceLive(i); changed() }
    func liveAppend(_ i: AnnotationItem) { doc.appendLive(i); changed() }
    func liveRemove(_ id: UUID) { doc.removeLive(id: id); changed() }
    func add(_ i: AnnotationItem) { doc.add(i); selectedID = i.id; changed() }
    func update(_ i: AnnotationItem) { doc.update(i); changed() }
    var nextStepNumber: Int { doc.nextStepNumber }
    func hitTest(_ p: CGPoint, tolerance: CGFloat) -> UUID? { doc.hitTest(p, tolerance: tolerance) }

    public func undo() { doc.undo(); if let s = selectedID, doc.item(id: s) == nil { selectedID = nil }; changed() }
    public func redo() { doc.redo(); changed() }
    public func deleteSelected() {
        guard let id = selectedID else { return }
        doc.delete(id: id); selectedID = nil; changed()
    }

    /// Sempre refaz a medida do texto/passo quando a fonte muda.
    func remeasured(_ item: AnnotationItem) -> AnnotationItem {
        var c = item
        switch item.kind {
        case .text:
            let z = AnnotationRenderer.textSize(item.text, fontSize: item.style.fontSize)
            c.end = CGPoint(x: item.start.x + z.width, y: item.start.y + z.height)
        case .step:
            let d = AnnotationItem.stepDiameter(for: item.style.fontSize)
            c.end = CGPoint(x: item.start.x + d, y: item.start.y + d)
        default: break
        }
        return c
    }

    // MARK: Estilo (cor/espessura/fonte): vale para as próximas anotações e para a selecionada; é lembrado

    public func setColor(_ c: RGBAColor) { applyStyle { $0.color = c } }
    public func setLineWidth(_ w: CGFloat) { applyStyle { $0.lineWidth = w } }
    public func setFontSize(_ f: CGFloat) { applyStyle { $0.fontSize = f } }

    private func applyStyle(_ edit: (inout AnnotationStyle) -> Void) {
        edit(&style)
        styleStore.save(style)
        if var it = selectedItem {
            it.style = style
            doc.update(remeasured(it))
        }
        changed()
    }

    // MARK: Exportação

    /// Região selecionada com as anotações já desenhadas (resolução original).
    public func renderSelection() -> CGImage? {
        AnnotationRenderer.render(base: base, crop: selection ?? imageBounds, items: doc.items)
    }
}

/// Ações finais do editor; quem abre o editor decide o que cada uma faz.
public struct EditorActions {
    public var copy: @MainActor () -> Void
    public var save: @MainActor () -> Void
    public var saveAs: @MainActor () -> Void
    public var cancel: @MainActor () -> Void
    public init(copy: @escaping @MainActor () -> Void, save: @escaping @MainActor () -> Void,
                saveAs: @escaping @MainActor () -> Void, cancel: @escaping @MainActor () -> Void) {
        self.copy = copy; self.save = save; self.saveAs = saveAs; self.cancel = cancel
    }
}
