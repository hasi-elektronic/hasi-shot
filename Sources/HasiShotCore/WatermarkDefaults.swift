import Foundation

/// Standardwerte und einmalige Migration für das Wasserzeichen sowie die Anleitungs-Fußzeile.
/// Neue Installationen starten ohne Wasserzeichen und ohne Hasi-Elektronic-Vorgaben.
public enum WatermarkDefaults {
    public static let legacyHasiText = "Hasi Elektronic · 07042/16391"
    public static let placeholder = "z. B. Musterbetrieb · www.muster.example"

    public struct State: Equatable {
        public var enabled: Bool
        public var text: String
        public var migrated: Bool

        public init(enabled: Bool, text: String, migrated: Bool) {
            self.enabled = enabled
            self.text = text
            self.migrated = migrated
        }
    }

    public static func isLegacyHasiText(_ text: String?) -> Bool {
        guard let text else { return false }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
            .caseInsensitiveCompare(legacyHasiText) == .orderedSame
    }

    /// Einmalige Migration alter Einstellungen (<= 1.11.0):
    /// - Neuinstallation (beide nil): aus, leer, migrated = true.
    /// - Bereits migriert (z. B. bewusste Neueingabe durch den Nutzer): unverändert behalten.
    /// - Nicht migriert + alter Hasi-Standardtext (oder fehlender Text): als nicht eingerichtet behandeln (aus, leer).
    /// - Nicht migriert + eigener Nutzertext: unverändert behalten.
    public static func migrate(enabled: Bool?, text: String?, migrated: Bool) -> State {
        if migrated {
            return State(enabled: enabled ?? false, text: text ?? "", migrated: true)
        }
        if enabled == nil && text == nil {
            return State(enabled: false, text: "", migrated: true)
        }
        if text == nil || isLegacyHasiText(text) {
            return State(enabled: false, text: "", migrated: true)
        }
        return State(enabled: enabled ?? false, text: text ?? "", migrated: true)
    }

    /// Fußzeile für die Schritt-für-Schritt-Anleitung: nur der eigene Text des Nutzers, sonst leer.
    public static func guideFooter(watermarkText: String) -> String {
        watermarkText.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
