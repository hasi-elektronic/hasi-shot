using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Windows.Interop;

namespace HasiShot.App;

/// <summary>Globale Tastenkürzel über RegisterHotKey und ein unsichtbares Message-Fenster.</summary>
public sealed class HotKeys : IDisposable
{
    public const uint ModNone = 0x0000;
    public const uint ModAlt = 0x0001;
    public const uint ModShift = 0x0004;
    private const uint ModNoRepeat = 0x4000;
    public const uint VkF2 = 0x71;
    public const uint VkA = 0x41;
    private const int WmHotKey = 0x0312;

    [DllImport("user32.dll", SetLastError = true)]
    private static extern bool RegisterHotKey(IntPtr hWnd, int id, uint fsModifiers, uint vk);

    [DllImport("user32.dll", SetLastError = true)]
    private static extern bool UnregisterHotKey(IntPtr hWnd, int id);

    private readonly HwndSource _source;
    private readonly Action<int> _onPress;
    private readonly List<int> _ids = new();

    public HotKeys(Action<int> onPress)
    {
        _onPress = onPress;
        var parameters = new HwndSourceParameters("HasiShotHotKeys")
        {
            Width = 0,
            Height = 0,
            WindowStyle = 0,
            ParentWindow = new IntPtr(-3), // HWND_MESSAGE
        };
        _source = new HwndSource(parameters);
        _source.AddHook(Hook);
    }

    public bool Register(int id, uint modifiers, uint vk)
    {
        if (!RegisterHotKey(_source.Handle, id, modifiers | ModNoRepeat, vk)) return false;
        _ids.Add(id);
        return true;
    }

    private IntPtr Hook(IntPtr hwnd, int msg, IntPtr wParam, IntPtr lParam, ref bool handled)
    {
        if (msg == WmHotKey)
        {
            handled = true;
            _onPress(wParam.ToInt32());
        }
        return IntPtr.Zero;
    }

    public void UnregisterAll()
    {
        foreach (var id in _ids) UnregisterHotKey(_source.Handle, id);
        _ids.Clear();
    }

    public void Dispose()
    {
        UnregisterAll();
        _source.Dispose();
    }
}
