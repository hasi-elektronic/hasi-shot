using System.Text;
using HasiShot.Core;
using Xunit;

public class GuideTests
{
    private static PdfWriter.Image FakeJpeg(int w, int h) => new(new byte[] { 0xFF, 0xD8, 0xFF, 0xD9 }, w, h);

    [Fact]
    public void PdfHasStructurePagesAndText()
    {
        var steps = Enumerable.Range(1, 6).Select(i => new PdfWriter.Step($"Schritt {i}: Öffne die Einstellungen – äöü ß €", FakeJpeg(800, 500))).ToList();
        var pdf = PdfWriter.Render(new PdfWriter.Document("Outlook einrichten", "Kunde Müller · 12.09.2026", "Hasi Elektronic · 07042/16391", FakeJpeg(64, 64), steps));
        var text = Encoding.Latin1.GetString(pdf);
        Assert.StartsWith("%PDF-1.4", text);
        int pageCount = text.Split("/Type /Page ").Length - 1;
        Assert.True(pageCount >= 2, "6 Schritte mit Bild brauchen mehrere Seiten");
        Assert.Contains("/Count " + pageCount, text);
        Assert.Contains("(Outlook einrichten) Tj", text);
        Assert.Contains("(Schritt 6) Tj", text);
        Assert.Contains($"(Seite 1/{pageCount}) Tj", text);
        Assert.Contains("\\344\\366\\374", text); // äöü als WinAnsi-Oktale
        Assert.EndsWith("%%EOF\n", text);
    }

    [Fact]
    public void WrapAndEscape()
    {
        Assert.True(PdfWriter.Wrap("Dies ist ein ziemlich langer Satz der sicher umgebrochen werden muss weil er nicht passt", 11, 200).Count > 1);
        Assert.Equal("a\\(b\\)c\\\\", PdfWriter.Escape("a(b)c\\"));
        Assert.Equal("\\344", PdfWriter.Escape("ä"));
        Assert.Equal("?", PdfWriter.Escape("€uro".Substring(1, 0) + "😀"));
    }

    [Fact]
    public void GuideStorageRoundTrip()
    {
        var dir = Path.Combine(Path.GetTempPath(), "hasishot-guide-" + Guid.NewGuid());
        var storage = new GuideStorage(dir);
        Assert.Empty(storage.Load().Steps);
        var step = storage.AddImage(new byte[] { 1, 2, 3 }, "Erster Schritt");
        var guide = new Guide { Title = "Test", Customer = "Kunde", Steps = { step } };
        storage.Save(guide);
        var loaded = storage.Load();
        Assert.Equal("Test", loaded.Title);
        Assert.Single(loaded.Steps);
        Assert.Equal(step.Id, loaded.Steps[0].Id);
        Assert.Equal("Erster Schritt", loaded.Steps[0].Caption);
        File.Delete(storage.ImagePath(step));
        Assert.Empty(storage.Load().Steps);
        Directory.Delete(dir, true);
    }

    [Fact]
    public void SingleImagePdfIsOneA4PageAndLossless()
    {
        int w = 200, h = 100;
        var rgb = new byte[w * h * 3];
        for (int i = 0; i < rgb.Length; i++) rgb[i] = (byte)(i % 251);
        var pdf = PdfWriter.SingleImagePage(rgb, w, h, w * 0.75, h * 0.75);
        var text = Encoding.Latin1.GetString(pdf);
        Assert.StartsWith("%PDF-1.4", text);
        Assert.Contains("/Count 1", text);
        Assert.Contains("/MediaBox [0 0 842.00 595.00]", text); // breit → quer
        Assert.Contains("/Width 200 /Height 100", text);
        Assert.Contains("/FlateDecode", text);
        Assert.EndsWith("%%EOF\n", text);

        // Bilddaten wieder auspacken: müssen exakt die Eingabe ergeben
        int start = text.IndexOf("/FlateDecode", StringComparison.Ordinal);
        int streamStart = text.IndexOf("stream\n", start, StringComparison.Ordinal) + "stream\n".Length;
        int streamEnd = text.IndexOf("\nendstream", streamStart, StringComparison.Ordinal);
        using var z = new System.IO.Compression.ZLibStream(new MemoryStream(pdf, streamStart, streamEnd - streamStart), System.IO.Compression.CompressionMode.Decompress);
        using var back = new MemoryStream();
        z.CopyTo(back);
        Assert.Equal(rgb, back.ToArray());

        // Querverweise zeigen auf "n 0 obj"
        int xref = int.Parse(text[(text.LastIndexOf("startxref\n", StringComparison.Ordinal) + 10)..].Split('\n')[0]);
        Assert.StartsWith("xref", text[xref..]);
    }

    [Fact]
    public void A4LayoutShrinksButNeverEnlarges()
    {
        var small = PdfWriter.A4Layout(300, 400);
        Assert.False(small.Landscape);
        Assert.Equal(300, small.Width, 3); Assert.Equal(400, small.Height, 3);
        Assert.Equal((595 - 300) / 2.0, small.X, 3);
        Assert.Equal(842 - PdfWriter.SinglePageMargin, small.Y + small.Height, 3);

        var big = PdfWriter.A4Layout(2560, 1440);
        Assert.True(big.Landscape);
        Assert.Equal(842 - 2 * PdfWriter.SinglePageMargin, big.Width, 3);
        Assert.Equal(2560.0 / 1440.0, big.Width / big.Height, 3);
    }
}
