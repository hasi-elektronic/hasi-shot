using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using HasiShot.Core;

namespace HasiShot.App;

/// <summary>Zeichenfläche des Editors. Bildpixel × Zoom = Anzeigegröße.</summary>
public sealed class CanvasElement : FrameworkElement
{
    private BitmapSource _base;
    private readonly AnnotationStore _store;
    private SceneDrawer _drawer;
    private AnnotationGeometry.Handle? _activeHandle;
    public string? Watermark { get; set; }
    public BitmapSource Base => _base;
    public event Action<Rc>? CropRequested;
    private Annotation? _pending;
    private Pt? _dragStart;
    private Tool _tool = Tool.Arrow;
    private int _selectedIndex = -1;
    private Annotation? _moveOriginal;
    private Annotation? _movePreview;

    // Text scannen
    private bool _textMode;
    private OcrResult? _ocr;
    private HashSet<WordRef> _textSelection = new();
    private HashSet<WordRef> _textSelectionBase = new();
    private Rc? _textDragRect;
    /// <summary>Textmodus: Auswahl hat sich geändert.</summary>
    public event Action? TextSelectionChanged;

    public double Zoom { get; set; } = 1;
    public Tool Tool
    {
        get => _tool;
        set
        {
            _tool = value;
            if (value != Tool.Select) Deselect();
            UpdateCursor();
        }
    }
    public int SelectedIndex => _selectedIndex;
    public bool IsTextMode => _textMode;
    public IReadOnlySet<WordRef> TextSelection => _textSelection;

    public OcrResult? Ocr
    {
        get => _ocr;
        set { _ocr = value; _textSelection = new(); InvalidateVisual(); }
    }

    /// <summary>Textmaß für Treffertests: Stempel haben ihre eigene Schrift.</summary>
    public static (double W, double H) MeasureText(string text, double fontSize)
    {
        if (fontSize == StampMetrics.FontSize) return SceneDrawer.MeasureStamp(text);
        var ft = new System.Windows.Media.FormattedText(text, System.Globalization.CultureInfo.InvariantCulture, FlowDirection.LeftToRight,
            new Typeface(new FontFamily("Segoe UI"), FontStyles.Normal, FontWeights.Bold, FontStretches.Normal), fontSize, Brushes.Black, 1.0);
        return (ft.Width, ft.Height);
    }
    public StrokeStyle Stroke { get; set; } = new(Palette.Colors[0].Color, Palette.LineWidths[1]);
    /// <summary>Der Stempel, den das Stempel-Werkzeug setzt. null = keiner angelegt.</summary>
    public StampDefinition? Stamp { get; set; }

    public event Action? Changed;
    public event Action<Pt>? TextRequested;

    /// <summary>Nach Zuschneiden: neues Basisbild.</summary>
    public void ReplaceBase(BitmapSource image)
    {
        _base = image;
        _drawer = new SceneDrawer(image);
        Deselect();
        InvalidateMeasure();
        InvalidateVisual();
    }

    public CanvasElement(BitmapSource baseImage, AnnotationStore store)
    {
        _base = baseImage;
        _store = store;
        _drawer = new SceneDrawer(baseImage);
        Focusable = true;
        Cursor = Cursors.Cross;
    }

    private void UpdateCursor() => Cursor = _textMode ? Cursors.IBeam : (_tool == Tool.Select ? Cursors.Arrow : Cursors.Cross);

    protected override Size MeasureOverride(Size availableSize) => new(_base.PixelWidth * Zoom, _base.PixelHeight * Zoom);

    private static readonly SolidColorBrush Blue = Freeze(new SolidColorBrush(Color.FromRgb(0, 122, 255)));
    private static T Freeze<T>(T f) where T : Freezable { f.Freeze(); return f; }

    protected override void OnRender(DrawingContext dc)
    {
        dc.PushTransform(new ScaleTransform(Zoom, Zoom));
        IReadOnlyList<Annotation> shown = _store.Annotations;
        if (_selectedIndex >= 0 && _selectedIndex < shown.Count && _movePreview != null)
        {
            var copy = new List<Annotation>(shown) { [_selectedIndex] = _movePreview };
            shown = copy;
        }
        _drawer.Draw(dc, shown, Tool == Tool.Crop || _textMode ? null : _pending, Watermark);
        if (Tool == Tool.Crop && _pending is Annotation.Rect cropRect)
        {
            var r = new Rect(cropRect.Bounds.X, cropRect.Bounds.Y, cropRect.Bounds.W, cropRect.Bounds.H);
            var full = new Rect(0, 0, _base.PixelWidth, _base.PixelHeight);
            dc.DrawGeometry(new SolidColorBrush(Color.FromArgb(90, 0, 0, 0)), null, new CombinedGeometry(GeometryCombineMode.Exclude, new RectangleGeometry(full), new RectangleGeometry(r)));
            dc.DrawRectangle(null, new Pen(Brushes.White, 1 / Zoom) { DashStyle = new DashStyle(new[] { 4.0, 3.0 }, 0) }, r);
        }
        if (_textMode) DrawTextOverlay(dc);
        else if (_selectedIndex >= 0 && _selectedIndex < shown.Count) DrawSelection(dc, shown[_selectedIndex]);
        dc.Pop();
    }

    private void DrawSelection(DrawingContext dc, Annotation annotation)
    {
        var pen = new Pen(Blue, 1.5 / Zoom) { DashStyle = new DashStyle(new[] { 4.0, 2.5 }, 0) };
        if (AnnotationGeometry.Outline(annotation, MeasureText) is { } corners)
        {
            // Gedrehter Rahmen, etwas nach außen versetzt.
            double cx = corners.Average(c => c.X), cy = corners.Average(c => c.Y);
            var grown = corners.Select(c =>
            {
                double d = Math.Sqrt((c.X - cx) * (c.X - cx) + (c.Y - cy) * (c.Y - cy));
                return d == 0 ? new Point(c.X, c.Y) : new Point(c.X + (c.X - cx) / d * 6, c.Y + (c.Y - cy) / d * 6);
            }).ToList();
            var geometry = new StreamGeometry();
            using (var ctx = geometry.Open())
            {
                ctx.BeginFigure(grown[0], false, true);
                ctx.PolyLineTo(grown.Skip(1).ToList(), true, false);
            }
            dc.DrawGeometry(null, pen, geometry);
        }
        else
        {
            var b = AnnotationGeometry.BoundingBox(annotation, SceneDrawer.CounterRadius, MeasureText);
            dc.DrawRectangle(null, pen, new Rect(b.X - 5, b.Y - 5, b.W + 10, b.H + 10));
        }
        double size = 8 / Zoom;
        foreach (var (handle, pt) in AnnotationGeometry.Handles(annotation, MeasureText))
        {
            if (handle == AnnotationGeometry.Handle.Rotate)
            {
                if (AnnotationGeometry.LocalFrame(annotation, MeasureText) is { } frame && AnnotationGeometry.Rotation(annotation) is { } angle)
                {
                    var stemStart = AnnotationGeometry.RotatePoint(new Pt(frame.Center.X, frame.Rect.Y - 6), frame.Center, angle);
                    dc.DrawLine(new Pen(Blue, 1 / Zoom), new Point(stemStart.X, stemStart.Y), new Point(pt.X, pt.Y));
                }
                dc.DrawEllipse(Blue, new Pen(Brushes.White, 1.5 / Zoom), new Point(pt.X, pt.Y), 7 / Zoom, 7 / Zoom);
                continue;
            }
            dc.DrawRectangle(Brushes.White, new Pen(Blue, 1 / Zoom), new Rect(pt.X - size / 2, pt.Y - size / 2, size, size));
        }
    }

    private static readonly SolidColorBrush DimBrush = Freeze(new SolidColorBrush(Color.FromArgb(64, 0, 0, 0)));
    private static readonly SolidColorBrush WordBrush = Freeze(new SolidColorBrush(Color.FromArgb(90, 255, 255, 255)));
    private static readonly SolidColorBrush SelectedBrush = Freeze(new SolidColorBrush(Color.FromArgb(115, 0, 122, 255)));

    /// <summary>Textmodus: Bild leicht abdunkeln, erkannte Wörter hell hinterlegen, Auswahl blau.</summary>
    private void DrawTextOverlay(DrawingContext dc)
    {
        dc.DrawRectangle(DimBrush, null, new Rect(0, 0, _base.PixelWidth, _base.PixelHeight));
        if (_ocr == null) return;
        var selectedPen = new Pen(Blue, 1 / Zoom);
        foreach (var r in _ocr.AllWords)
        {
            var b = _ocr.Word(r)!.Box;
            var rect = new Rect(b.X - 2, b.Y - 1, b.W + 4, b.H + 2);
            if (_textSelection.Contains(r)) dc.DrawRoundedRectangle(SelectedBrush, selectedPen, rect, 3, 3);
            else dc.DrawRoundedRectangle(WordBrush, null, rect, 3, 3);
        }
        if (_textDragRect is { } d)
            dc.DrawRectangle(null, new Pen(Brushes.White, 1 / Zoom) { DashStyle = new DashStyle(new[] { 4.0, 3.0 }, 0) }, new Rect(d.X, d.Y, d.W, d.H));
    }

    // MARK: Textmodus

    public void BeginTextMode()
    {
        Deselect();
        _textMode = true;
        _textSelection = new();
        UpdateCursor();
        Focus();
        InvalidateVisual();
    }

    public void EndTextMode()
    {
        if (!_textMode) return;
        _textMode = false;
        _textSelection = new();
        _textDragRect = null;
        UpdateCursor();
        InvalidateVisual();
    }

    public void SelectAllText()
    {
        if (_ocr == null) return;
        _textSelection = _ocr.AllWords.ToHashSet();
        TextSelectionChanged?.Invoke();
        InvalidateVisual();
    }

    // MARK: Auswahl

    public void Deselect()
    {
        if (_selectedIndex < 0) return;
        _selectedIndex = -1;
        _movePreview = null;
        _moveOriginal = null;
        InvalidateVisual();
    }

    /// <summary>Nach Undo/Redo: Auswahl verwerfen, wenn der Index nicht mehr existiert.</summary>
    public void ValidateSelection()
    {
        if (_selectedIndex >= _store.Annotations.Count) Deselect();
        InvalidateVisual();
    }

    public void DeleteSelection()
    {
        if (_selectedIndex < 0) return;
        _store.RemoveAt(_selectedIndex);
        _selectedIndex = -1;
        _movePreview = null;
        _moveOriginal = null;
        Changed?.Invoke();
        InvalidateVisual();
    }

    /// <summary>Markierten Text oder Stempel um <paramref name="degrees"/> weiterdrehen (Taste R), auf 15°-Raster.</summary>
    public void RotateSelection(double degrees)
    {
        if (_selectedIndex < 0 || _selectedIndex >= _store.Annotations.Count
            || AnnotationGeometry.Rotation(_store.Annotations[_selectedIndex]) is not { } current)
        {
            System.Media.SystemSounds.Beep.Play();
            return;
        }
        double snapped = Math.Round(current / 15, MidpointRounding.AwayFromZero) * 15;
        double next = Math.Abs(snapped - current) < 0.5 ? snapped + degrees
            : (degrees > 0 ? Math.Ceiling(current / 15) * 15 : Math.Floor(current / 15) * 15);
        _store.Replace(_selectedIndex, AnnotationGeometry.WithRotation(_store.Annotations[_selectedIndex], next));
        Changed?.Invoke();
        InvalidateVisual();
    }

    private Pt Position(MouseEventArgs e)
    {
        var p = e.GetPosition(this);
        return new Pt(p.X / Zoom, p.Y / Zoom);
    }

    protected override void OnMouseLeftButtonDown(MouseButtonEventArgs e)
    {
        Focus();
        var p = Position(e);
        if (_textMode) { TextMouseDown(p, e); return; }
        switch (Tool)
        {
            case Tool.Select:
                if (_selectedIndex >= 0 && _selectedIndex < _store.Annotations.Count
                    && AnnotationGeometry.HandleHit(p, _store.Annotations[_selectedIndex], 8 / Zoom, MeasureText) is { } handle)
                {
                    _activeHandle = handle;
                    _moveOriginal = _store.Annotations[_selectedIndex];
                }
                else
                {
                    _selectedIndex = AnnotationGeometry.HitTest(p, _store.Annotations, SceneDrawer.CounterRadius, MeasureText);
                    _moveOriginal = _selectedIndex >= 0 ? _store.Annotations[_selectedIndex] : null;
                    _activeHandle = null;
                }
                _movePreview = null;
                _dragStart = p;
                CaptureMouse();
                break;
            case Tool.Text:
                TextRequested?.Invoke(p);
                return;
            case Tool.Counter:
                _store.Add(new Annotation.Counter(p, _store.NextCounter, Stroke.Color));
                Changed?.Invoke();
                break;
            case Tool.Stamp:
                if (Stamp is not { } stamp) { System.Media.SystemSounds.Beep.Play(); return; }
                _store.Add(new Annotation.Stamp(p, stamp.ResolvedText, stamp.Color));
                Changed?.Invoke();
                break;
            case Tool.Freehand:
                _dragStart = p;
                _pending = new Annotation.Freehand(new List<Pt> { p }, Stroke);
                CaptureMouse();
                break;
            default:
                _dragStart = p;
                _pending = Shape(p, p);
                CaptureMouse();
                break;
        }
        InvalidateVisual();
    }

    private void TextMouseDown(Pt p, MouseButtonEventArgs e)
    {
        if (_ocr == null) return;
        bool additive = Keyboard.Modifiers.HasFlag(ModifierKeys.Shift) || Keyboard.Modifiers.HasFlag(ModifierKeys.Control);
        _textSelectionBase = additive ? new HashSet<WordRef>(_textSelection) : new();
        var hit = _ocr.WordAt(p);
        _textSelection = new HashSet<WordRef>(_textSelectionBase);
        if (hit is { } r) _textSelection.UnionWith(e.ClickCount >= 2 ? _ocr.LineOf(r) : new HashSet<WordRef> { r });
        _dragStart = p;
        CaptureMouse();
        TextSelectionChanged?.Invoke();
        InvalidateVisual();
    }

    protected override void OnMouseMove(MouseEventArgs e)
    {
        if (_dragStart == null || e.LeftButton != MouseButtonState.Pressed) return;
        var p = Position(e);
        if (_textMode)
        {
            if (_ocr == null || _dragStart is not { } s) return;
            var r = Rc.FromPoints(s, p);
            _textDragRect = r;
            _textSelection = new HashSet<WordRef>(_textSelectionBase);
            _textSelection.UnionWith(_ocr.WordsIn(r));
            TextSelectionChanged?.Invoke();
            InvalidateVisual();
            return;
        }
        if (Tool == Tool.Select)
        {
            if (_moveOriginal == null || _dragStart is not { } start) return;
            double? step = Keyboard.Modifiers.HasFlag(ModifierKeys.Shift) ? 15 : null;
            _movePreview = _activeHandle is { } h
                ? AnnotationGeometry.Resize(_moveOriginal, h, p, MeasureText, step)
                : AnnotationGeometry.Translate(_moveOriginal, p.X - start.X, p.Y - start.Y);
            InvalidateVisual();
            return;
        }
        UpdatePending(p);
    }

    protected override void OnMouseLeftButtonUp(MouseButtonEventArgs e)
    {
        if (_dragStart == null) return;
        ReleaseMouseCapture();
        if (_textMode)
        {
            _textDragRect = null;
            _dragStart = null;
            InvalidateVisual();
            return;
        }
        if (Tool == Tool.Select)
        {
            if (_selectedIndex >= 0 && _movePreview != null)
            {
                _store.Replace(_selectedIndex, _movePreview);
                Changed?.Invoke();
            }
            _movePreview = null;
            _moveOriginal = null;
            _activeHandle = null;
            _dragStart = null;
            InvalidateVisual();
            return;
        }
        UpdatePending(Position(e));
        if (Tool == Tool.Crop)
        {
            if (_pending is Annotation.Rect cr && cr.Bounds.W >= 3 && cr.Bounds.H >= 3) CropRequested?.Invoke(cr.Bounds);
            _pending = null;
            _dragStart = null;
            InvalidateVisual();
            return;
        }
        if (_pending != null && IsMeaningful(_pending))
        {
            _store.Add(_pending);
            Changed?.Invoke();
        }
        _pending = null;
        _dragStart = null;
        InvalidateVisual();
    }

    private void UpdatePending(Pt p)
    {
        if (_dragStart is not { } start) return;
        if (_pending is Annotation.Freehand f)
        {
            var points = new List<Pt>(f.Points) { p };
            _pending = new Annotation.Freehand(points, f.Style);
        }
        else
        {
            _pending = Shape(start, p);
        }
        InvalidateVisual();
    }

    private Annotation? Shape(Pt a, Pt b) => Tool switch
    {
        Tool.Arrow => new Annotation.Arrow(a, b, Stroke),
        Tool.Line => new Annotation.Line(a, b, Stroke),
        Tool.Rect => new Annotation.Rect(Rc.FromPoints(a, b), Stroke),
        Tool.Blur => new Annotation.Blur(Rc.FromPoints(a, b)),
        Tool.FilledRect => new Annotation.FilledRect(Rc.FromPoints(a, b), Stroke.Color),
        Tool.Highlight => new Annotation.Highlight(Rc.FromPoints(a, b), Stroke.Color),
        Tool.Spotlight => new Annotation.Spotlight(Rc.FromPoints(a, b)),
        Tool.Crop => new Annotation.Rect(Rc.FromPoints(a, b), new StrokeStyle(new Rgb(255, 255, 255), 1)),
        _ => null,
    };

    private static bool IsMeaningful(Annotation a) => a switch
    {
        Annotation.Arrow x => Distance(x.From, x.To) >= 3,
        Annotation.Line x => Distance(x.From, x.To) >= 3,
        Annotation.Rect x => x.Bounds.W >= 3 && x.Bounds.H >= 3,
        Annotation.Blur x => x.Bounds.W >= 3 && x.Bounds.H >= 3,
        Annotation.Freehand x => x.Points.Count >= 2,
        Annotation.Highlight x => x.Bounds.W >= 3 && x.Bounds.H >= 3,
        Annotation.FilledRect x => x.Bounds.W >= 3 && x.Bounds.H >= 3,
        Annotation.Spotlight x => x.Bounds.W >= 3 && x.Bounds.H >= 3,
        _ => true,
    };

    private static double Distance(Pt a, Pt b) => Math.Sqrt((b.X - a.X) * (b.X - a.X) + (b.Y - a.Y) * (b.Y - a.Y));

    public void Refresh() => InvalidateVisual();
}
