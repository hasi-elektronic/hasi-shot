using System;
using System.IO;
using System.Text.Json;
using Microsoft.Win32;

namespace HasiShot.App;

/// <summary>Ein selbst angelegter Stempel: Text, frei gewählte Farbe (#RRGGBB), optional mit Tagesdatum.</summary>
public sealed class StampDefinition
{
    public string Text { get; set; } = "NEU";
    /// <summary>Farbe als #RRGGBB. Leer bei Einträgen bis 1.8.0 — dann gilt <see cref="ColorName"/>.</summary>
    public string ColorHex { get; set; } = "";
    /// <summary>Nur noch zum Lesen alter Einstellungen (Paletten-Name).</summary>
    public string? ColorName { get; set; }
    public bool WithDate { get; set; }

    public static System.Collections.Generic.List<StampDefinition> Defaults() => new()
    {
        new StampDefinition { Text = "ERLEDIGT", ColorHex = ToHex(Palette.Colors[2].Color), WithDate = true },
        new StampDefinition { Text = "GEPRÜFT", ColorHex = ToHex(Palette.Colors[3].Color) },
        new StampDefinition { Text = "WICHTIG", ColorHex = ToHex(Palette.Colors[0].Color) },
    };

    public static string ToHex(HasiShot.Core.Rgb c) => $"#{c.R:X2}{c.G:X2}{c.B:X2}";

    public static HasiShot.Core.Rgb? FromHex(string? hex)
    {
        if (string.IsNullOrWhiteSpace(hex)) return null;
        var s = hex.Trim().TrimStart('#');
        if (s.Length != 6 || !int.TryParse(s, System.Globalization.NumberStyles.HexNumber, null, out var v)) return null;
        return new HasiShot.Core.Rgb((byte)(v >> 16), (byte)(v >> 8), (byte)v);
    }

    [System.Text.Json.Serialization.JsonIgnore]
    public HasiShot.Core.Rgb Color
    {
        get
        {
            if (FromHex(ColorHex) is { } rgb) return rgb;
            foreach (var (name, color) in Palette.Colors) if (name == ColorName) return color;
            return Palette.Colors[0].Color;
        }
        set => ColorHex = ToHex(value);
    }

    /// <summary>Für die Farbspalte in den Einstellungen.</summary>
    [System.Text.Json.Serialization.JsonIgnore]
    public System.Windows.Media.Brush Brush => Palette.Brush(Color);

    /// <summary>Fertiger Text, wie er aufs Bild kommt.</summary>
    public string ResolvedText
    {
        get
        {
            var t = Text.Trim();
            if (!WithDate) return t;
            var date = DateTime.Now.ToString("dd.MM.yyyy");
            return t.Length == 0 ? date : $"{t} {date}";
        }
    }
}

/// <summary>Einstellungen in %APPDATA%\HasiShot\settings.json. Änderungen lösen <see cref="Changed"/> aus.</summary>
public sealed class Settings
{
    public static Settings Current { get; } = Load();
    public static event Action? Changed;

    public HotKeySetting? HotkeyRegion { get; set; } = HotKeySetting.F2;
    public HotKeySetting? HotkeyRegionAlt { get; set; } = HotKeySetting.AltA;
    public HotKeySetting? HotkeyFullScreen { get; set; } = HotKeySetting.ShiftF2;
    public HotKeySetting? HotkeyRecord { get; set; } = HotKeySetting.CtrlF2;
    public bool CopyOnCapture { get; set; } = true;
    public string? SaveFolder { get; set; }
    public int DefaultColorIndex { get; set; }
    public int DefaultWidthIndex { get; set; } = 1;
    /// <summary>Zuletzt frei gewählte Farbe im Editor (Knopf „Eigene Farbe“).</summary>
    public string CustomColorHex { get; set; } = "#944AD9";
    /// <summary>Zuletzt im Sichern-Dialog gewähltes Format: 1 = PNG, 2 = PDF (A4).</summary>
    public int SaveFormatIndex { get; set; } = 1;
    public bool WatermarkEnabled { get; set; } = false;
    public string WatermarkText { get; set; } = "";
    public bool WatermarkDate { get; set; } = true;
    /// <summary>Einmalige Migration alter Hasi-Standardwerte (&lt;= 1.11.0) wurde abgeschlossen.</summary>
    public bool LegacyHasiWatermarkMigrated { get; set; }
    /// <summary>Eigene Stempel. Leere Liste ist erlaubt — dann bietet der Editor keine an.</summary>
    public System.Collections.Generic.List<StampDefinition> Stamps { get; set; } = StampDefinition.Defaults();
    /// <summary>Hinweis „An Taskleiste anheften“ wurde beim ersten Start gezeigt.</summary>
    public bool TaskbarHintShown { get; set; }

    private static string FilePath =>
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "HasiShot", "settings.json");

    public string ResolvedSaveFolder => string.IsNullOrWhiteSpace(SaveFolder)
        ? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), "HasiShot")
        : SaveFolder!;

    public string? WatermarkString
    {
        get
        {
            if (!WatermarkEnabled) return null;
            var text = WatermarkText.Trim();
            if (!WatermarkDate) return text.Length == 0 ? null : text;
            var date = DateTime.Now.ToString("dd.MM.yyyy");
            return text.Length == 0 ? date : $"{text} · {date}";
        }
    }

    private static Settings Load()
    {
        try
        {
            if (File.Exists(FilePath))
            {
                var loaded = JsonSerializer.Deserialize<Settings>(File.ReadAllText(FilePath)) ?? new Settings();
                if (!loaded.LegacyHasiWatermarkMigrated)
                {
                    var state = HasiShot.Core.WatermarkDefaults.Migrate(loaded.WatermarkEnabled, loaded.WatermarkText, false);
                    var clearedLegacy = HasiShot.Core.WatermarkDefaults.IsLegacyHasiText(loaded.WatermarkText);
                    loaded.WatermarkEnabled = state.Enabled;
                    loaded.WatermarkText = state.Text;
                    loaded.LegacyHasiWatermarkMigrated = true;
                    if (clearedLegacy) loaded.Save();
                }
                return loaded;
            }
        }
        catch { /* defekte Datei → Standardwerte */ }
        return new Settings { LegacyHasiWatermarkMigrated = true };
    }

    public void Save()
    {
        LegacyHasiWatermarkMigrated = true;
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(FilePath)!);
            File.WriteAllText(FilePath, JsonSerializer.Serialize(this, new JsonSerializerOptions { WriteIndented = true }));
        }
        catch { /* nicht kritisch */ }
        Changed?.Invoke();
    }

    // Autostart über HKCU\...\Run
    private const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";

    public static bool Autostart
    {
        get
        {
            using var key = Registry.CurrentUser.OpenSubKey(RunKey);
            return key?.GetValue("HasiShot") is string;
        }
        set
        {
            using var key = Registry.CurrentUser.CreateSubKey(RunKey);
            if (key == null) return;
            if (value) key.SetValue("HasiShot", $"\"{Environment.ProcessPath}\"");
            else key.DeleteValue("HasiShot", false);
        }
    }
}
