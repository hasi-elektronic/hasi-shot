namespace HasiShot.Core;

/// <summary>Punkt im Bildkoordinatensystem (Pixel, Ursprung oben links).</summary>
public readonly record struct Pt(double X, double Y);

/// <summary>Rechteck im Bildkoordinatensystem.</summary>
public readonly record struct Rc(double X, double Y, double W, double H)
{
    public static Rc FromPoints(Pt a, Pt b) =>
        new(Math.Min(a.X, b.X), Math.Min(a.Y, b.Y), Math.Abs(b.X - a.X), Math.Abs(b.Y - a.Y));
}

public readonly record struct Rgb(byte R, byte G, byte B);

public sealed record StrokeStyle(Rgb Color, double LineWidth);

/// <summary>Maße des Stempels — gemeinsam für Zeichnen und Treffertest (Bildpixel).</summary>
public static class StampMetrics
{
    public const double FontSize = 24;
    public const double PaddingX = 16;
    public const double PaddingY = 7;
    public const double LineWidth = 3.5;
    public const double CornerRadius = 7;
    /// <summary>Leicht schief, wie von Hand gestempelt.</summary>
    public const double AngleDegrees = -8;

    /// <summary>Rahmen um den Text (ungedreht, um das Zentrum).</summary>
    public static Rc Frame(Pt center, double textW, double textH)
    {
        double w = textW + PaddingX * 2, h = textH + PaddingY * 2;
        return new Rc(center.X - w / 2, center.Y - h / 2, w, h);
    }

    /// <summary>Achsenparalleles Rechteck um den gedrehten Rahmen.</summary>
    public static Rc BoundingBox(Pt center, double textW, double textH, double angle = AngleDegrees)
    {
        var f = Frame(center, textW, textH);
        double a = angle * Math.PI / 180;
        double w = Math.Abs(f.W * Math.Cos(a)) + Math.Abs(f.H * Math.Sin(a));
        double h = Math.Abs(f.W * Math.Sin(a)) + Math.Abs(f.H * Math.Cos(a));
        return new Rc(center.X - w / 2, center.Y - h / 2, w, h);
    }
}

public abstract record Annotation
{
    public sealed record Arrow(Pt From, Pt To, StrokeStyle Style) : Annotation;
    public sealed record Rect(Rc Bounds, StrokeStyle Style) : Annotation;
    public sealed record Line(Pt From, Pt To, StrokeStyle Style) : Annotation;
    public sealed record Freehand(IReadOnlyList<Pt> Points, StrokeStyle Style) : Annotation
    {
        public bool Equals(Freehand? other) => other is not null && Style == other.Style && Points.SequenceEqual(other.Points);
        public override int GetHashCode() => HashCode.Combine(Style, Points.Count);
    }
    /// <summary><c>Rotation</c> in Grad um die Mitte des Textes (positiv = im Uhrzeigersinn).</summary>
    public sealed record Text(Pt Origin, string Value, Rgb Color, double FontSize, double Rotation = 0) : Annotation;
    public sealed record Blur(Rc Bounds) : Annotation;
    public sealed record Counter(Pt Center, int Number, Rgb Color) : Annotation;
    public sealed record FilledRect(Rc Bounds, Rgb Color) : Annotation;
    /// <summary>Marker: halbtransparentes Rechteck mit runden Ecken — wie mit dem Textmarker gezogen, nur gerade.</summary>
    public sealed record Highlight(Rc Bounds, Rgb Color) : Annotation;

    /// <summary>Stempel: Text in Rahmen, leicht gedreht. <c>Value</c> ist fertig (ggf. mit Datum).
    /// Neue Stempel starten schief (<see cref="StampMetrics.AngleDegrees"/>).</summary>
    public sealed record Stamp(Pt Center, string Value, Rgb Color, double Rotation = StampMetrics.AngleDegrees) : Annotation;

    /// <summary>Fokus: alles außerhalb aller Fokus-Rechtecke wird abgedunkelt — für Anleitungen.</summary>
    public sealed record Spotlight(Rc Bounds) : Annotation;

    public bool IsBlur => this is Blur;
    public bool IsCounter => this is Counter;
    public bool IsSpotlight => this is Spotlight;
}
