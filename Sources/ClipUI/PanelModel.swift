import Foundation
import ClipCore
import ClipStorage

/// Estado do painel (busca, filtro de pinboard, seleção, paginação, exclusão com desfazer).
/// Vive só enquanto o painel está aberto: `release()` solta tudo ao fechar (plano 3.14.2).
@MainActor
public final class PanelModel {
    nonisolated public static let pageSize = 40
    static let undoLimit = 30

    public private(set) var items: [ClipItem] = [] { didSet { onChange?(.items) } }
    public private(set) var pinboards: [Pinboard] = [] { didSet { onChange?(.aux) } }
    public private(set) var pinnedIDs: Set<UUID> = [] { didSet { onChange?(.aux) } }
    public private(set) var hasMore = false
    public private(set) var selectedIndex = 0 { didSet { if oldValue != selectedIndex { onChange?(.selection) } } }
    public private(set) var undoDepth = 0
    public private(set) var errorMessage: String?

    public enum Change { case items, selection, aux }
    /// A view (AppKit) se inscreve aqui; só existe com o painel aberto.
    public var onChange: ((Change) -> Void)?

    public var query: String = "" {
        didSet { if query != oldValue { selectedIndex = 0; scheduleReload(debounce: 0.035) } }
    }
    public var activePinboard: UUID? {
        didSet { if activePinboard != oldValue { selectedIndex = 0; onChange?(.aux); scheduleReload(debounce: 0) } }
    }

    private let repository: ClipRepository
    private var generation = 0
    private var reloadTask: Task<Void, Never>?
    private var loadingMore = false
    private var undoStack: [UUID] = []

    public init(repository: ClipRepository) { self.repository = repository }

    public var selectedItem: ClipItem? { items.indices.contains(selectedIndex) ? items[selectedIndex] : nil }
    public var canUndo: Bool { !undoStack.isEmpty }
    public var isFiltering: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty || activePinboard != nil }

    // MARK: - Ciclo de vida

    /// Abre: zera filtros e carrega a 1ª página SINCRONAMENTE (um SELECT paginado ≈ ms) para o primeiro
    /// frame já ter cards. Thumbnails chegam depois, assíncronos.
    public func open() {
        generation += 1
        reloadTask?.cancel()
        suppressObservers {
            query = ""
            activePinboard = nil
        }
        selectedIndex = 0
        refreshAux()
        apply(fetch(limit: Self.pageSize, offset: 0), replacing: true)
    }

    /// Solta o conteúdo (hosting view é destruída em seguida): nenhuma lista fica retida com o painel fechado.
    public func release() {
        generation += 1
        reloadTask?.cancel()
        reloadTask = nil
        suppressObservers {
            query = ""
            activePinboard = nil
        }
        items = []
        pinboards = []
        pinnedIDs = []
        hasMore = false
        selectedIndex = 0
        errorMessage = nil
    }

    private var observersSuppressed = false
    private func suppressObservers(_ body: () -> Void) {
        observersSuppressed = true
        defer { observersSuppressed = false }
        body()
    }

    // MARK: - Consulta

    private struct Page: Sendable {
        var items: [ClipItem]
        var hasMore: Bool
        var error: String?
    }

    nonisolated private static func fetch(_ repo: ClipRepository, query: String, pinboard: UUID?, limit: Int, offset: Int) -> Page {
        do {
            let rows = try repo.list(query: query, pinboard: pinboard, limit: limit + 1, offset: offset)
            return Page(items: Array(rows.prefix(limit)), hasMore: rows.count > limit, error: nil)
        } catch {
            return Page(items: [], hasMore: false, error: "\(error)")
        }
    }

    private func fetch(limit: Int, offset: Int) -> Page {
        Self.fetch(repository, query: query, pinboard: activePinboard, limit: limit, offset: offset)
    }

    private func apply(_ page: Page, replacing: Bool, keeping id: UUID? = nil) {
        errorMessage = page.error
        if replacing {
            items = page.items
        } else {
            let known = Set(items.map(\.id))
            items += page.items.filter { !known.contains($0.id) }
        }
        hasMore = page.hasMore
        if let id, let idx = items.firstIndex(where: { $0.id == id }) { selectedIndex = idx }
        selectedIndex = items.isEmpty ? 0 : min(selectedIndex, items.count - 1)
    }

    private func scheduleReload(debounce: TimeInterval) {
        guard !observersSuppressed else { return }
        generation += 1
        let gen = generation
        reloadTask?.cancel()
        let (q, board, repo) = (query, activePinboard, repository)
        reloadTask = Task { [weak self] in
            if debounce > 0 { try? await Task.sleep(nanoseconds: UInt64(debounce * 1_000_000_000)) }
            if Task.isCancelled { return }
            let page = await Task.detached(priority: .userInitiated) {
                Self.fetch(repo, query: q, pinboard: board, limit: Self.pageSize, offset: 0)
            }.value
            guard let self, !Task.isCancelled, gen == self.generation else { return }
            self.apply(page, replacing: true)
        }
    }

    /// Para testes e para o ⌘Z: espera a consulta em curso terminar.
    public func settle() async { await reloadTask?.value }

    /// Próxima página (chamado quando um card perto do fim aparece).
    public func loadMoreIfNeeded(currentIndex: Int) {
        guard hasMore, !loadingMore, currentIndex >= items.count - 8 else { return }
        loadingMore = true
        let gen = generation
        let (q, board, repo, offset) = (query, activePinboard, repository, items.count)
        Task { [weak self] in
            let page = await Task.detached(priority: .userInitiated) {
                Self.fetch(repo, query: q, pinboard: board, limit: Self.pageSize, offset: offset)
            }.value
            guard let self else { return }
            self.loadingMore = false
            guard gen == self.generation else { return }
            self.apply(page, replacing: false)
        }
    }

    // MARK: - Seleção

    public func moveSelection(by delta: Int) {
        guard !items.isEmpty else { return }
        selectedIndex = max(0, min(items.count - 1, selectedIndex + delta))
        loadMoreIfNeeded(currentIndex: selectedIndex)
    }

    public func select(id: UUID) {
        if let idx = items.firstIndex(where: { $0.id == id }) { selectedIndex = idx }
    }

    // MARK: - Exclusão com desfazer

    @discardableResult
    public func deleteSelected() -> Bool {
        guard let item = selectedItem else { return false }
        do { try repository.softDelete(id: item.id) } catch { errorMessage = "\(error)"; return false }
        items.remove(at: selectedIndex)
        selectedIndex = items.isEmpty ? 0 : min(selectedIndex, items.count - 1)
        undoStack.append(item.id)
        if undoStack.count > Self.undoLimit {
            // Janela de desfazer esgotada para o mais antigo: apaga de vez (blobs inclusive).
            try? repository.purge(id: undoStack.removeFirst())
        }
        undoDepth = undoStack.count
        refreshAux()
        return true
    }

    @discardableResult
    public func undoDelete() -> Bool {
        guard let id = undoStack.popLast() else { return false }
        undoDepth = undoStack.count
        do { try repository.restore(id: id) } catch { errorMessage = "\(error)"; return false }
        refreshAux()
        apply(fetch(limit: max(Self.pageSize, items.count + 1), offset: 0), replacing: true, keeping: id)
        return true
    }

    // MARK: - Pinboards

    public func refreshAux() {
        pinboards = (try? repository.pinboards()) ?? []
        pinnedIDs = (try? repository.pinnedItemIDs()) ?? []
    }

    public func pinboardIDs(of item: ClipItem) -> Set<UUID> { (try? repository.pinboardIDs(of: item.id)) ?? [] }

    public func pin(_ item: ClipItem, to board: Pinboard) {
        try? repository.pin(item: item.id, to: board.id)
        refreshAux()
    }

    public func unpin(_ item: ClipItem, from board: Pinboard) {
        try? repository.unpin(item: item.id, from: board.id)
        refreshAux()
        if activePinboard == board.id { scheduleReload(debounce: 0) }
    }

    @discardableResult
    public func createPinboard(named name: String) -> Pinboard? {
        let board = try? repository.createPinboard(name: name)
        refreshAux()
        return board
    }

    public func deletePinboard(_ board: Pinboard) {
        try? repository.deletePinboard(id: board.id)
        refreshAux()
        if activePinboard == board.id { activePinboard = nil }
    }

    /// ⌘→ / ⌘←: percorre "Todos" + pinboards.
    public func cyclePinboard(by delta: Int) {
        let ids: [UUID?] = [nil] + pinboards.map { Optional($0.id) }
        let cur = ids.firstIndex(where: { $0 == activePinboard }) ?? 0
        activePinboard = ids[(cur + delta + ids.count) % ids.count]
    }
}
