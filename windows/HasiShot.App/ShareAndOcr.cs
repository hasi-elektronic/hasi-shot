using System;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Media.Imaging;
using Windows.ApplicationModel.DataTransfer;
using Windows.Globalization;
using Windows.Graphics.Imaging;
using Windows.Media.Ocr;
using Windows.Storage.Streams;

namespace HasiShot.App;

/// <summary>System-Teilen-Dialog über DataTransferManager (Windows 10+).</summary>
public static class Share
{
    [ComImport, Guid("3A3DCD6C-3EAB-43DC-BCDE-45671CE800C8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IDataTransferManagerInterop
    {
        IntPtr GetForWindow([In] IntPtr appWindow, [In] ref Guid riid);
        void ShowShareUIForWindow(IntPtr appWindow);
    }

    private static readonly Guid DataTransferManagerIid = new("a5caee9b-8708-49d1-8d36-67d25a8da00c");

    public static bool Show(Window owner, BitmapSource image)
    {
        try
        {
            var hwnd = new WindowInteropHelper(owner).Handle;
            var interop = DataTransferManager.As<IDataTransferManagerInterop>();
            var guid = DataTransferManagerIid;
            var manager = DataTransferManager.FromAbi(interop.GetForWindow(hwnd, ref guid));
            var png = Exporter.PngBytes(image);
            manager.DataRequested += (_, e) =>
            {
                var data = e.Request.Data;
                data.Properties.Title = "HasiShot";
                data.Properties.Description = "Screenshot";
                var stream = new InMemoryRandomAccessStream();
                using (var writer = new DataWriter(stream))
                {
                    writer.WriteBytes(png);
                    writer.StoreAsync().AsTask().Wait();
                    writer.DetachStream();
                }
                stream.Seek(0);
                data.SetBitmap(RandomAccessStreamReference.CreateFromStream(stream));
            };
            interop.ShowShareUIForWindow(hwnd);
            return true;
        }
        catch (Exception ex)
        {
            MessageBox.Show(ex.Message, "Teilen nicht verfügbar", MessageBoxButton.OK, MessageBoxImage.Warning);
            return false;
        }
    }
}

/// <summary>Texterkennung mit Windows.Media.Ocr (Sprachen laut Systemprofil) — mit Rahmen je Wort für „Text scannen“.</summary>
public static class TextRecognizer
{
    /// <summary>Wortrahmen kommen in Bildpixeln zurück, wie die Annotationen.</summary>
    public static async Task<HasiShot.Core.OcrResult> RecognizeAsync(BitmapSource image)
    {
        var engine = OcrEngine.TryCreateFromUserProfileLanguages()
                     ?? OcrEngine.TryCreateFromLanguage(new Language("de-DE"))
                     ?? OcrEngine.TryCreateFromLanguage(new Language("en-US"));
        if (engine == null) return new HasiShot.Core.OcrResult(Array.Empty<HasiShot.Core.OcrLine>());
        using var stream = new InMemoryRandomAccessStream();
        using (var writer = new DataWriter(stream))
        {
            writer.WriteBytes(Exporter.PngBytes(image));
            await writer.StoreAsync();
            writer.DetachStream();
        }
        stream.Seek(0);
        var decoder = await Windows.Graphics.Imaging.BitmapDecoder.CreateAsync(stream);
        using var bitmap = await decoder.GetSoftwareBitmapAsync();
        var result = await engine.RecognizeAsync(bitmap);
        var lines = result.Lines.Select(line => new HasiShot.Core.OcrLine(line.Words
            .Select(w => new HasiShot.Core.OcrWord(w.Text, new HasiShot.Core.Rc(w.BoundingRect.X, w.BoundingRect.Y, w.BoundingRect.Width, w.BoundingRect.Height)))
            .ToList()));
        return new HasiShot.Core.OcrResult(lines);
    }
}
