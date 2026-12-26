using System;
using System.Collections.Generic;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;

namespace HasiShot.App;

/// <summary>Gespeichertes Tastenkürzel (Win32 Virtual-Key, RegisterHotKey-Modifier, Anzeige).</summary>
public sealed class HotKeySetting
{
    public uint Vk { get; set; }
    public uint Mods { get; set; }
    public string Label { get; set; } = "";

    public static HotKeySetting F2 => new() { Vk = HotKeys.VkF2, Mods = HotKeys.ModNone, Label = "F2" };
    public static HotKeySetting AltA => new() { Vk = HotKeys.VkA, Mods = HotKeys.ModAlt, Label = "Alt+A" };
    public static HotKeySetting ShiftF2 => new() { Vk = HotKeys.VkF2, Mods = HotKeys.ModShift, Label = "Shift+F2" };
    public static HotKeySetting CtrlF2 => new() { Vk = HotKeys.VkF2, Mods = 0x0002, Label = "Strg+F2" };

    /// <summary>Aus einem Tastendruck; null, wenn die Kombination als globales Kürzel ungeeignet ist.</summary>
    public static HotKeySetting? From(KeyEventArgs e)
    {
        var key = e.Key == Key.System ? e.SystemKey : e.Key;
        if (key is Key.LeftCtrl or Key.RightCtrl or Key.LeftAlt or Key.RightAlt or Key.LeftShift or Key.RightShift or Key.LWin or Key.RWin or Key.None) return null;
        uint mods = 0;
        var parts = new List<string>();
        var m = e.KeyboardDevice.Modifiers;
        if (m.HasFlag(ModifierKeys.Control)) { mods |= 0x0002; parts.Add("Strg"); }
        if (m.HasFlag(ModifierKeys.Alt)) { mods |= HotKeys.ModAlt; parts.Add("Alt"); }
        if (m.HasFlag(ModifierKeys.Shift)) { mods |= HotKeys.ModShift; parts.Add("Shift"); }
        if (m.HasFlag(ModifierKeys.Windows)) { mods |= 0x0008; parts.Add("Win"); }
        bool isFunctionKey = key >= Key.F1 && key <= Key.F24;
        if (!isFunctionKey && mods == 0) return null; // Buchstaben/Ziffern nur mit Modifier
        parts.Add(KeyName(key));
        return new HotKeySetting { Vk = (uint)KeyInterop.VirtualKeyFromKey(key), Mods = mods, Label = string.Join("+", parts) };
    }

    private static string KeyName(Key key) => key switch
    {
        >= Key.D0 and <= Key.D9 => ((char)('0' + (key - Key.D0))).ToString(),
        >= Key.NumPad0 and <= Key.NumPad9 => "Num" + (key - Key.NumPad0),
        Key.Space => "Leertaste",
        Key.Return => "Enter",
        Key.Tab => "Tab",
        Key.Escape => "Esc",
        Key.Snapshot => "Druck",
        Key.Insert => "Einfg",
        Key.Home => "Pos1",
        Key.End => "Ende",
        Key.PageUp => "Bild↑",
        Key.PageDown => "Bild↓",
        _ => key.ToString(),
    };
}

/// <summary>Klickbares Feld: Klick → „Taste drücken…“, nächste Kombination wird gespeichert. Esc = abbrechen, Entf/Rück = löschen.</summary>
public sealed class HotKeyRecorder : Button
{
    private HotKeySetting? _setting;
    private bool _recording;

    public event Action<HotKeySetting?>? Changed;

    public HotKeyRecorder(HotKeySetting? setting)
    {
        _setting = setting;
        Width = 170;
        Padding = new Thickness(6, 3, 6, 3);
        HorizontalContentAlignment = HorizontalAlignment.Center;
        Focusable = true;
        Click += (_, _) => { _recording = true; UpdateTitle(); Focus(); Keyboard.Focus(this); };
        LostKeyboardFocus += (_, _) => { _recording = false; UpdateTitle(); };
        PreviewKeyDown += OnPreviewKeyDown;
        UpdateTitle();
    }

    private void UpdateTitle() => Content = _recording ? "Taste drücken… (Esc)" : (_setting?.Label ?? "– aus –");

    private void OnPreviewKeyDown(object sender, KeyEventArgs e)
    {
        if (!_recording) return;
        e.Handled = true;
        var key = e.Key == Key.System ? e.SystemKey : e.Key;
        if (key == Key.Escape) { }
        else if (key is Key.Back or Key.Delete) { _setting = null; Changed?.Invoke(null); }
        else
        {
            var setting = HotKeySetting.From(e);
            if (setting == null) { System.Media.SystemSounds.Beep.Play(); return; }
            _setting = setting;
            Changed?.Invoke(setting);
        }
        _recording = false;
        UpdateTitle();
        Keyboard.ClearFocus();
    }
}
