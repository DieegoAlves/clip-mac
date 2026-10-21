import Foundation
import CryptoKit

public enum ContentHasher {
    public static func sha256Hex(_ data: Data) -> String {
        hex(SHA256.hash(data: data))
    }

    static func hex<D: Sequence>(_ digest: D) -> String where D.Element == UInt8 {
        digest.map { String(format: "%02x", $0) }.joined()
    }

    /// Hash de dedup (plano 3.4), sempre sobre o conteúdo capturado:
    /// - arquivo(s): lista ordenada de URLs;
    /// - texto puro: texto normalizado (NFC + trim);
    /// - texto + rich: texto normalizado + bytes das UTIs rich (não perde a formatação ao deduplicar);
    /// - o resto: (uti, bytes) ordenado por UTI, ignorando tipos voláteis.
    public static func dedupHash(for reps: [RawRepresentation], kind: ClipKind) -> String {
        var hasher = SHA256()
        func feed(_ s: String) {
            hasher.update(data: Data(s.utf8))
            hasher.update(data: Data([0]))
        }
        let files = KindDetector.fileURLs(in: reps).map(\.absoluteString).sorted()
        if !files.isEmpty {
            feed("files")
            files.forEach(feed)
        } else if let text = KindDetector.plainText(in: reps),
                  reps.allSatisfy({ !PasteboardTypes.imageTypes.contains($0.uti) && $0.uti != PasteboardTypes.pdf }) {
            feed("text")
            feed(normalize(text))
            let rich = reps.filter { PasteboardTypes.richTextTypes.contains($0.uti) }.sorted { $0.uti < $1.uti }
            for rep in rich {
                feed(rep.uti)
                hasher.update(data: rep.data)
            }
        } else {
            feed("raw")
            let relevant = reps.filter { !PasteboardTypes.volatileForDedup.contains($0.uti) }
                .sorted { ($0.itemIndex, $0.uti) < ($1.itemIndex, $1.uti) }
            for rep in relevant {
                feed("\(rep.itemIndex)")
                feed(rep.uti)
                hasher.update(data: rep.data)
            }
        }
        return hex(hasher.finalize())
    }

    public static func normalize(_ text: String) -> String {
        text.precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
