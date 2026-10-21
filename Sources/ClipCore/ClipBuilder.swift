import Foundation

/// Monta um `ClipDraft` a partir das representações lidas do pasteboard.
/// `kind`/preview são derivados e descartáveis; o conjunto bruto de representações é a verdade.
public enum ClipBuilder {
    public static let previewByteLimit = 2048

    /// Retorna `nil` quando não há nada a guardar (pasteboard vazio) ou o tipo está desligado na política.
    public static func makeDraft(
        from reps: [RawRepresentation], source: SourceApp, policy: CapturePolicy = CapturePolicy(), now: Date = Date()
    ) -> ClipDraft? {
        guard !reps.isEmpty, policy.masterEnabled else { return nil }
        let kind = KindDetector.detect(reps)
        guard policy.allows(kind) else { return nil }

        // Limite de tamanho: representações que não cabem são deixadas de fora (item marcado
        // `isTruncated`), em vez de perder o item; sobrando só metadados se nada couber.
        var kept: [RawRepresentation] = []
        var total: Int64 = 0
        var truncated = false
        for rep in reps {
            let size = Int64(rep.data.count)
            if total + size <= policy.maxItemBytes {
                kept.append(rep)
                total += size
            } else {
                truncated = true
            }
        }

        let files = KindDetector.fileURLs(in: reps)
        let fileName = files.isEmpty ? nil : files.map(\.lastPathComponent).joined(separator: " ")
        let fileUTI = files.count == 1 ? KindDetector.fileUTI(for: files[0]) : nil

        let item = ClipItem(
            createdAt: now, lastUsedAt: now, kind: kind, primaryUTI: reps.first?.uti, isTruncated: truncated,
            previewText: previewText(for: reps, kind: kind), fileName: fileName, fileUTI: fileUTI,
            contentHash: ContentHasher.dedupHash(for: kept, kind: kind),
            sourceBundleID: source.bundleID, sourceName: source.name, byteSize: total
        )
        return ClipDraft(item: item, representations: kept)
    }

    static func previewText(for reps: [RawRepresentation], kind: ClipKind) -> String? {
        guard kind == .text || kind == .richText || kind == .link || kind == .color || kind == .document,
              let text = KindDetector.plainText(in: reps) else { return nil }
        return truncateUTF8(text, maxBytes: previewByteLimit)
    }

    public static func truncateUTF8(_ s: String, maxBytes: Int) -> String {
        guard s.utf8.count > maxBytes else { return s }
        var out = ""
        var bytes = 0
        for ch in s {
            let n = String(ch).utf8.count
            if bytes + n > maxBytes { break }
            out.append(ch)
            bytes += n
        }
        return out
    }
}
