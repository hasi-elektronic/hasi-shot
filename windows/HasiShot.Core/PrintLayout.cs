namespace HasiShot.Core;

public enum PrintOrientation { Auto, Portrait, Landscape }

public enum PrintScale
{
    /// <summary>1 Pixel = 1/96 Zoll, nur verkleinern, wenn das Bild nicht auf die Seite passt.</summary>
    Original,
    /// <summary>So groß wie möglich auf die Seite (auch vergrößern).</summary>
    FitPage,
}

/// <summary>
/// Wo das Bild auf dem Blatt landet — gemeinsam für Druckvorschau und Druck, damit beide gleich aussehen.
/// Alle Maße in WPF-Einheiten (1/96 Zoll).
/// </summary>
public static class PrintLayout
{
    /// <summary>Rand rundherum, etwa 7,4 mm — reicht für die nicht bedruckbare Kante der meisten Drucker.</summary>
    public const double DefaultMargin = 28;

    /// <summary>A4 hochkant in 1/96 Zoll, falls der Drucker keine Papiergröße meldet.</summary>
    public const double A4Width = 793.7, A4Height = 1122.5;

    public readonly record struct Result(bool Landscape, double PageWidth, double PageHeight, double X, double Y, double Width, double Height, double Scale);

    public static Result Compute(double imageWidth, double imageHeight, double paperWidth, double paperHeight,
        PrintOrientation orientation, PrintScale scale, double margin = DefaultMargin)
    {
        imageWidth = Math.Max(1, imageWidth);
        imageHeight = Math.Max(1, imageHeight);
        if (paperWidth <= 0 || paperHeight <= 0) (paperWidth, paperHeight) = (A4Width, A4Height);

        bool landscape = orientation switch
        {
            PrintOrientation.Landscape => true,
            PrintOrientation.Portrait => false,
            _ => imageWidth > imageHeight,
        };
        double shortSide = Math.Min(paperWidth, paperHeight), longSide = Math.Max(paperWidth, paperHeight);
        double pageW = landscape ? longSide : shortSide, pageH = landscape ? shortSide : longSide;

        double availW = Math.Max(1, pageW - 2 * margin), availH = Math.Max(1, pageH - 2 * margin);
        double factor = Math.Min(availW / imageWidth, availH / imageHeight);
        if (scale == PrintScale.Original) factor = Math.Min(factor, 1);

        double w = imageWidth * factor, h = imageHeight * factor;
        return new Result(landscape, pageW, pageH, (pageW - w) / 2, (pageH - h) / 2, w, h, factor);
    }
}
