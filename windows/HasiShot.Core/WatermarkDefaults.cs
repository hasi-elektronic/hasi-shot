using System;

namespace HasiShot.Core;

/// <summary>
/// Standardwerte und einmalige Migration für das Wasserzeichen sowie die Anleitungs-Fußzeile.
/// Neue Installationen starten ohne Wasserzeichen und ohne Hasi-Elektronic-Vorgaben.
/// </summary>
public static class WatermarkDefaults
{
    public const string LegacyHasiText = "Hasi Elektronic · 07042/16391";
    public const string Placeholder = "z. B. Musterbetrieb · www.muster.example";

    public readonly record struct State(bool Enabled, string Text, bool Migrated);

    public static bool IsLegacyHasiText(string? text) =>
        text != null && string.Equals(text.Trim(), LegacyHasiText, StringComparison.OrdinalIgnoreCase);

    /// <summary>
    /// Einmalige Migration alter Einstellungen (&lt;= 1.11.0):
    /// - Neuinstallation (beide null): aus, leer, Migrated = true.
    /// - Bereits migriert (z. B. bewusste Neueingabe durch den Nutzer): unverändert behalten.
    /// - Nicht migriert + alter Hasi-Standardtext (oder fehlender Text): als nicht eingerichtet behandeln (aus, leer).
    /// - Nicht migriert + eigener Nutzertext: unverändert behalten.
    /// </summary>
    public static State Migrate(bool? enabled, string? text, bool migrated)
    {
        if (migrated)
            return new State(enabled ?? false, text ?? "", true);
        if (enabled == null && text == null)
            return new State(false, "", true);
        if (text == null || IsLegacyHasiText(text))
            return new State(false, "", true);
        return new State(enabled ?? false, text, true);
    }

    /// <summary>Fußzeile für die Schritt-für-Schritt-Anleitung: nur der eigene Text des Nutzers, sonst leer.</summary>
    public static string GuideFooter(string? watermarkText) => (watermarkText ?? "").Trim();
}
