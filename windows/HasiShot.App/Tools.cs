using System.Windows.Media;
using HasiShot.Core;

namespace HasiShot.App;

public enum Tool
{
    Select = 0,
    Arrow = 1,
    Rect,
    Line,
    Freehand,
    Text,
    Blur,
    Counter,
    FilledRect,
    Highlight,
    Crop,
    Stamp,
    Spotlight,
}

public static class Tools
{
    public static readonly (Tool Tool, string Label, string Tip)[] All =
    {
        (Tool.Select, "⬉ Auswahl", "Auswählen, verschieben, löschen (0)"),
        (Tool.Arrow, "➚ Pfeil", "Pfeil (1)"),
        (Tool.Rect, "▭ Rechteck", "Rechteck (2)"),
        (Tool.Line, "╱ Linie", "Linie (3)"),
        (Tool.Freehand, "✎ Frei", "Freihand (4)"),
        (Tool.Text, "T Text", "Text (5)"),
        (Tool.Blur, "▦ Unkenntlich", "Unkenntlich machen (6)"),
        (Tool.Counter, "① Nummer", "Nummer (7)"),
        (Tool.FilledRect, "■ Abdecken", "Gefülltes Rechteck – abdecken (8)"),
        (Tool.Highlight, "▬ Marker", "Marker (9)"),
        (Tool.Crop, "⌗ Zuschneiden", "Zuschneiden (C)"),
        (Tool.Stamp, "◉ Stempel", "Stempel (S) – Auswahl in der Liste daneben"),
        (Tool.Spotlight, "◎ Fokus", "Fokus (F) – alles außerhalb abdunkeln"),
    };
}

public static class Palette
{
    public static readonly (string Name, Rgb Color)[] Colors =
    {
        ("Rot", new Rgb(237, 28, 36)),
        ("Gelb", new Rgb(255, 214, 0)),
        ("Grün", new Rgb(51, 199, 89)),
        ("Blau", new Rgb(59, 186, 223)),
        ("Weiß", new Rgb(255, 255, 255)),
        ("Schwarz", new Rgb(0, 0, 0)),
    };

    public static readonly double[] LineWidths = { 2, 4, 6 };
    public const double FontSize = 18;

    public static Color ToColor(Rgb c) => Color.FromRgb(c.R, c.G, c.B);

    public static SolidColorBrush Brush(Rgb c)
    {
        var brush = new SolidColorBrush(ToColor(c));
        brush.Freeze();
        return brush;
    }
}
