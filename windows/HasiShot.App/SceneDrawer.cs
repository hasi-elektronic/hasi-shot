using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using HasiShot.Core;

namespace HasiShot.App;

/// <summary>Zeichnet Basisbild + Annotationen in einen DrawingContext. Koordinaten = Bildpixel, Ursprung oben links.</summary>
public sealed class SceneDrawer
{
    public const int BlurBlock = 16;
    public const double CounterRadius = 14;

    private static readonly Typeface Bold = new(new FontFamily("Segoe UI"), FontStyles.Normal, FontWeights.Bold, FontStretches.Normal);
    private readonly BitmapSource _base;
    private readonly Dictionary<Rc, BitmapSource> _blurCache = new();

    public SceneDrawer(BitmapSource baseImage)
    {
        _base = baseImage;
    }

    public void Draw(DrawingContext dc, IReadOnlyList<Annotation> annotations, Annotation? pending = null, string? watermark = null)
    {
        dc.DrawImage(_base, new Rect(0, 0, _base.PixelWidth, _base.PixelHeight));
        var all = pending == null ? annotations : annotations.Append(pending).ToList();
        foreach (var a in all) if (a is Annotation.Blur blur) DrawBlur(dc, blur);
        DrawSpotlights(dc, all.OfType<Annotation.Spotlight>().ToList(), _base.PixelWidth, _base.PixelHeight);
        foreach (var a in all) if (!a.IsBlur && !a.IsSpotlight) DrawOne(dc, a);
        if (!string.IsNullOrEmpty(watermark)) DrawWatermark(dc, watermark, _base.PixelWidth, _base.PixelHeight);
    }

    /// <summary>Unten rechts: weiße Schrift auf halbtransparentem dunklem Balken.</summary>
    public static void DrawWatermark(DrawingContext dc, string text, double width, double height)
    {
        var ft = new FormattedText(text, CultureInfo.InvariantCulture, FlowDirection.LeftToRight,
            new Typeface(new FontFamily("Segoe UI"), FontStyles.Normal, FontWeights.Medium, FontStretches.Normal), 14, Brushes.White, 1.0);
        const double pad = 7, margin = 12;
        var box = new Rect(width - ft.Width - pad * 2 - margin, height - ft.Height - pad * 2 - margin, ft.Width + pad * 2, ft.Height + pad * 2);
        dc.DrawRoundedRectangle(new SolidColorBrush(Color.FromArgb(140, 0, 0, 0)), null, box, 6, 6);
        dc.DrawText(ft, new Point(box.X + pad, box.Y + pad));
    }

    public const double SpotlightCornerRadius = 7;

    /// <summary>Alle Fokus-Rechtecke gemeinsam: abgedunkelt wird nur, was in keinem liegt.</summary>
    public static void DrawSpotlights(DrawingContext dc, IReadOnlyList<Annotation.Spotlight> spots, double width, double height)
    {
        var rects = spots.Where(s => s.Bounds.W >= 1 && s.Bounds.H >= 1)
            .Select(s => new Rect(s.Bounds.X, s.Bounds.Y, s.Bounds.W, s.Bounds.H)).ToList();
        if (rects.Count == 0) return;
        Geometry outside = new RectangleGeometry(new Rect(0, 0, width, height));
        foreach (var r in rects)
            outside = new CombinedGeometry(GeometryCombineMode.Exclude, outside, new RectangleGeometry(r, SpotlightCornerRadius, SpotlightCornerRadius));
        outside.Freeze();
        var dim = new SolidColorBrush(Color.FromArgb(140, 0, 0, 0)); dim.Freeze();
        dc.DrawGeometry(dim, null, outside);
        var border = new Pen(new SolidColorBrush(Color.FromArgb(230, 255, 255, 255)), 2); border.Freeze();
        foreach (var r in rects) dc.DrawRoundedRectangle(null, border, r, SpotlightCornerRadius, SpotlightCornerRadius);
    }

    private void DrawBlur(DrawingContext dc, Annotation.Blur blur)
    {
        var r = blur.Bounds;
        int x = (int)Math.Round(r.X), y = (int)Math.Round(r.Y), w = (int)Math.Round(r.W), h = (int)Math.Round(r.H);
        x = Math.Clamp(x, 0, Math.Max(0, _base.PixelWidth - 1));
        y = Math.Clamp(y, 0, Math.Max(0, _base.PixelHeight - 1));
        w = Math.Clamp(w, 0, _base.PixelWidth - x);
        h = Math.Clamp(h, 0, _base.PixelHeight - y);
        if (w < 1 || h < 1) return;
        var key = new Rc(x, y, w, h);
        if (!_blurCache.TryGetValue(key, out var pixelated))
        {
            pixelated = Pixelate(_base, new Int32Rect(x, y, w, h));
            _blurCache[key] = pixelated;
        }
        dc.DrawImage(pixelated, new Rect(x, y, w, h));
    }

    public static BitmapSource Pixelate(BitmapSource source, Int32Rect rect)
    {
        var crop = new FormatConvertedBitmap(new CroppedBitmap(source, rect), PixelFormats.Bgra32, null, 0);
        int w = rect.Width, h = rect.Height, stride = w * 4;
        var px = new byte[stride * h];
        crop.CopyPixels(px, stride, 0);
        for (int by = 0; by < h; by += BlurBlock)
        {
            for (int bx = 0; bx < w; bx += BlurBlock)
            {
                int bw = Math.Min(BlurBlock, w - bx), bh = Math.Min(BlurBlock, h - by);
                long sumB = 0, sumG = 0, sumR = 0;
                int n = bw * bh;
                for (int yy = by; yy < by + bh; yy++)
                {
                    for (int xx = bx; xx < bx + bw; xx++)
                    {
                        int i = yy * stride + xx * 4;
                        sumB += px[i]; sumG += px[i + 1]; sumR += px[i + 2];
                    }
                }
                byte b = (byte)(sumB / n), g = (byte)(sumG / n), rr = (byte)(sumR / n);
                for (int yy = by; yy < by + bh; yy++)
                {
                    for (int xx = bx; xx < bx + bw; xx++)
                    {
                        int i = yy * stride + xx * 4;
                        px[i] = b; px[i + 1] = g; px[i + 2] = rr; px[i + 3] = 255;
                    }
                }
            }
        }
        var result = BitmapSource.Create(w, h, 96, 96, PixelFormats.Bgra32, null, px, stride);
        result.Freeze();
        return result;
    }

    private static Pen MakePen(StrokeStyle style) => new(Palette.Brush(style.Color), style.LineWidth)
    {
        StartLineCap = PenLineCap.Round,
        EndLineCap = PenLineCap.Round,
        LineJoin = PenLineJoin.Round,
    };

    private static Point P(Pt p) => new(p.X, p.Y);

    public static void DrawOne(DrawingContext dc, Annotation annotation)
    {
        switch (annotation)
        {
            case Annotation.Arrow a:
                DrawArrow(dc, a);
                break;
            case Annotation.Rect r:
                dc.DrawRectangle(null, MakePen(r.Style), new Rect(r.Bounds.X, r.Bounds.Y, r.Bounds.W, r.Bounds.H));
                break;
            case Annotation.Line l:
                dc.DrawLine(MakePen(l.Style), P(l.From), P(l.To));
                break;
            case Annotation.Freehand f when f.Points.Count > 0:
            {
                var geometry = new StreamGeometry();
                using (var ctx = geometry.Open())
                {
                    ctx.BeginFigure(P(f.Points[0]), false, false);
                    ctx.PolyLineTo(f.Points.Skip(1).Select(P).ToList(), true, true);
                }
                geometry.Freeze();
                dc.DrawGeometry(null, MakePen(f.Style), geometry);
                break;
            }
            case Annotation.Text t:
            {
                var text = new FormattedText(t.Value, CultureInfo.InvariantCulture, FlowDirection.LeftToRight, Bold, t.FontSize, Brushes.Black, 1.0);
                var geometry = text.BuildGeometry(P(t.Origin));
                var fill = Palette.Brush(t.Color);
                // Um die Mitte drehen — dieselbe Mitte, die der Treffertest benutzt.
                bool rotated = t.Rotation != 0;
                if (rotated) dc.PushTransform(new RotateTransform(t.Rotation, t.Origin.X + text.Width / 2, t.Origin.Y + text.Height / 2));
                dc.DrawGeometry(fill, new Pen(Brushes.White, 2.5) { LineJoin = PenLineJoin.Round }, geometry);
                dc.DrawGeometry(fill, null, geometry);
                if (rotated) dc.Pop();
                break;
            }
            case Annotation.FilledRect fr:
                dc.DrawRectangle(Palette.Brush(fr.Color), null, new Rect(fr.Bounds.X, fr.Bounds.Y, fr.Bounds.W, fr.Bounds.H));
                break;
            case Annotation.Highlight hl:
            {
                var c = Palette.ToColor(hl.Color);
                var brush = new SolidColorBrush(Color.FromArgb(102, c.R, c.G, c.B));
                brush.Freeze();
                dc.DrawRoundedRectangle(brush, null, new Rect(hl.Bounds.X, hl.Bounds.Y, hl.Bounds.W, hl.Bounds.H), 5, 5);
                break;
            }
            case Annotation.Stamp s:
                DrawStamp(dc, s);
                break;
            case Annotation.Counter c:
            {
                var center = P(c.Center);
                dc.DrawEllipse(Palette.Brush(c.Color), new Pen(Brushes.White, 1.5), center, CounterRadius, CounterRadius);
                var text = new FormattedText(c.Number.ToString(CultureInfo.InvariantCulture), CultureInfo.InvariantCulture,
                    FlowDirection.LeftToRight, Bold, 14, Brushes.White, 1.0);
                dc.DrawText(text, new Point(center.X - text.Width / 2, center.Y - text.Height / 2));
                break;
            }
        }
    }

    public static readonly Typeface StampTypeface = new(new FontFamily("Segoe UI"), FontStyles.Normal, FontWeights.Black, FontStretches.Normal);

    public static (double W, double H) MeasureStamp(string text)
    {
        var ft = new FormattedText(text, CultureInfo.InvariantCulture, FlowDirection.LeftToRight, StampTypeface, StampMetrics.FontSize, Brushes.Black, 1.0);
        return (ft.Width, ft.Height);
    }

    /// <summary>Gummistempel: Rahmen mit runden Ecken und fetter Text, leicht gedreht, etwas durchscheinend.</summary>
    private static void DrawStamp(DrawingContext dc, Annotation.Stamp s)
    {
        var c = Palette.ToColor(s.Color);
        var ink = new SolidColorBrush(Color.FromArgb(217, c.R, c.G, c.B)); ink.Freeze();
        var paper = new SolidColorBrush(Color.FromArgb(90, 255, 255, 255)); paper.Freeze();
        var ft = new FormattedText(s.Value, CultureInfo.InvariantCulture, FlowDirection.LeftToRight, StampTypeface, StampMetrics.FontSize, ink, 1.0);
        var frame = StampMetrics.Frame(new Pt(0, 0), ft.Width, ft.Height);
        dc.PushTransform(new TranslateTransform(s.Center.X, s.Center.Y));
        dc.PushTransform(new RotateTransform(s.Rotation));
        dc.DrawRoundedRectangle(paper, new Pen(ink, StampMetrics.LineWidth), new Rect(frame.X, frame.Y, frame.W, frame.H), StampMetrics.CornerRadius, StampMetrics.CornerRadius);
        dc.DrawText(ft, new Point(-ft.Width / 2, -ft.Height / 2));
        dc.Pop();
        dc.Pop();
    }

    private static void DrawArrow(DrawingContext dc, Annotation.Arrow a)
    {
        double dx = a.To.X - a.From.X, dy = a.To.Y - a.From.Y;
        double length = Math.Sqrt(dx * dx + dy * dy);
        if (length <= 0.5) return;
        double angle = Math.Atan2(dy, dx);
        double headLength = Math.Max(12, a.Style.LineWidth * 4);
        double headWidth = Math.Max(8, a.Style.LineWidth * 3);
        var shaftEnd = new Point(a.To.X - Math.Cos(angle) * headLength * 0.8, a.To.Y - Math.Sin(angle) * headLength * 0.8);
        dc.DrawLine(MakePen(a.Style), P(a.From), shaftEnd);
        var basePoint = new Point(a.To.X - Math.Cos(angle) * headLength, a.To.Y - Math.Sin(angle) * headLength);
        var perp = new Vector(-Math.Sin(angle) * headWidth, Math.Cos(angle) * headWidth);
        var head = new StreamGeometry();
        using (var ctx = head.Open())
        {
            ctx.BeginFigure(P(a.To), true, true);
            ctx.LineTo(basePoint + perp, false, false);
            ctx.LineTo(basePoint - perp, false, false);
        }
        head.Freeze();
        dc.DrawGeometry(Palette.Brush(a.Style.Color), null, head);
    }
}
