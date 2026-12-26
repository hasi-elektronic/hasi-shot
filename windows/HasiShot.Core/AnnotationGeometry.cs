namespace HasiShot.Core;

/// <summary>Bounding-Box, Treffertest und Verschieben – ohne UI. Textmaße liefert die UI-Schicht.</summary>
public static class AnnotationGeometry
{
    public delegate (double W, double H) TextMeasurer(string text, double fontSize);

    public enum Handle { TopLeft, Top, TopRight, Right, BottomRight, Bottom, BottomLeft, Left, Start, End, Rotate }

    /// <summary>Abstand des Drehgriffs über der Oberkante (Bildpixel).</summary>
    public const double RotateHandleDistance = 28;

    public static Rc BoundingBox(Annotation annotation, double counterRadius, TextMeasurer textSize)
    {
        switch (annotation)
        {
            case Annotation.Arrow a: return Rc.FromPoints(a.From, a.To);
            case Annotation.Line l: return Rc.FromPoints(l.From, l.To);
            case Annotation.Rect r: return r.Bounds;
            case Annotation.Blur b: return b.Bounds;
            case Annotation.FilledRect fr: return fr.Bounds;
            case Annotation.Highlight hl: return hl.Bounds;
            case Annotation.Spotlight sp: return sp.Bounds;
            case Annotation.Freehand f: return PointsBox(f.Points);
            case Annotation.Text or Annotation.Stamp:
                return Outline(annotation, textSize) is { } corners ? PointsBox(corners) : new Rc(0, 0, 0, 0);
            case Annotation.Counter c:
                return new Rc(c.Center.X - counterRadius, c.Center.Y - counterRadius, counterRadius * 2, counterRadius * 2);
            default:
                return new Rc(0, 0, 0, 0);
        }
    }

    /// <summary>Index der obersten Annotation unter dem Punkt, sonst -1.</summary>
    public static int HitTest(Pt point, IReadOnlyList<Annotation> annotations, double counterRadius, TextMeasurer textSize)
    {
        for (int i = annotations.Count - 1; i >= 0; i--)
            if (Hits(point, annotations[i], counterRadius, textSize)) return i;
        return -1;
    }

    internal static bool Hits(Pt p, Annotation annotation, double counterRadius, TextMeasurer textSize)
    {
        switch (annotation)
        {
            case Annotation.Arrow a: return SegmentDistance(p, a.From, a.To) <= Math.Max(8, a.Style.LineWidth + 4);
            case Annotation.Line l: return SegmentDistance(p, l.From, l.To) <= Math.Max(8, l.Style.LineWidth + 4);
            case Annotation.Freehand f:
            {
                if (f.Points.Count < 2) return false;
                double tolerance = Math.Max(8, f.Style.LineWidth + 4);
                for (int i = 1; i < f.Points.Count; i++)
                    if (SegmentDistance(p, f.Points[i - 1], f.Points[i]) <= tolerance) return true;
                return false;
            }
            case Annotation.Counter c:
            {
                double dx = p.X - c.Center.X, dy = p.Y - c.Center.Y;
                return Math.Sqrt(dx * dx + dy * dy) <= counterRadius + 4;
            }
            case Annotation.Spotlight sp:
                // Nur der Rand: Klicks ins Innere sollen die Markierungen darin treffen.
                return Inside(p, Grow(sp.Bounds, 6)) && !Inside(p, Grow(sp.Bounds, -6));
            case Annotation.Text or Annotation.Stamp:
            {
                if (LocalFrame(annotation, textSize) is not { } frame) return false;
                var local = RotatePoint(p, frame.Center, -(Rotation(annotation) ?? 0));
                return Inside(local, Grow(frame.Rect, 6));
            }
            default:
                return Inside(p, Grow(BoundingBox(annotation, counterRadius, textSize), 6));
        }
    }

    public static Annotation Translate(Annotation annotation, double dx, double dy)
    {
        Pt Mv(Pt p) => new(p.X + dx, p.Y + dy);
        Rc MvR(Rc r) => new(r.X + dx, r.Y + dy, r.W, r.H);
        return annotation switch
        {
            Annotation.Arrow a => new Annotation.Arrow(Mv(a.From), Mv(a.To), a.Style),
            Annotation.Line l => new Annotation.Line(Mv(l.From), Mv(l.To), l.Style),
            Annotation.Rect r => new Annotation.Rect(MvR(r.Bounds), r.Style),
            Annotation.Blur b => new Annotation.Blur(MvR(b.Bounds)),
            Annotation.Freehand f => new Annotation.Freehand(f.Points.Select(Mv).ToList(), f.Style),
            Annotation.Text t => t with { Origin = Mv(t.Origin) },
            Annotation.Counter c => new Annotation.Counter(Mv(c.Center), c.Number, c.Color),
            Annotation.FilledRect fr => new Annotation.FilledRect(MvR(fr.Bounds), fr.Color),
            Annotation.Highlight hl => new Annotation.Highlight(MvR(hl.Bounds), hl.Color),
            Annotation.Stamp s => s with { Center = Mv(s.Center) },
            Annotation.Spotlight sp => new Annotation.Spotlight(MvR(sp.Bounds)),
            _ => annotation,
        };
    }

    // MARK: Drehen (Text und Stempel)

    /// <summary>Drehwinkel in Grad, null für Typen ohne Drehung.</summary>
    public static double? Rotation(Annotation annotation) => annotation switch
    {
        Annotation.Text t => t.Rotation,
        Annotation.Stamp s => s.Rotation,
        _ => null,
    };

    /// <summary>Gleiche Annotation mit neuem Winkel (normalisiert auf −180…180).</summary>
    public static Annotation WithRotation(Annotation annotation, double degrees) => annotation switch
    {
        Annotation.Text t => t with { Rotation = Normalized(degrees) },
        Annotation.Stamp s => s with { Rotation = Normalized(degrees) },
        _ => annotation,
    };

    /// <summary>Ungedrehter Rahmen und Drehmittelpunkt.</summary>
    public static (Rc Rect, Pt Center)? LocalFrame(Annotation annotation, TextMeasurer textSize)
    {
        switch (annotation)
        {
            case Annotation.Text t:
            {
                var (w, h) = textSize(t.Value, t.FontSize);
                return (new Rc(t.Origin.X, t.Origin.Y, w, h), new Pt(t.Origin.X + w / 2, t.Origin.Y + h / 2));
            }
            case Annotation.Stamp s:
            {
                var (w, h) = textSize(s.Value, StampMetrics.FontSize);
                return (StampMetrics.Frame(s.Center, w, h), s.Center);
            }
            default:
                return null;
        }
    }

    /// <summary>Die vier Ecken des gedrehten Rahmens (oben links, oben rechts, unten rechts, unten links).</summary>
    public static IReadOnlyList<Pt>? Outline(Annotation annotation, TextMeasurer textSize)
    {
        if (LocalFrame(annotation, textSize) is not { } frame || Rotation(annotation) is not { } angle) return null;
        var r = frame.Rect;
        return new[] { new Pt(r.X, r.Y), new Pt(r.X + r.W, r.Y), new Pt(r.X + r.W, r.Y + r.H), new Pt(r.X, r.Y + r.H) }
            .Select(p => RotatePoint(p, frame.Center, angle)).ToList();
    }

    /// <summary>
    /// Winkel, unter dem der Drehgriff zum Punkt zeigt. 0° = Griff genau über der Mitte.
    /// <paramref name="step"/>: auf Vielfache einrasten (z. B. 15 mit Shift); ohne nur nahe 0/90/180/270.
    /// </summary>
    public static double Angle(Pt center, Pt p, double? step = null)
    {
        double dx = p.X - center.X, dy = p.Y - center.Y;
        if (Math.Sqrt(dx * dx + dy * dy) <= 0.5) return 0;
        double degrees = Math.Atan2(dx, -dy) * 180 / Math.PI;
        if (step is > 0)
        {
            degrees = Math.Round(degrees / step.Value, MidpointRounding.AwayFromZero) * step.Value;
        }
        else
        {
            double nearest = Math.Round(degrees / 90, MidpointRounding.AwayFromZero) * 90;
            if (Math.Abs(degrees - nearest) <= 4) degrees = nearest;
        }
        return Normalized(degrees);
    }

    public static double Normalized(double degrees)
    {
        double d = degrees % 360;
        if (d > 180) d -= 360;
        if (d <= -180) d += 360;
        return Math.Abs(d) < 1e-9 ? 0 : d;
    }

    public static Pt RotatePoint(Pt p, Pt c, double degrees)
    {
        double a = degrees * Math.PI / 180, x = p.X - c.X, y = p.Y - c.Y;
        return new Pt(c.X + x * Math.Cos(a) - y * Math.Sin(a), c.Y + x * Math.Sin(a) + y * Math.Cos(a));
    }

    // MARK: Griffe

    /// <summary>
    /// Griffpositionen: 8 für Rechteck-Typen, 2 für Pfeil/Linie, der Drehgriff für Text und Stempel
    /// (nur mit <paramref name="textSize"/>, weil seine Lage von der Textgröße abhängt), sonst keine.
    /// </summary>
    public static IReadOnlyList<(Handle Handle, Pt Point)> Handles(Annotation annotation, TextMeasurer? textSize = null)
    {
        static List<(Handle, Pt)> ForRect(Rc r) => new()
        {
            (Handle.TopLeft, new Pt(r.X, r.Y)), (Handle.Top, new Pt(r.X + r.W / 2, r.Y)), (Handle.TopRight, new Pt(r.X + r.W, r.Y)),
            (Handle.Right, new Pt(r.X + r.W, r.Y + r.H / 2)), (Handle.BottomRight, new Pt(r.X + r.W, r.Y + r.H)), (Handle.Bottom, new Pt(r.X + r.W / 2, r.Y + r.H)),
            (Handle.BottomLeft, new Pt(r.X, r.Y + r.H)), (Handle.Left, new Pt(r.X, r.Y + r.H / 2)),
        };
        switch (annotation)
        {
            case Annotation.Rect r: return ForRect(r.Bounds);
            case Annotation.Blur b: return ForRect(b.Bounds);
            case Annotation.FilledRect f: return ForRect(f.Bounds);
            case Annotation.Highlight hl: return ForRect(hl.Bounds);
            case Annotation.Spotlight sp: return ForRect(sp.Bounds);
            case Annotation.Arrow a: return new List<(Handle, Pt)> { (Handle.Start, a.From), (Handle.End, a.To) };
            case Annotation.Line l: return new List<(Handle, Pt)> { (Handle.Start, l.From), (Handle.End, l.To) };
            case Annotation.Text or Annotation.Stamp when textSize != null:
            {
                if (LocalFrame(annotation, textSize) is not { } frame || Rotation(annotation) is not { } angle) return new List<(Handle, Pt)>();
                var top = new Pt(frame.Center.X, frame.Rect.Y - RotateHandleDistance);
                return new List<(Handle, Pt)> { (Handle.Rotate, RotatePoint(top, frame.Center, angle)) };
            }
            default: return new List<(Handle, Pt)>();
        }
    }

    public static Handle? HandleHit(Pt p, Annotation annotation, double tolerance, TextMeasurer? textSize = null)
    {
        foreach (var (handle, point) in Handles(annotation, textSize))
        {
            double dx = p.X - point.X, dy = p.Y - point.Y;
            if (Math.Sqrt(dx * dx + dy * dy) <= tolerance) return handle;
        }
        return null;
    }

    /// <summary>Griff ziehen. Für <see cref="Handle.Rotate"/> zählt die Lage des Punkts zur Mitte (Raster siehe <see cref="Angle"/>).</summary>
    public static Annotation Resize(Annotation annotation, Handle handle, Pt p, TextMeasurer? textSize = null, double? step = null)
    {
        if (handle == Handle.Rotate)
        {
            if (textSize == null || LocalFrame(annotation, textSize) is not { } frame) return annotation;
            return WithRotation(annotation, Angle(frame.Center, p, step));
        }
        Rc NewRect(Rc r)
        {
            double minX = r.X, minY = r.Y, maxX = r.X + r.W, maxY = r.Y + r.H;
            switch (handle)
            {
                case Handle.TopLeft: minX = p.X; minY = p.Y; break;
                case Handle.Top: minY = p.Y; break;
                case Handle.TopRight: maxX = p.X; minY = p.Y; break;
                case Handle.Right: maxX = p.X; break;
                case Handle.BottomRight: maxX = p.X; maxY = p.Y; break;
                case Handle.Bottom: maxY = p.Y; break;
                case Handle.BottomLeft: minX = p.X; maxY = p.Y; break;
                case Handle.Left: minX = p.X; break;
            }
            return Rc.FromPoints(new Pt(minX, minY), new Pt(maxX, maxY));
        }
        return annotation switch
        {
            Annotation.Rect r => new Annotation.Rect(NewRect(r.Bounds), r.Style),
            Annotation.Blur b => new Annotation.Blur(NewRect(b.Bounds)),
            Annotation.FilledRect f => new Annotation.FilledRect(NewRect(f.Bounds), f.Color),
            Annotation.Highlight hl => new Annotation.Highlight(NewRect(hl.Bounds), hl.Color),
            Annotation.Spotlight sp => new Annotation.Spotlight(NewRect(sp.Bounds)),
            Annotation.Arrow a when handle == Handle.Start => new Annotation.Arrow(p, a.To, a.Style),
            Annotation.Arrow a when handle == Handle.End => new Annotation.Arrow(a.From, p, a.Style),
            Annotation.Line l when handle == Handle.Start => new Annotation.Line(p, l.To, l.Style),
            Annotation.Line l when handle == Handle.End => new Annotation.Line(l.From, p, l.Style),
            _ => annotation,
        };
    }

    private static bool Inside(Pt p, Rc r) => p.X >= r.X && p.X <= r.X + r.W && p.Y >= r.Y && p.Y <= r.Y + r.H;

    private static Rc Grow(Rc r, double by) => new(r.X - by, r.Y - by, r.W + by * 2, r.H + by * 2);

    private static Rc PointsBox(IReadOnlyList<Pt> points)
    {
        if (points.Count == 0) return new Rc(0, 0, 0, 0);
        double minX = points[0].X, minY = points[0].Y, maxX = minX, maxY = minY;
        foreach (var p in points) { minX = Math.Min(minX, p.X); minY = Math.Min(minY, p.Y); maxX = Math.Max(maxX, p.X); maxY = Math.Max(maxY, p.Y); }
        return new Rc(minX, minY, maxX - minX, maxY - minY);
    }

    public static double SegmentDistance(Pt p, Pt a, Pt b)
    {
        double dx = b.X - a.X, dy = b.Y - a.Y;
        double lengthSquared = dx * dx + dy * dy;
        if (lengthSquared == 0) return Math.Sqrt((p.X - a.X) * (p.X - a.X) + (p.Y - a.Y) * (p.Y - a.Y));
        double t = Math.Clamp(((p.X - a.X) * dx + (p.Y - a.Y) * dy) / lengthSquared, 0, 1);
        double px = a.X + t * dx, py = a.Y + t * dy;
        return Math.Sqrt((p.X - px) * (p.X - px) + (p.Y - py) * (p.Y - py));
    }
}
