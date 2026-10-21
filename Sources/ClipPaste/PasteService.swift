import AppKit
import CoreGraphics
import ClipCore
import ClipStorage
import ClipCapture

public protocol KeyEventPosting: Sendable {
    func postCommandV()
}

/// ⌘V sintético por CGEvent. Estado "privado" + flags explícitas: modificadores físicos ainda
/// pressionados (⇧ de ⇧Return) não se somam, senão viraria ⇧⌘V ("Colar e Ajustar Estilo").
public struct CGEventKeyPoster: KeyEventPosting {
    public init() {}
    public func postCommandV() {
        let source = CGEventSource(stateID: .privateState)
        let v: CGKeyCode = 9
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: source, virtualKey: v, keyDown: down) else { continue }
            e.flags = .maskCommand
            e.post(tap: .cghidEventTap)
        }
    }
}

public enum PasteResult: Equatable, Sendable {
    /// Escreveu no pasteboard e disparou ⌘V no app ativo.
    case pasted
    /// Escreveu no pasteboard, mas sem Acessibilidade não pôde colar: o usuário deve apertar ⌘V.
    case copiedNeedsAccessibility
    case itemMissing
}

/// Fluxo 3.7: lê as representações sob demanda → `PastePlanner` → reescreve o pasteboard (marcando a
/// escrita como própria) → fecha o painel → (se confiável) ⌘V sintético; senão deixa copiado e avisa.
@MainActor
public final class PasteService {
    private let repository: ClipRepository
    private let writer: PasteboardWriter
    private let markOwnWrite: @Sendable (Int) -> Void
    private let accessibility: AccessibilityChecking
    private let poster: KeyEventPosting
    private let settleDelay: TimeInterval

    public init(
        repository: ClipRepository, writer: PasteboardWriter = PasteboardWriter(),
        markOwnWrite: @escaping @Sendable (Int) -> Void,
        accessibility: AccessibilityChecking = AccessibilityPermission(),
        poster: KeyEventPosting = CGEventKeyPoster(), settleDelay: TimeInterval = 0.07
    ) {
        self.repository = repository
        self.writer = writer
        self.markOwnWrite = markOwnWrite
        self.accessibility = accessibility
        self.poster = poster
        self.settleDelay = settleDelay
    }

    /// Só escreve no pasteboard (usado também por "copiar sem colar").
    @discardableResult
    public func writeToPasteboard(itemID: UUID, mode: PasteMode) -> Bool {
        guard let reps = try? repository.representations(of: itemID), !reps.isEmpty else { return false }
        let cc: Int
        switch PastePlanner.plan(reps: reps, mode: mode) {
        case .representations(let r): cc = writer.write(r)
        case .plainText(let t): cc = writer.writePlainText(t)
        }
        markOwnWrite(cc)
        return true
    }

    /// `beforePost`: chamado depois de escrever e antes do ⌘V (o painel fecha aqui).
    public func paste(itemID: UUID, mode: PasteMode, beforePost: () -> Void = {}) async -> PasteResult {
        guard writeToPasteboard(itemID: itemID, mode: mode) else { return .itemMissing }
        beforePost()
        guard accessibility.isTrusted else { return .copiedNeedsAccessibility }
        try? await Task.sleep(nanoseconds: UInt64(settleDelay * 1_000_000_000))
        poster.postCommandV()
        return .pasted
    }
}
