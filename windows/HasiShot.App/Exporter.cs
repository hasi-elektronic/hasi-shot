using System;
using System.Collections.Generic;
using System.IO;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using HasiShot.Core;

namespace HasiShot.App;

public abstract record EditorResult
{
    public sealed record Copy(BitmapSource Image) : EditorResult;
    public sealed record Save(BitmapSource Image) : EditorResult;
    public sealed record AddStep(BitmapSource Image, string Caption) : EditorResult;
    public sealed record Cancel : EditorResult;
    /// <summary>Anheften: Bild schwebt als eigenes Fenster über allem.</summary>
    public sealed record Pin(BitmapSource Image) : EditorResult;
}

public static class AnnotationRenderer
{
    public static BitmapSource Render(BitmapSource baseImage, IReadOnlyList<Annotation> annotations, string? watermark = null)
    {
        var visual = new DrawingVisual();
        using (var dc = visual.RenderOpen())
        {
            new SceneDrawer(baseImage).Draw(dc, annotations, null, watermark);
        }
        var target = new RenderTargetBitmap(baseImage.PixelWidth, baseImage.PixelHeight, 96, 96, PixelFormats.Pbgra32);
        target.Render(visual);
        target.Freeze();
        return target;
    }
}

public static class Exporter
{
    public static byte[] PngBytes(BitmapSource image)
    {
        var encoder = new PngBitmapEncoder();
        encoder.Frames.Add(BitmapFrame.Create(image));
        using var stream = new MemoryStream();
        encoder.Save(stream);
        return stream.ToArray();
    }

    public static bool Copy(BitmapSource image)
    {
        try
        {
            var data = new DataObject();
            data.SetImage(image);
            data.SetData("PNG", new MemoryStream(PngBytes(image)), false);
            Clipboard.SetDataObject(data, true);
            return true;
        }
        catch (Exception ex)
        {
            MessageBox.Show(ex.Message, "Kopieren fehlgeschlagen", MessageBoxButton.OK, MessageBoxImage.Error);
            return false;
        }
    }

    public static string DefaultFileName(DateTime time) => $"HasiShot {time:yyyy-MM-dd HH-mm-ss}.png";

    /// <summary>Ordner für automatisch gespeicherte Screenshots: Desktop\HasiShot</summary>
    public static string AutoSaveDirectory => Settings.Current.ResolvedSaveFolder;

    /// <summary>Schreibt das PNG still in den Auto-Speichern-Ordner. Fehler werden ignoriert.</summary>
    public static string? AutoSave(BitmapSource image)
    {
        try
        {
            Directory.CreateDirectory(AutoSaveDirectory);
            var path = Path.Combine(AutoSaveDirectory, DefaultFileName(DateTime.Now));
            File.WriteAllBytes(path, PngBytes(image));
            return path;
        }
        catch
        {
            return null;
        }
    }

    /// <summary>Screenshot als A4-PDF (ein Blatt, verlustfrei). Transparente Stellen werden weiß.</summary>
    public static byte[] PdfBytes(BitmapSource image)
    {
        int w = image.PixelWidth, h = image.PixelHeight;
        var bgra = new FormatConvertedBitmap(image, PixelFormats.Bgra32, null, 0);
        var pixels = new byte[w * h * 4];
        bgra.CopyPixels(pixels, w * 4, 0);
        var rgb = new byte[w * h * 3];
        for (int i = 0; i < w * h; i++)
        {
            int a = pixels[i * 4 + 3];
            // auf Weiß legen (nicht vormultipliziert nach der Konvertierung)
            rgb[i * 3] = (byte)((pixels[i * 4 + 2] * a + 255 * (255 - a)) / 255);
            rgb[i * 3 + 1] = (byte)((pixels[i * 4 + 1] * a + 255 * (255 - a)) / 255);
            rgb[i * 3 + 2] = (byte)((pixels[i * 4] * a + 255 * (255 - a)) / 255);
        }
        // WPF-Einheiten (1/96 Zoll) → PDF-Punkte (1/72 Zoll)
        double dpiX = image.DpiX > 0 ? image.DpiX : 96, dpiY = image.DpiY > 0 ? image.DpiY : 96;
        return PdfWriter.SingleImagePage(rgb, w, h, w * 72.0 / dpiX, h * 72.0 / dpiY);
    }

    public static bool Save(BitmapSource image)
    {
        var name = Path.GetFileNameWithoutExtension(DefaultFileName(DateTime.Now));
        var format = Settings.Current.SaveFormatIndex == 2 ? 2 : 1;
        var dialog = new Microsoft.Win32.SaveFileDialog
        {
            Filter = "PNG-Bild (*.png)|*.png|PDF-Dokument, A4 (*.pdf)|*.pdf",
            FilterIndex = format,
            DefaultExt = format == 2 ? ".pdf" : ".png",
            AddExtension = true,
            FileName = name,
            InitialDirectory = AutoSaveDirectory,
        };
        try { Directory.CreateDirectory(AutoSaveDirectory); } catch { /* Dialog fällt auf Standardordner zurück */ }
        if (dialog.ShowDialog() != true) return false;
        var isPdf = string.Equals(Path.GetExtension(dialog.FileName), ".pdf", StringComparison.OrdinalIgnoreCase)
                    || (dialog.FilterIndex == 2 && !Path.HasExtension(dialog.FileName));
        var path = isPdf && !Path.HasExtension(dialog.FileName) ? dialog.FileName + ".pdf" : dialog.FileName;
        if (Settings.Current.SaveFormatIndex != dialog.FilterIndex) { Settings.Current.SaveFormatIndex = dialog.FilterIndex; Settings.Current.Save(); }
        try
        {
            File.WriteAllBytes(path, isPdf ? PdfBytes(image) : PngBytes(image));
            return true;
        }
        catch (Exception ex)
        {
            MessageBox.Show(ex.Message, "Speichern fehlgeschlagen", MessageBoxButton.OK, MessageBoxImage.Error);
            return false;
        }
    }
}
