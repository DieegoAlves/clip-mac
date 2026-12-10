import Foundation

/// Estado de acesso do app ao pasteboard geral (macOS 15.4+: `NSPasteboard.accessBehavior`).
/// Tipo puro para a decisão ser testável sem tocar no sistema.
public enum PasteboardAccess: Equatable, Sendable {
    /// `.default` / `.alwaysAllow`, ou SO anterior ao 15.4 (sem a API): pode ler.
    /// (No `.default` o sistema mostra o alerta na primeira leitura; negar leva a `.denied`.)
    case allowed
    /// `.ask`: cada leitura programática pergunta ao usuário — não insistir.
    case ask
    /// `.alwaysDeny`.
    case denied
}

public enum PasteboardAccessPolicy {
    /// O monitor só lê o pasteboard quando o acesso é permitido; em `.ask`/`.denied` ele para
    /// (sem tentar ler, sem timer) e só reavalia em eventos baratos (troca de app, menu aberto).
    public static func shouldMonitor(_ access: PasteboardAccess) -> Bool { access == .allowed }
}
