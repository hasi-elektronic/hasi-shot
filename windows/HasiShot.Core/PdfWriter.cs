using System.Globalization;
using System.Text;

namespace HasiShot.Core;

/// <summary>Minimaler PDF-Writer für die Anleitung: A4, Helvetica (WinAnsi), JPEG-Bilder. Keine Abhängigkeiten.</summary>
public static class PdfWriter
{
    public sealed record Image(byte[] Jpeg, int Width, int Height);
    public sealed record Step(string Caption, Image Image);
    public sealed record Document(string Title, string Subtitle, string Footer, Image? Logo, IReadOnlyList<Step> Steps);

    private const double PageWidth = 595, PageHeight = 842, Margin = 40, MaxImageHeight = 420, BottomLimit = 60;
    private static double ContentWidth => PageWidth - 2 * Margin;

    private sealed class Page
    {
        public StringBuilder Content { get; } = new();
        public SortedDictionary<int, int> Images { get; } = new();
    }

    public static byte[] Render(Document doc)
    {
        var objects = new List<byte[]>();
        int Add(string s) { objects.Add(Latin1(s)); return objects.Count; }
        int AddBytes(byte[] b) { objects.Add(b); return objects.Count; }

        Add("<< /Type /Catalog /Pages 2 0 R >>");
        int pagesPlaceholder = Add("");
        int fontRegular = Add("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>");
        int fontBold = Add("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>");

        int AddImage(Image image)
        {
            var head = Latin1($"<< /Type /XObject /Subtype /Image /Width {image.Width} /Height {image.Height} /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length {image.Jpeg.Length} >>\nstream\n");
            var tail = Latin1("\nendstream");
            var data = new byte[head.Length + image.Jpeg.Length + tail.Length];
            head.CopyTo(data, 0); image.Jpeg.CopyTo(data, head.Length); tail.CopyTo(data, head.Length + image.Jpeg.Length);
            return AddBytes(data);
        }
        int? logoObject = doc.Logo == null ? null : AddImage(doc.Logo);
        var stepObjects = doc.Steps.Select(s => AddImage(s.Image)).ToList();

        var pages = new List<Page> { new() };
        double y = PageHeight - Margin;
        int imageCounter = 0;

        void Text(string s, double x, double ty, double size, bool bold = false, bool gray = false)
        {
            var color = gray ? "0.45 0.45 0.45 rg " : "0 0 0 rg ";
            pages[^1].Content.Append($"BT {color}/{(bold ? "F2" : "F1")} {F(size)} Tf {F(x)} {F(ty)} Td ({Escape(s)}) Tj ET\n");
        }
        void DrawImage(int obj, double x, double iy, double w, double h)
        {
            imageCounter++;
            pages[^1].Images[imageCounter] = obj;
            pages[^1].Content.Append($"q {F(w)} 0 0 {F(h)} {F(x)} {F(iy)} cm /Im{imageCounter} Do Q\n");
        }
        void Line(double ly) => pages[^1].Content.Append($"0.75 0.75 0.75 RG 0.5 w {F(Margin)} {F(ly)} m {F(PageWidth - Margin)} {F(ly)} l S\n");
        void NewPage() { pages.Add(new Page()); y = PageHeight - Margin; }

        double titleX = Margin;
        if (logoObject is { } lo && doc.Logo != null)
        {
            const double side = 36;
            double h = side * doc.Logo.Height / Math.Max(1, doc.Logo.Width);
            DrawImage(lo, Margin, y - h, side, h);
            titleX = Margin + side + 12;
        }
        Text(string.IsNullOrWhiteSpace(doc.Title) ? "Anleitung" : doc.Title, titleX, y - 22, 20, bold: true);
        Text(doc.Subtitle, titleX, y - 38, 10, gray: true);
        y -= 52;
        Line(y);
        y -= 18;

        for (int i = 0; i < doc.Steps.Count; i++)
        {
            var step = doc.Steps[i];
            var captionLines = Wrap(step.Caption, 11, ContentWidth);
            double imageW = ContentWidth;
            double imageH = imageW * step.Image.Height / Math.Max(1, step.Image.Width);
            if (imageH > MaxImageHeight) { imageH = MaxImageHeight; imageW = imageH * step.Image.Width / Math.Max(1, step.Image.Height); }
            double textHeight = 16 + captionLines.Count * 14 + 8;
            double available = y - textHeight - 22 - BottomLimit;
            if (y - (textHeight + imageH + 22) < BottomLimit)
            {
                if (available >= 220) { imageW = imageW * available / imageH; imageH = available; } // Bild verkleinern statt halbe Seite leer lassen
                else if (y < PageHeight - Margin - 1) NewPage();
            }
            Text($"Schritt {i + 1}", Margin, y - 12, 12, bold: true);
            y -= 16;
            foreach (var line in captionLines) { Text(line, Margin, y - 11, 11); y -= 14; }
            y -= 8;
            DrawImage(stepObjects[i], Margin, y - imageH, imageW, imageH);
            y -= imageH + 22;
        }

        int total = pages.Count;
        var pageObjects = new List<int>();
        for (int i = 0; i < pages.Count; i++)
        {
            var page = pages[i];
            var trimmedFooter = (doc.Footer ?? "").Trim();
            if (trimmedFooter.Length > 0)
                page.Content.Append($"BT 0.45 0.45 0.45 rg /F1 9 Tf {F(Margin)} 28 Td ({Escape(trimmedFooter)}) Tj ET\n");
            var label = $"Seite {i + 1}/{total}";
            page.Content.Append($"BT 0.45 0.45 0.45 rg /F1 9 Tf {F(PageWidth - Margin - TextWidth(label, 9))} 28 Td ({Escape(label)}) Tj ET\n");
            var content = Latin1(page.Content.ToString());
            var head = Latin1($"<< /Length {content.Length} >>\nstream\n");
            var tail = Latin1("\nendstream");
            var stream = new byte[head.Length + content.Length + tail.Length];
            head.CopyTo(stream, 0); content.CopyTo(stream, head.Length); tail.CopyTo(stream, head.Length + content.Length);
            int contentObject = AddBytes(stream);
            var xobjects = string.Join(" ", page.Images.Select(kv => $"/Im{kv.Key} {kv.Value} 0 R"));
            pageObjects.Add(Add($"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 {F(PageWidth)} {F(PageHeight)}] /Resources << /Font << /F1 {fontRegular} 0 R /F2 {fontBold} 0 R >> /XObject << {xobjects} >> >> /Contents {contentObject} 0 R >>"));
        }
        objects[pagesPlaceholder - 1] = Latin1($"<< /Type /Pages /Kids [{string.Join(" ", pageObjects.Select(p => $"{p} 0 R"))}] /Count {total} >>");

        return Assemble(objects);
    }

    /// <summary>Objekte (1-basiert, Objekt 1 = Katalog) zur fertigen PDF-Datei zusammensetzen.</summary>
    private static byte[] Assemble(List<byte[]> objects)
    {
        using var ms = new MemoryStream();
        void Write(string s) { var b = Latin1(s); ms.Write(b, 0, b.Length); }
        Write("%PDF-1.4\n%âãÏÓ\n");
        var offsets = new List<long>();
        for (int i = 0; i < objects.Count; i++)
        {
            offsets.Add(ms.Position);
            Write($"{i + 1} 0 obj\n");
            ms.Write(objects[i], 0, objects[i].Length);
            Write("\nendobj\n");
        }
        long xref = ms.Position;
        var sb = new StringBuilder($"xref\n0 {objects.Count + 1}\n0000000000 65535 f \n");
        foreach (var o in offsets) sb.Append(o.ToString("D10", CultureInfo.InvariantCulture)).Append(" 00000 n \n");
        sb.Append($"trailer\n<< /Size {objects.Count + 1} /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF\n");
        Write(sb.ToString());
        return ms.ToArray();
    }

    // MARK: Screenshot als A4-PDF

    /// <summary>Rand rundherum in PDF-Punkten (≈ 1 cm).</summary>
    public const double SinglePageMargin = 28;

    /// <summary>Bildrechteck in PDF-Koordinaten (Ursprung unten links).</summary>
    public readonly record struct PageLayout(bool Landscape, double PageWidth, double PageHeight, double X, double Y, double Width, double Height);

    /// <summary>Querformat, wenn das Bild breiter als hoch ist. Nur verkleinern, nie vergrößern; waagerecht mittig, oben bündig.</summary>
    public static PageLayout A4Layout(double pointWidth, double pointHeight, double margin = SinglePageMargin)
    {
        double w = Math.Max(1, pointWidth), h = Math.Max(1, pointHeight);
        bool landscape = w > h;
        double pageW = landscape ? PageHeight : PageWidth, pageH = landscape ? PageWidth : PageHeight;
        double factor = Math.Min(Math.Min((pageW - 2 * margin) / w, (pageH - 2 * margin) / h), 1);
        double iw = w * factor, ih = h * factor;
        return new PageLayout(landscape, pageW, pageH, (pageW - iw) / 2, pageH - margin - ih, iw, ih);
    }

    /// <summary>
    /// Ein Bild auf einer A4-Seite, verlustfrei (RGB, Flate). <paramref name="rgb"/> = 3 Byte je Pixel, zeilenweise von oben.
    /// pointWidth/Height = Größe in Punkten (1/72 Zoll), daraus ergibt sich die Größe auf dem Blatt.
    /// </summary>
    public static byte[] SingleImagePage(byte[] rgb, int width, int height, double pointWidth, double pointHeight)
    {
        var layout = A4Layout(pointWidth, pointHeight);
        byte[] compressed;
        using (var buffer = new MemoryStream())
        {
            using (var z = new System.IO.Compression.ZLibStream(buffer, System.IO.Compression.CompressionLevel.Optimal, leaveOpen: true))
                z.Write(rgb, 0, rgb.Length);
            compressed = buffer.ToArray();
        }
        var objects = new List<byte[]>
        {
            Latin1("<< /Type /Catalog /Pages 2 0 R >>"),
            Latin1("<< /Type /Pages /Kids [3 0 R] /Count 1 >>"),
            Latin1($"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 {F(layout.PageWidth)} {F(layout.PageHeight)}] /Resources << /XObject << /Im1 5 0 R >> >> /Contents 4 0 R >>"),
        };
        var content = Latin1($"q {F(layout.Width)} 0 0 {F(layout.Height)} {F(layout.X)} {F(layout.Y)} cm /Im1 Do Q\n");
        objects.Add(Concat(Latin1($"<< /Length {content.Length} >>\nstream\n"), content, Latin1("\nendstream")));
        objects.Add(Concat(Latin1($"<< /Type /XObject /Subtype /Image /Width {width} /Height {height} /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /FlateDecode /Length {compressed.Length} >>\nstream\n"), compressed, Latin1("\nendstream")));
        return Assemble(objects);
    }

    private static byte[] Concat(params byte[][] parts)
    {
        var result = new byte[parts.Sum(p => p.Length)];
        int offset = 0;
        foreach (var p in parts) { p.CopyTo(result, offset); offset += p.Length; }
        return result;
    }

    private static string F(double v) => v.ToString("0.00", CultureInfo.InvariantCulture);
    private static byte[] Latin1(string s) => Encoding.Latin1.GetBytes(s);

    private static readonly Dictionary<int, byte> WinAnsi = new()
    {
        [0x20AC] = 0x80, [0x201E] = 0x84, [0x2026] = 0x85, [0x2013] = 0x96, [0x2014] = 0x97, [0x201C] = 0x93, [0x201D] = 0x94,
        [0x2018] = 0x91, [0x2019] = 0x92, [0x2022] = 0x95, [0x0160] = 0x8A, [0x0161] = 0x9A, [0x017D] = 0x8E, [0x017E] = 0x9E, [0x0152] = 0x8C, [0x0153] = 0x9C,
    };

    /// <summary>WinAnsi-Bytes als PDF-String-Escapes; Zeichen außerhalb Latin-1 werden zu '?'.</summary>
    public static string Escape(string s)
    {
        var sb = new StringBuilder();
        s = s.Replace("→", "->").Replace("←", "<-").Replace("✓", "OK").Replace("–", "-");
        foreach (var rune in s.EnumerateRunes())
        {
            int v = rune.Value;
            byte b = v < 128 ? (byte)v : WinAnsi.TryGetValue(v, out var mapped) ? mapped : v <= 255 ? (byte)v : (byte)63;
            switch (b)
            {
                case 40: sb.Append("\\("); break;
                case 41: sb.Append("\\)"); break;
                case 92: sb.Append("\\\\"); break;
                case >= 32 and < 127: sb.Append((char)b); break;
                default: sb.Append('\\').Append(Convert.ToString(b, 8).PadLeft(3, '0')); break;
            }
        }
        return sb.ToString();
    }

    public static double TextWidth(string s, double size)
    {
        double w = 0;
        foreach (var ch in s)
        {
            w += ch switch
            {
                'i' or 'l' or 'j' or 't' or 'f' or 'I' or '.' or ',' or ':' or ';' or '\'' or '|' or '!' => 0.3,
                'm' or 'w' or 'M' or 'W' => 0.85,
                ' ' => 0.28,
                _ => 0.55,
            };
        }
        return w * size;
    }

    public static List<string> Wrap(string text, double size, double width)
    {
        var lines = new List<string>();
        var trimmed = text.Trim();
        if (trimmed.Length == 0) return lines;
        var current = "";
        foreach (var word in trimmed.Split(' ', StringSplitOptions.RemoveEmptyEntries))
        {
            var candidate = current.Length == 0 ? word : current + " " + word;
            if (TextWidth(candidate, size) <= width || current.Length == 0) current = candidate;
            else { lines.Add(current); current = word; }
        }
        if (current.Length > 0) lines.Add(current);
        return lines;
    }
}
