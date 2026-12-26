using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Runtime.InteropServices;
using System.Text;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using WF = System.Windows.Forms;

namespace HasiShot.App;

/// <summary>Eingefrorenes Bild des gesamten virtuellen Bildschirms plus dessen Pixel-Bounds.</summary>
/// <summary>Windows: Pixel-Rechtecke sichtbarer Fenster relativ zum virtuellen Bildschirm, vorne → hinten.</summary>
public sealed record Captured(BitmapSource Image, Rectangle VirtualBounds, IReadOnlyList<Rectangle> Windows);

public static class ScreenCapturer
{
    public static Captured Capture()
    {
        var bounds = WF.SystemInformation.VirtualScreen;
        using var bitmap = new Bitmap(bounds.Width, bounds.Height, System.Drawing.Imaging.PixelFormat.Format32bppArgb);
        using (var g = Graphics.FromImage(bitmap))
        {
            g.CopyFromScreen(bounds.Left, bounds.Top, 0, 0, bounds.Size, CopyPixelOperation.SourceCopy);
        }
        var windows = WindowFinder.VisibleWindows();
        for (int i = 0; i < windows.Count; i++) windows[i] = new Rectangle(windows[i].X - bounds.Left, windows[i].Y - bounds.Top, windows[i].Width, windows[i].Height);
        return new Captured(ToBitmapSource(bitmap), bounds, windows);
    }

    /// <summary>Ausschnitt des Bildschirms, auf dem sich der Mauszeiger befindet (Pixelrechteck relativ zum virtuellen Bildschirm).</summary>
    public static Int32Rect ScreenUnderCursor(Captured captured)
    {
        var screen = WF.Screen.FromPoint(WF.Cursor.Position).Bounds;
        var v = captured.VirtualBounds;
        var r = Rectangle.Intersect(screen, v);
        return new Int32Rect(r.X - v.Left, r.Y - v.Top, r.Width, r.Height);
    }

    private static BitmapSource ToBitmapSource(Bitmap bitmap)
    {
        var rect = new Rectangle(0, 0, bitmap.Width, bitmap.Height);
        var data = bitmap.LockBits(rect, System.Drawing.Imaging.ImageLockMode.ReadOnly, System.Drawing.Imaging.PixelFormat.Format32bppArgb);
        try
        {
            var source = BitmapSource.Create(bitmap.Width, bitmap.Height, 96, 96, PixelFormats.Bgra32, null,
                data.Scan0, data.Stride * bitmap.Height, data.Stride);
            source.Freeze();
            return source;
        }
        finally
        {
            bitmap.UnlockBits(data);
        }
    }
}

/// <summary>Sichtbare Top-Level-Fenster anderer Prozesse (Z-Reihenfolge vorne → hinten), Bounds in Bildschirmpixeln.</summary>
public static class WindowFinder
{
    private delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);

    [DllImport("user32.dll")] private static extern bool EnumWindows(EnumWindowsProc callback, IntPtr lParam);
    [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr hWnd);
    [DllImport("user32.dll")] private static extern bool IsIconic(IntPtr hWnd);
    [DllImport("user32.dll")] private static extern int GetWindowTextLength(IntPtr hWnd);
    [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint processId);
    [DllImport("dwmapi.dll")] private static extern int DwmGetWindowAttribute(IntPtr hWnd, int attribute, out RECT value, int size);
    [DllImport("dwmapi.dll")] private static extern int DwmGetWindowAttribute(IntPtr hWnd, int attribute, out int value, int size);

    [StructLayout(LayoutKind.Sequential)]
    private struct RECT { public int Left, Top, Right, Bottom; }

    private const int DwmwaCloaked = 14;
    private const int DwmwaExtendedFrameBounds = 9;

    public static List<Rectangle> VisibleWindows()
    {
        var result = new List<Rectangle>();
        uint myPid = (uint)Environment.ProcessId;
        EnumWindows((hWnd, _) =>
        {
            if (!IsWindowVisible(hWnd) || IsIconic(hWnd) || GetWindowTextLength(hWnd) == 0) return true;
            GetWindowThreadProcessId(hWnd, out var pid);
            if (pid == myPid) return true;
            if (DwmGetWindowAttribute(hWnd, DwmwaCloaked, out int cloaked, sizeof(int)) == 0 && cloaked != 0) return true;
            if (DwmGetWindowAttribute(hWnd, DwmwaExtendedFrameBounds, out RECT r, Marshal.SizeOf<RECT>()) != 0) return true;
            var rect = Rectangle.FromLTRB(r.Left, r.Top, r.Right, r.Bottom);
            if (rect.Width >= 40 && rect.Height >= 40) result.Add(rect);
            return true;
        }, IntPtr.Zero);
        return result;
    }
}
