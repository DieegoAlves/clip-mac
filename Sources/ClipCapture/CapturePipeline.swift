import Foundation
import ClipCore
import ClipStorage

public enum SkipReason: Equatable, Sendable {
    case privacy(PrivacyReason)
    case policy      // captura desligada (mestra ou por tipo)
    case empty
    case storageError
}

public enum CaptureOutcome: Sendable {
    case stored(ClipItem, duplicate: Bool)
    case skipped(SkipReason)
}

/// pasteboard → PrivacyFilter → leitura bruta → ClipBuilder (kind/hash/limites) → Repository (dedup).
public final class CapturePipeline: @unchecked Sendable {
    public struct Settings: Sendable {
        public var privacy: PrivacyFilter
        public var policy: CapturePolicy
        public init(privacy: PrivacyFilter = PrivacyFilter(), policy: CapturePolicy = CapturePolicy()) {
            self.privacy = privacy
            self.policy = policy
        }
    }

    private let repository: ClipRepository
    private let lock = NSLock()
    private var _settings: Settings

    public init(repository: ClipRepository, settings: Settings = Settings()) {
        self.repository = repository
        _settings = settings
    }

    public var settings: Settings {
        get { lock.lock(); defer { lock.unlock() }; return _settings }
        set { lock.lock(); defer { lock.unlock() }; _settings = newValue }
    }

    public func process(_ pasteboard: PasteboardReading, source: SourceApp, now: Date = Date()) -> CaptureOutcome {
        let s = settings
        guard s.policy.masterEnabled else { return .skipped(.policy) }

        // Privacidade ANTES de ler qualquer byte: conteúdo concealed/transient nunca é lido nem guardado.
        let decision = s.privacy.evaluate(types: pasteboard.currentTypes(), sourceBundleID: source.bundleID)
        if case .deny(let reason) = decision { return .skipped(.privacy(reason)) }

        let reps = pasteboard.readRepresentations()
        guard !reps.isEmpty else { return .skipped(.empty) }
        guard let draft = ClipBuilder.makeDraft(from: reps, source: source, policy: s.policy, now: now) else {
            return .skipped(.policy)
        }
        do {
            let result = try repository.insertOrBump(draft, now: now)
            return .stored(result.item, duplicate: result.wasDuplicate)
        } catch {
            return .skipped(.storageError)
        }
    }
}
