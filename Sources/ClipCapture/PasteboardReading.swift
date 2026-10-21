import AppKit
import ClipCore

/// Abstração do pasteboard para o monitor/pipeline ser testável sem tocar no clipboard real.
public protocol PasteboardReading: Sendable {
    /// Barato (um inteiro). É a única coisa lida em cada tick do monitor.
    var changeCount: Int { get }
    /// Tipos presentes (união dos itens), sem ler bytes — usado pelo filtro de privacidade ANTES da leitura.
    func currentTypes() -> [String]
    /// Todas as representações de todos os itens, na ordem original, bytes brutos.
    func readRepresentations() -> [RawRepresentation]
}

public struct SystemPasteboard: PasteboardReading, @unchecked Sendable {
    private let pasteboard: NSPasteboard

    public init(_ pasteboard: NSPasteboard = .general) { self.pasteboard = pasteboard }

    public var changeCount: Int { pasteboard.changeCount }

    public func currentTypes() -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for item in pasteboard.pasteboardItems ?? [] {
            for t in item.types where seen.insert(t.rawValue).inserted { out.append(t.rawValue) }
        }
        return out
    }

    public func readRepresentations() -> [RawRepresentation] {
        var reps: [RawRepresentation] = []
        for (i, item) in (pasteboard.pasteboardItems ?? []).enumerated() {
            for (j, type) in item.types.enumerated() {
                guard let data = item.data(forType: type) else { continue }
                reps.append(RawRepresentation(itemIndex: i, typeOrder: j, uti: type.rawValue, data: data))
            }
        }
        return reps
    }
}
