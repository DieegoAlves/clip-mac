import AppKit
import ClipCore

/// Recola: reescreve TODAS as UTIs, no agrupamento (item) e na ordem originais; não depende de `kind`.
public struct PasteboardWriter: @unchecked Sendable {
    private let pasteboard: NSPasteboard

    public init(_ pasteboard: NSPasteboard = .general) { self.pasteboard = pasteboard }

    /// Devolve o `changeCount` resultante — passe a `ClipboardMonitor.markOwnWrite` para não recapturar.
    @discardableResult
    public func write(_ reps: [RawRepresentation]) -> Int {
        let grouped = Dictionary(grouping: reps, by: \.itemIndex)
        let items: [NSPasteboardItem] = grouped.keys.sorted().map { idx in
            let item = NSPasteboardItem()
            for rep in grouped[idx]!.sorted(by: { $0.typeOrder < $1.typeOrder }) {
                item.setData(rep.data, forType: NSPasteboard.PasteboardType(rep.uti))
            }
            return item
        }
        pasteboard.clearContents()
        pasteboard.writeObjects(items)
        return pasteboard.changeCount
    }

    /// Só texto puro (⇧Return no painel, F2).
    @discardableResult
    public func writePlainText(_ text: String) -> Int {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        return pasteboard.changeCount
    }
}
