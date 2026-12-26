using System;
using System.Collections.Generic;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace HasiShot.App;

/// <summary>Randloses Fenster über dem gesamten virtuellen Bildschirm; zeigt das eingefrorene Bild abgedunkelt.</summary>
public sealed class SelectionOverlayWindow : Window
{
    [DllImport("user32.dll")]
    private static extern bool SetWindowPos(IntPtr hWnd, IntPtr hWndInsertAfter, int x, int y, int cx, int cy, uint flags);

    private static readonly IntPtr HwndTopmost = new(-1);
    private const uint SwpShowWindow = 0x0040;

    private readonly Captured _captured;
    private readonly SelectionElement _element;
    private bool _done;
    private Int32Rect? _lastRect;

    public event Action<BitmapSource?>? Completed;
    /// <summary>Gewählter Bereich in Pixeln des virtuellen Bildschirms (null = abgebrochen).</summary>
    public event Action<Int32Rect?>? RegionCompleted;

    public SelectionOverlayWindow(Captured captured)
    {
        _captured = captured;
        WindowStyle = WindowStyle.None;
        ResizeMode = ResizeMode.NoResize;
        ShowInTaskbar = false;
        Topmost = true;
        Background = Brushes.Black;
        Cursor = Cursors.Cross;
        WindowStartupLocation = WindowStartupLocation.Manual;
        SizeToContent = SizeToContent.Manual;

        _element = new SelectionElement(captured.Image, captured.Windows);
        _element.Selected += rect => { _lastRect = rect; Finish(Crop(rect)); };
        _element.Cancelled += () => Finish(null);
        Content = _element;

        SourceInitialized += (_, _) =>
        {
            var hwnd = new WindowInteropHelper(this).Handle;
            var b = _captured.VirtualBounds;
            SetWindowPos(hwnd, HwndTopmost, b.Left, b.Top, b.Width, b.Height, SwpShowWindow);
        };
        Loaded += (_, _) =>
        {
            Activate();
            _element.Focus();
            Keyboard.Focus(_element);
        };
    }

    private BitmapSource Crop(Int32Rect rect)
    {
        var cropped = new CroppedBitmap(_captured.Image, rect);
        cropped.Freeze();
        return cropped;
    }

    private void Finish(BitmapSource? result)
    {
        if (_done) return;
        _done = true;
        Close();
        Completed?.Invoke(result);
        RegionCompleted?.Invoke(result == null ? null : _lastRect);
    }
}

public sealed class SelectionElement : FrameworkElement
{
    private readonly BitmapSource _image;
    private readonly IReadOnlyList<System.Drawing.Rectangle> _windows;
    private Point? _start;
    private Point? _current;
    private Int32Rect? _hovered; // in Bildpixeln

    public event Action<Int32Rect>? Selected;
    public event Action? Cancelled;

    public SelectionElement(BitmapSource image, IReadOnlyList<System.Drawing.Rectangle>? windows = null)
    {
        _image = image;
        _windows = windows ?? Array.Empty<System.Drawing.Rectangle>();
        Focusable = true;
        Loaded += (_, _) => UpdateHover(Mouse.GetPosition(this));
    }

    private void UpdateHover(Point p)
    {
        Int32Rect? next = null;
        if (p.X >= 0 && p.Y >= 0 && p.X <= ActualWidth && p.Y <= ActualHeight)
        {
            int px = (int)Math.Round(p.X * ScaleX), py = (int)Math.Round(p.Y * ScaleY);
            foreach (var w in _windows)
            {
                if (!w.Contains(px, py)) continue;
                var clipped = System.Drawing.Rectangle.Intersect(w, new System.Drawing.Rectangle(0, 0, _image.PixelWidth, _image.PixelHeight));
                next = new Int32Rect(clipped.X, clipped.Y, clipped.Width, clipped.Height);
                break;
            }
        }
        if (!Equals(next, _hovered)) { _hovered = next; InvalidateVisual(); }
    }

    private Rect ToDips(Int32Rect r) => new(r.X / ScaleX, r.Y / ScaleY, r.Width / ScaleX, r.Height / ScaleY);

    private double ScaleX => _image.PixelWidth / Math.Max(1, ActualWidth);
    private double ScaleY => _image.PixelHeight / Math.Max(1, ActualHeight);

    private Rect? SelectionRect => _start is { } s && _current is { } c ? new Rect(s, c) : null;

    protected override void OnRender(DrawingContext dc)
    {
        var full = new Rect(0, 0, ActualWidth, ActualHeight);
        dc.DrawImage(_image, full);
        var dim = new SolidColorBrush(Color.FromArgb(115, 0, 0, 0));
        bool windowHover = SelectionRect == null;
        Rect? highlight = SelectionRect ?? (_hovered is { } h ? ToDips(h) : null);
        if (highlight is not { } sel)
        {
            dc.DrawRectangle(dim, null, full);
            return;
        }
        var geometry = new CombinedGeometry(GeometryCombineMode.Exclude, new RectangleGeometry(full), new RectangleGeometry(sel));
        dc.DrawGeometry(dim, null, geometry);
        dc.DrawRectangle(null, windowHover ? new Pen(new SolidColorBrush(Color.FromRgb(59, 186, 223)), 2) : new Pen(Brushes.White, 1), sel);

        var px = windowHover && _hovered is { } hv ? hv : ToPixels(sel);
        var text = new FormattedText($"{px.Width} × {px.Height}", CultureInfo.CurrentCulture, FlowDirection.LeftToRight,
            new Typeface("Segoe UI"), 12, Brushes.White, VisualTreeHelper.GetDpi(this).PixelsPerDip);
        var origin = new Point(sel.Left, sel.Bottom + 6);
        if (origin.Y + text.Height + 4 > ActualHeight) origin.Y = sel.Top - text.Height - 6;
        dc.DrawRoundedRectangle(new SolidColorBrush(Color.FromArgb(180, 0, 0, 0)), null,
            new Rect(origin.X - 4, origin.Y - 2, text.Width + 8, text.Height + 4), 4, 4);
        dc.DrawText(text, origin);
    }

    private Int32Rect ToPixels(Rect r)
    {
        int x = (int)Math.Round(r.X * ScaleX), y = (int)Math.Round(r.Y * ScaleY);
        int w = (int)Math.Round(r.Width * ScaleX), h = (int)Math.Round(r.Height * ScaleY);
        x = Math.Clamp(x, 0, Math.Max(0, _image.PixelWidth - 1));
        y = Math.Clamp(y, 0, Math.Max(0, _image.PixelHeight - 1));
        w = Math.Clamp(w, 0, _image.PixelWidth - x);
        h = Math.Clamp(h, 0, _image.PixelHeight - y);
        return new Int32Rect(x, y, w, h);
    }

    protected override void OnMouseLeftButtonDown(MouseButtonEventArgs e)
    {
        _start = _current = e.GetPosition(this);
        CaptureMouse();
        InvalidateVisual();
    }

    protected override void OnMouseMove(MouseEventArgs e)
    {
        if (_start == null)
        {
            UpdateHover(e.GetPosition(this));
            return;
        }
        if (e.LeftButton != MouseButtonState.Pressed) return;
        _current = e.GetPosition(this);
        InvalidateVisual();
    }

    protected override void OnMouseLeftButtonUp(MouseButtonEventArgs e)
    {
        if (_start == null) return;
        _current = e.GetPosition(this);
        ReleaseMouseCapture();
        var sel = SelectionRect;
        _start = _current = null;
        InvalidateVisual();
        if (sel is not { } r) return;
        var px = ToPixels(r);
        if ((px.Width < 3 || px.Height < 3) && _hovered is { } hovered) px = hovered; // Klick ohne Ziehen → Fenster
        if (px.Width >= 3 && px.Height >= 3) Selected?.Invoke(px);
    }

    protected override void OnKeyDown(KeyEventArgs e)
    {
        if (e.Key == Key.Escape)
        {
            e.Handled = true;
            Cancelled?.Invoke();
        }
    }
}
