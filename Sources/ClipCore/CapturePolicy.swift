import Foundation

/// Captura universal configurável (plano 3.4): chave mestra + interruptores por tipo (todos ligados)
/// + limite de tamanho por item. Privacidade (`PrivacyFilter`) prevalece sobre qualquer interruptor.
public struct CapturePolicy: Equatable, Sendable {
    public static let defaultMaxItemBytes: Int64 = 200 * 1024 * 1024

    public var masterEnabled: Bool
    public var enabledKinds: Set<ClipKind>
    public var maxItemBytes: Int64

    public init(masterEnabled: Bool = true, enabledKinds: Set<ClipKind> = Set(ClipKind.allCases),
                maxItemBytes: Int64 = CapturePolicy.defaultMaxItemBytes) {
        self.masterEnabled = masterEnabled
        self.enabledKinds = enabledKinds
        self.maxItemBytes = maxItemBytes
    }

    public func allows(_ kind: ClipKind) -> Bool { masterEnabled && enabledKinds.contains(kind) }
}
