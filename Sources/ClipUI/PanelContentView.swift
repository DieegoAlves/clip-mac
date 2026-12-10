import AppKit
import ClipCore

@MainActor
protocol PanelContentDelegate: AnyObject {
    func panelPaste(_ item: ClipItem, mode: PasteMode)
    func panelNewPinboard(for item: ClipItem?)
    func panelDeletePinboard(_ board: Pinboard)
    func panelItemActions(for item: ClipItem) -> [PanelItemAction]
}

/// Ação extra no menu de contexto do card (ex.: OCR e anotação das capturas), fornecida por quem monta o app.
public struct PanelItemAction {
    public let title: String
    public let run: @MainActor () -> Void
    public init(title: String, run: @escaping @MainActor () -> Void) { self.title = title; self.run = run }
}

@MainActor
final class ItemActionBox: NSObject {
    let run: @MainActor () -> Void
    init(_ run: @escaping @MainActor () -> Void) { self.run = run }
}

/// Item reciclado do NSCollectionView: um `CardView` + a tarefa de carregar o thumbnail (cancelada ao sair
/// da janela visível / ser reaproveitado → "só os visíveis têm bitmap").
@MainActor
final class CardCollectionItem: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("CardCollectionItem")
    private var loadTask: Task<Void, Never>?
    private(set) var itemID: UUID?
    var card: CardView { view as! CardView }

    override func loadView() { view = CardView(frame: NSRect(x: 0, y: 0, width: CardMetrics.width, height: CardMetrics.height)) }

    override func prepareForReuse() {
        super.prepareForReuse()
        loadTask?.cancel()
        loadTask = nil
        itemID = nil
        card.state = nil
        card.onClick = nil
        card.onDoubleClick = nil
        card.menuProvider = nil
    }

    func configure(item: ClipItem, selected: Bool, pinned: Bool, loader: ThumbnailLoader) {
        itemID = item.id
        var st = CardView.State(item: item, selected: selected, pinned: pinned)
        let style = CardStyle(item.kind)
        if style == .text, item.previewText == nil, item.kind == .richText {
            st.richText = RichTextPreview.text(for: item, loader: loader)
        }
        if style == .image || style == .pdf || style == .document {
            if let cached = loader.cachedThumbnail(for: item) {
                st.thumb = cached
                st.thumbLoaded = true
            } else {
                loadTask?.cancel()
                loadTask = Task { [weak self] in
                    let t = await loader.thumbnail(for: item)
                    guard !Task.isCancelled, let self, self.itemID == item.id, var cur = self.card.state else { return }
                    cur.thumb = t
                    cur.thumbLoaded = true
                    self.card.state = cur
                }
            }
        }
        card.state = st
    }

    func setSelected(_ selected: Bool, pinned: Bool) {
        guard var st = card.state else { return }
        if st.selected != selected || st.pinned != pinned {
            st.selected = selected
            st.pinned = pinned
            card.state = st
        }
    }
}

/// Conteúdo do painel: barra superior (busca, chips de pinboard, dicas) + carrossel horizontal de cards
/// (NSCollectionView virtualizado). Criado a cada abertura e destruído ao fechar.
@MainActor
final class PanelContentView: NSVisualEffectView, NSCollectionViewDataSource, NSCollectionViewDelegateFlowLayout, NSSearchFieldDelegate {
    static let topBarHeight: CGFloat = 52
    static let panelHeight: CGFloat = 300

    let model: PanelModel
    let loader: ThumbnailLoader
    weak var delegate: PanelContentDelegate?

    let searchField = NSSearchField()
    private let chipsScroll = NSScrollView()
    private let chipsStack = NSStackView()
    private let hintLabel = NSTextField(labelWithString: "↩ colar   ⇧↩ texto puro   ⌫ excluir   ⌘Z desfazer   ⎋ fechar")
    private let emptyLabel = NSTextField(wrappingLabelWithString: "")
    private let scrollView = NSScrollView()
    private let collectionView = NSCollectionView()

    init(model: PanelModel, loader: ThumbnailLoader) {
        self.model = model
        self.loader = loader
        super.init(frame: NSRect(x: 0, y: 0, width: 800, height: Self.panelHeight))
        material = .hudWindow
        blendingMode = .behindWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = 14
        layer?.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner] // topo arredondado (y cresce p/ cima)
        layer?.masksToBounds = true
        build()
        model.onChange = { [weak self] change in self?.modelChanged(change) }
        rebuildChips()
        collectionView.reloadData()
        updateEmptyState()
    }

    required init?(coder: NSCoder) { fatalError() }

    isolated deinit { model.onChange = nil }

    // MARK: Montagem

    private func build() {
        searchField.placeholderString = "Buscar no histórico (⌘F)"
        searchField.delegate = self
        searchField.sendsSearchStringImmediately = true
        searchField.setAccessibilityLabel("Buscar no histórico")
        addSubview(searchField)

        chipsStack.orientation = .horizontal
        chipsStack.spacing = 6
        chipsStack.alignment = .centerY
        chipsScroll.documentView = chipsStack
        chipsScroll.drawsBackground = false
        chipsScroll.hasHorizontalScroller = false
        chipsScroll.hasVerticalScroller = false
        addSubview(chipsScroll)

        hintLabel.font = .systemFont(ofSize: 11)
        hintLabel.textColor = .secondaryLabelColor
        hintLabel.alignment = .right
        hintLabel.lineBreakMode = .byTruncatingHead
        addSubview(hintLabel)

        let layout = NSCollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.itemSize = NSSize(width: CardMetrics.width, height: CardMetrics.height)
        layout.minimumInteritemSpacing = 12
        layout.minimumLineSpacing = 12
        layout.sectionInset = NSEdgeInsets(top: 0, left: 16, bottom: 0, right: 16)
        collectionView.collectionViewLayout = layout
        collectionView.register(CardCollectionItem.self, forItemWithIdentifier: CardCollectionItem.identifier)
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.isSelectable = false // seleção é do modelo (anel desenhado no card)
        collectionView.backgroundColors = [.clear]
        scrollView.documentView = collectionView
        scrollView.drawsBackground = false
        scrollView.hasHorizontalScroller = true
        scrollView.hasVerticalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.horizontalScrollElasticity = .allowed
        addSubview(scrollView)

        emptyLabel.alignment = .center
        emptyLabel.font = .systemFont(ofSize: 14)
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.isHidden = true
        addSubview(emptyLabel)
    }

    override func layout() {
        super.layout()
        let w = bounds.width, h = bounds.height
        let barY = h - Self.topBarHeight
        searchField.frame = NSRect(x: 16, y: barY + 12, width: 300, height: 28)
        let hintW: CGFloat = 400
        hintLabel.frame = NSRect(x: w - hintW - 16, y: barY + 16, width: hintW, height: 20)
        let chipsX: CGFloat = 330
        chipsScroll.frame = NSRect(x: chipsX, y: barY + 12, width: max(0, w - chipsX - hintW - 24), height: 28)
        chipsStack.frame.size = chipsStack.fittingSize
        scrollView.frame = NSRect(x: 0, y: 10, width: w, height: CardMetrics.height + 14)
        emptyLabel.frame = NSRect(x: 40, y: 10 + (CardMetrics.height - 40) / 2, width: w - 80, height: 40)
    }

    // MARK: Chips de pinboard

    private func rebuildChips() {
        chipsStack.arrangedSubviews.forEach { chipsStack.removeArrangedSubview($0); $0.removeFromSuperview() }
        func chip(_ title: String, active: Bool, id: UUID?) -> NSButton {
            let b = NSButton(title: title, target: self, action: #selector(chipClicked(_:)))
            b.bezelStyle = .recessed
            b.setButtonType(.pushOnPushOff)
            b.showsBorderOnlyWhileMouseInside = false
            b.state = active ? .on : .off
            b.identifier = NSUserInterfaceItemIdentifier(id?.uuidString ?? "all")
            b.setAccessibilityLabel(id == nil ? "Mostrar todos os itens" : "Pinboard \(title)")
            return b
        }
        chipsStack.addArrangedSubview(chip("Todos", active: model.activePinboard == nil, id: nil))
        for board in model.pinboards {
            let b = chip(board.name, active: model.activePinboard == board.id, id: board.id)
            let menu = NSMenu()
            let del = NSMenuItem(title: "Apagar pinboard “\(board.name)”…", action: #selector(deleteBoardClicked(_:)), keyEquivalent: "")
            del.target = self
            del.representedObject = board.id
            menu.addItem(del)
            b.menu = menu
            chipsStack.addArrangedSubview(b)
        }
        let add = NSButton(title: "＋", target: self, action: #selector(addBoardClicked))
        add.bezelStyle = .recessed
        add.setAccessibilityLabel("Novo pinboard")
        chipsStack.addArrangedSubview(add)
        chipsStack.frame.size = chipsStack.fittingSize
    }

    @objc private func chipClicked(_ sender: NSButton) {
        let id = sender.identifier?.rawValue
        model.activePinboard = (id == "all" || id == nil) ? nil : UUID(uuidString: id!)
        rebuildChips()
    }

    @objc private func addBoardClicked() { delegate?.panelNewPinboard(for: nil) }

    @objc private func deleteBoardClicked(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID, let board = model.pinboards.first(where: { $0.id == id }) else { return }
        delegate?.panelDeletePinboard(board)
    }

    // MARK: Modelo → view

    private func modelChanged(_ change: PanelModel.Change) {
        switch change {
        case .items:
            collectionView.reloadData()
            scrollToSelection()
            updateEmptyState()
        case .selection:
            refreshVisibleCards()
            scrollToSelection()
        case .aux:
            rebuildChips()
            refreshVisibleCards()
        }
    }

    private func refreshVisibleCards() {
        for case let cell as CardCollectionItem in collectionView.visibleItems() {
            guard let id = cell.itemID else { continue }
            cell.setSelected(id == model.selectedItem?.id, pinned: model.pinnedIDs.contains(id))
        }
    }

    private func scrollToSelection() {
        guard model.items.indices.contains(model.selectedIndex) else { return }
        let path = IndexPath(item: model.selectedIndex, section: 0)
        // Sem animação: com Reduce Motion ativo é o comportamento exigido; sem ele, rolagem instantânea
        // também mantém o carrossel responsivo ao segurar ←/→.
        collectionView.scrollToItems(at: [path], scrollPosition: .nearestHorizontalEdge)
    }

    private func updateEmptyState() {
        let q = model.query.trimmingCharacters(in: .whitespaces)
        if let err = model.errorMessage {
            emptyLabel.stringValue = "Não foi possível ler o histórico.\n\(err)"
        } else if !model.items.isEmpty {
            emptyLabel.stringValue = ""
        } else if !q.isEmpty {
            emptyLabel.stringValue = "Nenhum resultado para “\(q)”."
        } else if model.activePinboard != nil {
            emptyLabel.stringValue = "Nenhum item fixado aqui.\nClique com o botão direito num card → Fixar em…"
        } else {
            emptyLabel.stringValue = "Nada copiado ainda.\nCopie algo com ⌘C e ele aparece aqui."
        }
        emptyLabel.isHidden = !model.items.isEmpty
    }

    // MARK: Data source

    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int { model.items.count }

    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        let cell = collectionView.makeItem(withIdentifier: CardCollectionItem.identifier, for: indexPath) as! CardCollectionItem
        let idx = indexPath.item
        guard model.items.indices.contains(idx) else { return cell }
        let item = model.items[idx]
        cell.configure(item: item, selected: idx == model.selectedIndex, pinned: model.pinnedIDs.contains(item.id), loader: loader)
        cell.card.onClick = { [weak self] in self?.model.select(id: item.id) }
        cell.card.onDoubleClick = { [weak self] in self?.delegate?.panelPaste(item, mode: .original) }
        cell.card.menuProvider = { [weak self] in self?.contextMenu(for: item) }
        model.loadMoreIfNeeded(currentIndex: idx)
        return cell
    }

    // MARK: Menu de contexto

    private func contextMenu(for item: ClipItem) -> NSMenu {
        let menu = NSMenu()
        func add(_ title: String, _ sel: Selector, object: Any? = nil, to m: NSMenu) {
            let mi = NSMenuItem(title: title, action: sel, keyEquivalent: "")
            mi.target = self
            mi.representedObject = object
            m.addItem(mi)
        }
        add("Colar", #selector(menuPaste(_:)), object: item.id, to: menu)
        add("Colar como texto puro", #selector(menuPastePlain(_:)), object: item.id, to: menu)
        menu.addItem(.separator())
        let member = model.pinboardIDs(of: item)
        let pinMenu = NSMenu()
        for b in model.pinboards where !member.contains(b.id) { add(b.name, #selector(menuPin(_:)), object: [item.id, b.id], to: pinMenu) }
        if pinMenu.items.isEmpty == false { pinMenu.addItem(.separator()) }
        add("Novo pinboard…", #selector(menuNewBoard(_:)), object: item.id, to: pinMenu)
        let pinItem = NSMenuItem(title: "Fixar em", action: nil, keyEquivalent: "")
        pinItem.submenu = pinMenu
        menu.addItem(pinItem)
        if !member.isEmpty {
            let unpinMenu = NSMenu()
            for b in model.pinboards where member.contains(b.id) { add(b.name, #selector(menuUnpin(_:)), object: [item.id, b.id], to: unpinMenu) }
            let unpinItem = NSMenuItem(title: "Desafixar de", action: nil, keyEquivalent: "")
            unpinItem.submenu = unpinMenu
            menu.addItem(unpinItem)
        }
        let extra = delegate?.panelItemActions(for: item) ?? []
        if !extra.isEmpty {
            menu.addItem(.separator())
            for a in extra { add(a.title, #selector(menuExtra(_:)), object: ItemActionBox(a.run), to: menu) }
        }
        menu.addItem(.separator())
        add("Excluir", #selector(menuDelete(_:)), object: item.id, to: menu)
        return menu
    }

    private func item(_ any: Any?) -> ClipItem? {
        guard let id = any as? UUID else { return nil }
        return model.items.first { $0.id == id }
    }
    private func pair(_ any: Any?) -> (ClipItem, Pinboard)? {
        guard let ids = any as? [UUID], ids.count == 2, let it = model.items.first(where: { $0.id == ids[0] }),
              let b = model.pinboards.first(where: { $0.id == ids[1] }) else { return nil }
        return (it, b)
    }
    @objc private func menuPaste(_ s: NSMenuItem) { if let it = item(s.representedObject) { delegate?.panelPaste(it, mode: .original) } }
    @objc private func menuPastePlain(_ s: NSMenuItem) { if let it = item(s.representedObject) { delegate?.panelPaste(it, mode: .plainText) } }
    @objc private func menuExtra(_ s: NSMenuItem) { (s.representedObject as? ItemActionBox)?.run() }
    @objc private func menuPin(_ s: NSMenuItem) { if let (it, b) = pair(s.representedObject) { model.pin(it, to: b) } }
    @objc private func menuUnpin(_ s: NSMenuItem) { if let (it, b) = pair(s.representedObject) { model.unpin(it, from: b) } }
    @objc private func menuNewBoard(_ s: NSMenuItem) { delegate?.panelNewPinboard(for: item(s.representedObject)) }
    @objc private func menuDelete(_ s: NSMenuItem) {
        if let it = item(s.representedObject) { model.select(id: it.id); model.deleteSelected() }
    }

    // MARK: Busca

    func controlTextDidChange(_ obj: Notification) {
        model.query = searchField.stringValue
        updateEmptyState()
    }

    var searchHasMarkedText: Bool { (searchField.currentEditor() as? NSTextView)?.hasMarkedText() ?? false }
    var searchIsEmpty: Bool { searchField.stringValue.isEmpty }

    func focusSearch(selectAll: Bool = false) {
        window?.makeFirstResponder(searchField)
        if selectAll { searchField.selectText(nil) }
    }
}
