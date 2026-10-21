import Foundation
import ClipCore
import ClipCapture

/// Configurações mínimas do F1 (UserDefaults; sem UI ainda — `defaults write app.clip.mac <chave> …`).
/// `maxItemMB` (Int), `excludedApps` ([String] bundle ids a somar aos padrões),
/// `disabledKinds` ([String] ClipKind a desligar), `captureUniversal` (Bool, padrão true).
struct AppSettings {
    static func load(_ d: UserDefaults = .standard) -> CapturePipeline.Settings {
        var privacy = PrivacyFilter()
        if let extra = d.stringArray(forKey: "excludedApps") { privacy.excludedBundleIDs.formUnion(extra) }

        var policy = CapturePolicy()
        if d.object(forKey: "captureUniversal") != nil { policy.masterEnabled = d.bool(forKey: "captureUniversal") }
        if d.object(forKey: "maxItemMB") != nil { policy.maxItemBytes = Int64(max(1, d.integer(forKey: "maxItemMB"))) * 1024 * 1024 }
        if let off = d.stringArray(forKey: "disabledKinds") {
            policy.enabledKinds.subtract(off.compactMap(ClipKind.init(rawValue:)))
        }
        return CapturePipeline.Settings(privacy: privacy, policy: policy)
    }
}
