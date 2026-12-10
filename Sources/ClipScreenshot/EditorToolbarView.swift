import AppKit
import ClipCore

/// Botão de ícone (SF Symbol) com estado ligado/desligado e dica.
/// Botão que age já no primeiro clique, mesmo com a janela ainda não-chave.
final class FirstMouseButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class IconButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    var isOn = false { didSet { updateLook() } }
    init(symbol: String, label: String, target: AnyObject?, action: Selector) {
        super.init(frame: NSRect(x: 0, y: 0, width: 32, height: 30))
        image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        imagePosition = .imageOnly
        isBordered = false
        self.target = target
        self.action = action
        toolTip = label
        setAccessibilityLabel(label)
        wantsLayer = true
        layer?.cornerRadius = 7
        contentTintColor = .labelColor
        widthAnchor.constraint(equalToConstant: 32).isActive = true
        heightAnchor.constraint(equalToConstant: 30).isActive = true
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isEnabled: Bool { didSet { alphaValue = isEnabled ? 1 : 0.35 } }
    func updateLook() {
        layer?.backgroundColor = isOn ? NSColor.controlAccentColor.withAlphaComponent(0.9).cgColor : nil
        contentTintColor = isOn ? .white : .labelColor
        setAccessibilityValue(isOn ? "ativo" : "inativo")
    }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
}

/// Bolinha de cor da paleta.
final class SwatchButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    let color: RGBAColor?
    var isOn = false { didSet { needsDisplay = true } }
    init(color: RGBAColor?, label: String, target: AnyObject?, action: Selector) {
        self.color = color
        super.init(frame: NSRect(x: 0, y: 0, width: 22, height: 22))
        isBordered = false
        title = ""
        self.target = target
        self.action = action
        toolTip = label
        setAccessibilityLabel(label)
        widthAnchor.constraint(equalToConstant: 22).isActive = true
        heightAnchor.constraint(equalToConstant: 22).isActive = true
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 3, dy: 3)
        if let c = color {
            c.nsColor.setFill()
            NSBezierPath(ovalIn: r).fill()
            NSColor.separatorColor.setStroke()
            let p = NSBezierPath(ovalIn: r); p.lineWidth = 1; p.stroke()
        } else {
            // “outra cor”: roda de cores
            let colors: [NSColor] = [.systemRed, .systemOrange, .systemYellow, .systemGreen, .systemBlue, .systemPurple, .systemRed]
            NSGradient(colors: colors)?.draw(in: NSBezierPath(ovalIn: r), angle: 0)
        }
        if isOn {
            NSColor.controlAccentColor.setStroke()
            let p = NSBezierPath(ovalIn: bounds.insetBy(dx: 1, dy: 1)); p.lineWidth = 2; p.stroke()
        }
    }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
}

/// Barra de ferramentas do editor: ferramentas, desfazer/refazer, estilo (cor, espessura, fonte) e ações finais.
@MainActor
final class EditorToolbarView: NSVisualEffectView {
    private let session: EditorSession
    private let actions: EditorActions
    private var toolButtons: [(AnnotationKind?, IconButton)] = []
    private var swatches: [SwatchButton] = []
    private var customSwatch: SwatchButton!
    private let widthControl = NSSegmentedControl(labels: AnnotationStyle.widths.map { "\(Int($0))" }, trackingMode: .selectOne, target: nil, action: nil)
    private let fontPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private var undoButton: IconButton!, redoButton: IconButton!, deleteButton: IconButton!
    private var colorPanelOpen = false

    init(session: EditorSession, actions: EditorActions) {
        self.session = session
        self.actions = actions
        super.init(frame: .zero)
        material = .hudWindow
        blendingMode = .withinWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = 12
        layer?.borderWidth = 0.5
        layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor
        build()
        refresh()
    }
    required init?(coder: NSCoder) { fatalError() }

    // Cliques em espaços vazios da barra não podem “vazar” para o editor (começariam outra seleção).
    override func mouseDown(with event: NSEvent) {}
    override func mouseDragged(with event: NSEvent) {}
    override var mouseDownCanMoveWindow: Bool { false }

    private static let toolSymbols: [(AnnotationKind?, String)] = [
        (nil, "cursorarrow"), (.arrow, "arrow.up.right"), (.line, "line.diagonal"), (.rectangle, "rectangle"), (.ellipse, "circle"),
        (.highlight, "highlighter"), (.blur, "drop.halffull"), (.pixelate, "square.grid.3x3.fill"), (.text, "textformat"), (.step, "1.circle.fill"),
    ]

    private func build() {
        var tools: [NSView] = []
        for (kind, symbol) in Self.toolSymbols {
            let b = IconButton(symbol: symbol, label: kind?.title ?? "Selecionar e mover", target: self, action: #selector(toolTapped(_:)))
            b.tag = toolButtons.count
            toolButtons.append((kind, b))
            tools.append(b)
        }
        undoButton = IconButton(symbol: "arrow.uturn.backward", label: "Desfazer (⌘Z)", target: self, action: #selector(undo))
        redoButton = IconButton(symbol: "arrow.uturn.forward", label: "Refazer (⇧⌘Z)", target: self, action: #selector(redo))
        deleteButton = IconButton(symbol: "trash", label: "Apagar anotação (⌫)", target: self, action: #selector(deleteItem))
        let cancel = IconButton(symbol: "xmark", label: "Cancelar (Esc)", target: self, action: #selector(cancelTapped))
        let save = IconButton(symbol: "square.and.arrow.down", label: "Salvar na pasta padrão (⌘S)", target: self, action: #selector(saveTapped))
        let saveAs = IconButton(symbol: "folder", label: "Salvar como… (⇧⌘S)", target: self, action: #selector(saveAsTapped))
        let copy = FirstMouseButton(title: "Copiar", target: self, action: #selector(copyTapped))
        copy.bezelStyle = .rounded
        copy.bezelColor = .controlAccentColor
        copy.toolTip = "Copiar para a área de transferência e o histórico (Enter)"
        copy.setAccessibilityLabel("Copiar (Enter)")

        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let row1 = NSStackView(views: tools + [divider(), undoButton, redoButton, deleteButton, spacer, cancel, save, saveAs, copy])
        row1.spacing = 3

        for c in RGBAColor.palette {
            let s = SwatchButton(color: c, label: "Cor \(c.hex)", target: self, action: #selector(swatchTapped(_:)))
            swatches.append(s)
        }
        customSwatch = SwatchButton(color: nil, label: "Outra cor…", target: self, action: #selector(customColor))
        widthControl.target = self
        widthControl.action = #selector(widthChanged)
        widthControl.segmentStyle = .rounded
        widthControl.toolTip = "Espessura (px)"
        widthControl.setAccessibilityLabel("Espessura do traço")
        fontPopup.addItems(withTitles: AnnotationStyle.fontSizes.map { "Fonte \(Int($0))" })
        fontPopup.target = self
        fontPopup.action = #selector(fontChanged)
        fontPopup.setAccessibilityLabel("Tamanho da fonte")
        let hint = NSTextField(labelWithString: "Esp.")
        hint.font = .systemFont(ofSize: 11); hint.textColor = .secondaryLabelColor
        let row2 = NSStackView(views: swatches + [customSwatch, divider(), hint, widthControl, fontPopup])
        row2.spacing = 4
        row2.setCustomSpacing(10, after: customSwatch)

        let stack = NSStackView(views: [row1, row2])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 8, left: 10, bottom: 8, right: 10)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor), stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor), stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            row1.trailingAnchor.constraint(equalTo: stack.trailingAnchor, constant: -10),
        ])
    }

    private func divider() -> NSView {
        let v = NSView()
        v.wantsLayer = true
        v.layer?.backgroundColor = NSColor.separatorColor.cgColor
        v.translatesAutoresizingMaskIntoConstraints = false
        v.widthAnchor.constraint(equalToConstant: 1).isActive = true
        v.heightAnchor.constraint(equalToConstant: 20).isActive = true
        return v
    }

    var preferredSize: NSSize {
        layoutSubtreeIfNeeded()
        let s = subviews.first?.fittingSize ?? NSSize(width: 640, height: 90)
        return NSSize(width: max(s.width, 660), height: s.height)
    }

    /// Sincroniza os controles com a sessão.
    func refresh() {
        for (kind, b) in toolButtons { b.isOn = kind == session.tool }
        let sel = session.selectedItem
        undoButton.isEnabled = session.canUndo
        redoButton.isEnabled = session.canRedo
        deleteButton.isEnabled = sel != nil
        let st = sel?.style ?? session.style
        for s in swatches { s.isOn = s.color.map { $0.hex == st.color.hex } ?? false }
        customSwatch.isOn = !swatches.contains { $0.isOn }
        widthControl.selectedSegment = AnnotationStyle.widths.firstIndex(of: st.lineWidth) ?? -1
        if let i = AnnotationStyle.fontSizes.firstIndex(of: st.fontSize) { fontPopup.selectItem(at: i) } else { fontPopup.selectItem(at: -1); fontPopup.title = "Fonte \(Int(st.fontSize))" }
    }

    // MARK: Ações

    @objc private func toolTapped(_ b: IconButton) { session.tool = toolButtons[b.tag].0 }
    @objc private func undo() { session.undo() }
    @objc private func redo() { session.redo() }
    @objc private func deleteItem() { session.deleteSelected() }
    @objc private func cancelTapped() { actions.cancel() }
    @objc private func saveTapped() { actions.save() }
    @objc private func saveAsTapped() { actions.saveAs() }
    @objc private func copyTapped() { actions.copy() }
    @objc private func swatchTapped(_ s: SwatchButton) { if let c = s.color { session.setColor(c) } }
    @objc private func widthChanged() {
        let i = widthControl.selectedSegment
        if i >= 0 { session.setLineWidth(AnnotationStyle.widths[i]) }
    }
    @objc private func fontChanged() {
        let i = fontPopup.indexOfSelectedItem
        if i >= 0 { session.setFontSize(AnnotationStyle.fontSizes[i]) }
    }

    /// Seletor de cor do sistema (NSColorPanel), acima do overlay.
    @objc func customColor() {
        let p = NSColorPanel.shared
        p.showsAlpha = false
        p.color = (session.selectedItem?.style.color ?? session.style.color).nsColor
        p.setTarget(self)
        p.setAction(#selector(panelChanged(_:)))
        p.isContinuous = true
        p.level = NSWindow.Level(rawValue: (window?.level.rawValue ?? 0) + 1)
        colorPanelOpen = true
        p.orderFront(nil)
    }

    @objc private func panelChanged(_ p: NSColorPanel) { session.setColor(RGBAColor(p.color)) }

    /// Solta o painel de cores (ao fechar o editor).
    func teardown() {
        guard colorPanelOpen else { return }
        let p = NSColorPanel.shared
        p.setTarget(nil)
        p.setAction(nil)
        p.orderOut(nil)
        colorPanelOpen = false
    }
}
