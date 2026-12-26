using System;
using System.Collections.Concurrent;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Runtime.InteropServices.WindowsRuntime;
using System.Threading;
using System.Threading.Tasks;
using Windows.Graphics;
using Windows.Graphics.Capture;
using Windows.Graphics.DirectX;
using Windows.Graphics.DirectX.Direct3D11;
using Windows.Graphics.Imaging;
using Windows.Media.Core;
using Windows.Media.MediaProperties;
using Windows.Media.Transcoding;
using Windows.Storage;
using Windows.Storage.Streams;
using WF = System.Windows.Forms;

namespace HasiShot.App;

/// <summary>Nimmt einen Bereich eines Monitors als MP4 (H.264, 30 fps, ohne Ton) auf: Windows.Graphics.Capture → MediaTranscoder.</summary>
public sealed class ScreenRecorder : IDisposable
{
    public const int FrameRate = 30;
    public static readonly TimeSpan MaxDuration = TimeSpan.FromMinutes(3);

    [ComImport, Guid("3628E81B-3CAC-4C60-B7F4-23CE0E0C3356"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IGraphicsCaptureItemInterop
    {
        IntPtr CreateForWindow([In] IntPtr window, [In] ref Guid riid);
        IntPtr CreateForMonitor([In] IntPtr monitor, [In] ref Guid riid);
    }

    [DllImport("user32.dll")] private static extern IntPtr MonitorFromPoint(System.Drawing.Point pt, uint flags);
    [DllImport("d3d11.dll")] private static extern int D3D11CreateDevice(IntPtr adapter, int driverType, IntPtr software, uint flags, IntPtr featureLevels, uint featureLevelCount, uint sdkVersion, out IntPtr device, out int featureLevel, out IntPtr context);
    [DllImport("d3d11.dll")] private static extern int CreateDirect3D11DeviceFromDXGIDevice(IntPtr dxgiDevice, out IntPtr graphicsDevice);

    private static readonly Guid GraphicsCaptureItemGuid = new("79C3F95B-31F7-4EC2-A464-632EF5D30760");
    private static readonly Guid DxgiDeviceGuid = new("54ec77fa-1377-44e6-8c32-88fd5f44c84c");

    private readonly System.Drawing.Rectangle _monitorBounds;   // Pixel, virtueller Bildschirm
    private readonly System.Drawing.Rectangle _region;          // Pixel, relativ zum Monitor
    public string OutputPath { get; }

    private IDirect3DDevice? _device;
    private GraphicsCaptureItem? _item;
    private Direct3D11CaptureFramePool? _framePool;
    private GraphicsCaptureSession? _session;
    private MediaStreamSource? _source;
    private Task? _transcodeTask;
    private FileStream? _file;
    private readonly BlockingCollection<(byte[] Pixels, TimeSpan Time)> _frames = new(boundedCapacity: 4);
    private readonly Stopwatch _clock = new();
    private volatile bool _stopping;
    private int _framesWritten;
    private Task<SoftwareBitmap>? _pendingCopy;

    public ScreenRecorder(System.Drawing.Rectangle regionOnVirtualScreen, string outputPath)
    {
        var center = new System.Drawing.Point(regionOnVirtualScreen.X + regionOnVirtualScreen.Width / 2, regionOnVirtualScreen.Y + regionOnVirtualScreen.Height / 2);
        var screen = WF.Screen.FromPoint(center);
        _monitorBounds = screen.Bounds;
        var r = System.Drawing.Rectangle.Intersect(regionOnVirtualScreen, _monitorBounds);
        r.Offset(-_monitorBounds.X, -_monitorBounds.Y);
        r.Width &= ~1; r.Height &= ~1; // gerade Kantenlängen für H.264
        _region = new System.Drawing.Rectangle(r.X, r.Y, Math.Max(2, r.Width), Math.Max(2, r.Height));
        OutputPath = outputPath;
    }

    public async Task StartAsync()
    {
        if (!GraphicsCaptureSession.IsSupported()) throw new InvalidOperationException("Bildschirmaufnahme wird auf diesem Windows nicht unterstützt (mindestens Windows 10 1903).");
        _device = CreateDevice();
        var center = new System.Drawing.Point(_monitorBounds.X + _monitorBounds.Width / 2, _monitorBounds.Y + _monitorBounds.Height / 2);
        var monitor = MonitorFromPoint(center, 2 /* MONITOR_DEFAULTTONEAREST */);
        var interop = GraphicsCaptureItem.As<IGraphicsCaptureItemInterop>();
        var guid = GraphicsCaptureItemGuid;
        var ptr = interop.CreateForMonitor(monitor, ref guid);
        _item = GraphicsCaptureItem.FromAbi(ptr);
        Marshal.Release(ptr);

        _framePool = Direct3D11CaptureFramePool.CreateFreeThreaded(_device, DirectXPixelFormat.B8G8R8A8UIntNormalized, 2, _item.Size);
        _framePool.FrameArrived += OnFrameArrived;
        _session = _framePool.CreateCaptureSession(_item);
        _session.IsCursorCaptureEnabled = true;
        if (Windows.Foundation.Metadata.ApiInformation.IsPropertyPresent("Windows.Graphics.Capture.GraphicsCaptureSession", "IsBorderRequired"))
        {
            try { _session.IsBorderRequired = false; } catch { /* nicht kritisch */ }
        }

        var props = VideoEncodingProperties.CreateUncompressed(MediaEncodingSubtypes.Bgra8, (uint)_region.Width, (uint)_region.Height);
        _source = new MediaStreamSource(new VideoStreamDescriptor(props)) { BufferTime = TimeSpan.Zero };
        _source.Starting += (_, e) => e.Request.SetActualStartPosition(TimeSpan.Zero);
        _source.SampleRequested += OnSampleRequested;

        var profile = MediaEncodingProfile.CreateMp4(VideoEncodingQuality.HD1080p);
        profile.Audio = null;
        profile.Video.Width = (uint)_region.Width;
        profile.Video.Height = (uint)_region.Height;
        profile.Video.FrameRate.Numerator = FrameRate;
        profile.Video.FrameRate.Denominator = 1;
        profile.Video.Bitrate = (uint)Math.Max(1_000_000, _region.Width * _region.Height * FrameRate * 0.12);

        _file = new FileStream(OutputPath, FileMode.Create, FileAccess.ReadWrite, FileShare.None);
        var transcoder = new MediaTranscoder { HardwareAccelerationEnabled = true };
        var prepared = await transcoder.PrepareMediaStreamSourceTranscodeAsync(_source, _file.AsRandomAccessStream(), profile);
        if (!prepared.CanTranscode) throw new InvalidOperationException($"Video-Encoder nicht verfügbar ({prepared.FailureReason}).");
        _clock.Start();
        _session.StartCapture();
        _transcodeTask = prepared.TranscodeAsync().AsTask();
    }

    private void OnFrameArrived(Direct3D11CaptureFramePool sender, object args)
    {
        using var frame = sender.TryGetNextFrame();
        if (frame == null || _stopping) return;
        if (_pendingCopy is { IsCompleted: false }) return; // Encoder hinkt hinterher → Frame überspringen
        var time = _clock.Elapsed;
        var copy = SoftwareBitmap.CreateCopyFromSurfaceAsync(frame.Surface, BitmapAlphaMode.Ignore).AsTask();
        _pendingCopy = copy;
        copy.ContinueWith(t =>
        {
            if (!t.IsCompletedSuccessfully || _stopping) return;
            using var bitmap = t.Result;
            var pixels = CropToRegion(bitmap);
            if (pixels != null && !_frames.IsAddingCompleted) _frames.TryAdd((pixels, time));
        }, TaskScheduler.Default);
    }

    private byte[]? CropToRegion(SoftwareBitmap bitmap)
    {
        var converted = bitmap.BitmapPixelFormat == BitmapPixelFormat.Bgra8 ? bitmap : SoftwareBitmap.Convert(bitmap, BitmapPixelFormat.Bgra8, BitmapAlphaMode.Ignore);
        using var buffer = converted.LockBuffer(BitmapBufferAccessMode.Read);
        using var reference = buffer.CreateReference();
        var desc = buffer.GetPlaneDescription(0);
        if (_region.Right > desc.Width || _region.Bottom > desc.Height) return null;
        unsafe
        {
            ((IMemoryBufferByteAccess)reference).GetBuffer(out byte* data, out uint _);
            int stride = _region.Width * 4;
            var result = new byte[stride * _region.Height];
            fixed (byte* dst = result)
            {
                for (int y = 0; y < _region.Height; y++)
                {
                    byte* src = data + desc.StartIndex + (_region.Y + y) * desc.Stride + _region.X * 4;
                    System.Buffer.MemoryCopy(src, dst + y * stride, stride, stride);
                }
            }
            return result;
        }
    }

    [ComImport, Guid("5B0D3235-4DBA-4D44-865E-8F1D0E4FD04D"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private unsafe interface IMemoryBufferByteAccess
    {
        void GetBuffer(out byte* buffer, out uint capacity);
    }

    private void OnSampleRequested(MediaStreamSource sender, MediaStreamSourceSampleRequestedEventArgs args)
    {
        var deferral = args.Request.GetDeferral();
        try
        {
            while (true)
            {
                if (_frames.TryTake(out var frame, 500))
                {
                    var sample = MediaStreamSample.CreateFromBuffer(frame.Pixels.AsBuffer(), frame.Time);
                    sample.Duration = TimeSpan.FromSeconds(1.0 / FrameRate);
                    args.Request.Sample = sample;
                    _framesWritten++;
                    return;
                }
                if (_stopping || _frames.IsCompleted) { args.Request.Sample = null; return; } // Ende
            }
        }
        finally { deferral.Complete(); }
    }

    /// <summary>Beendet die Aufnahme, wartet auf den Encoder, liefert die Dauer.</summary>
    public async Task<TimeSpan> StopAsync()
    {
        var duration = _clock.Elapsed;
        _stopping = true;
        _session?.Dispose(); _session = null;
        _framePool?.Dispose(); _framePool = null;
        _frames.CompleteAdding();
        if (_transcodeTask != null) await _transcodeTask;
        _file?.Flush(); _file?.Dispose(); _file = null;
        if (_framesWritten == 0)
        {
            try { File.Delete(OutputPath); } catch { }
            throw new InvalidOperationException("Es wurden keine Bilder aufgenommen.");
        }
        return duration;
    }

    private static IDirect3DDevice CreateDevice()
    {
        const int DriverTypeHardware = 1;
        const uint BgraSupport = 0x20;
        const uint SdkVersion = 7;
        int hr = D3D11CreateDevice(IntPtr.Zero, DriverTypeHardware, IntPtr.Zero, BgraSupport, IntPtr.Zero, 0, SdkVersion, out var d3dDevice, out _, out var context);
        if (hr != 0) throw new InvalidOperationException($"Direct3D-Gerät konnte nicht erstellt werden (0x{hr:X8}).");
        var iid = DxgiDeviceGuid;
        Marshal.QueryInterface(d3dDevice, ref iid, out var dxgiDevice);
        hr = CreateDirect3D11DeviceFromDXGIDevice(dxgiDevice, out var winrtDevice);
        Marshal.Release(dxgiDevice);
        Marshal.Release(d3dDevice);
        if (context != IntPtr.Zero) Marshal.Release(context);
        if (hr != 0) throw new InvalidOperationException($"WinRT-Direct3D-Gerät konnte nicht erstellt werden (0x{hr:X8}).");
        var device = WinRT.MarshalInterface<IDirect3DDevice>.FromAbi(winrtDevice);
        Marshal.Release(winrtDevice);
        return device;
    }

    public void Dispose()
    {
        _stopping = true;
        _session?.Dispose();
        _framePool?.Dispose();
        _frames.Dispose();
        _file?.Dispose();
        _device?.Dispose();
    }
}
