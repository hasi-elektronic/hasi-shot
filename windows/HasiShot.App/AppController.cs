using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Media.Imaging;
using HasiShot.Core;

namespace HasiShot.App;

/// <summary>Ablauf: Tray/Hotkey → Aufnahme → Auswahl → Editor → Export.</summary>
public sealed class AppController : IDisposable
{
    private TrayIcon? _tray;
    private HotKeys? _hotKeys;
    private SelectionOverlayWindow? _overlay;
    /// Alle offenen Editoren. Ein zweiter Screenshot schließt den ersten nicht.
    private readonly List<EditorWindow> _editors = new();
    private SettingsWindow? _settings;
    /// Nur während Aufnahme und Auswahl gesetzt — nicht, solange ein Editor offen ist.
    private bool _busy;
    private const int IdF2 = 1, IdAltA = 2, IdShiftF2 = 3, IdRecord = 4;
    private ScreenRecorder? _recorder;
    private System.Windows.Threading.DispatcherTimer? _recordTimer;
    private DateTime _recordStart;
    private bool _stoppingRecording;
    /// <summary>Eine Aufnahme im Verlauf: Bild, Markierungen, Zeitpunkt.</summary>
    private sealed record Session(Guid Id, BitmapSource Image, IReadOnlyList<Annotation> Annotations, DateTime Date);
    /// <summary>Die letzten 10 Aufnahmen seit Programmstart, neueste zuerst.</summary>
    private readonly CaptureHistory<Session> _history = new(10);
    /// <summary>Angeheftete Screenshots (schweben über allem).</summary>
    private readonly List<PinWindow> _pins = new();
    private System.Windows.Threading.DispatcherTimer? _countdownTimer;
    private CountdownWindow? _countdownWindow;
    private readonly DateTime _started = DateTime.UtcNow;

    public void Start()
    {
        _hotKeys = new HotKeys(id =>
        {
            if (id == IdShiftF2) CaptureFullScreen();
            else if (id == IdRecord) ToggleRecording();
            else StartCapture();
        });
        _tray = new TrayIcon(ApplyHotKeys(), new TrayIcon.Actions(StartCapture, CaptureFullScreen, ReopenLast, OpenFolder, ShowSettings, ShowAbout, ToggleRecording, ShowGuide, ShowPinHelp, Quit,
            StartDelayedCapture, CancelDelayedCapture, ReopenHistory));
        _tray.SetFullScreenLabel(Settings.Current.HotkeyFullScreen?.Label ?? "–");
        _tray.SetRecordLabel(Settings.Current.HotkeyRecord?.Label ?? "–");
        Taskbar.ApplyJumpList(Settings.Current);
        Settings.Changed += () =>
        {
            _tray?.SetShortcutLabel(ApplyHotKeys());
            _tray?.SetFullScreenLabel(Settings.Current.HotkeyFullScreen?.Label ?? "–");
            _tray?.SetRecordLabel(Settings.Current.HotkeyRecord?.Label ?? "–");
            Taskbar.ApplyJumpList(Settings.Current);
        };
        if (!Settings.Current.TaskbarHintShown)
        {
            _tray.ShowHint("HasiShot läuft", Taskbar.FirstRunHint);
            Settings.Current.TaskbarHintShown = true;
            Settings.Current.Save();
        }
    }

    /// <summary>Befehl von Kommandozeile, Jump List oder zweiter Instanz ausführen.</summary>
    public void Run(StartCommand command)
    {
        switch (StartCommands.Resolve(command, DateTime.UtcNow - _started))
        {
            case StartCommand.Region: StartCapture(); break;
            case StartCommand.FullScreen: CaptureFullScreen(); break;
            case StartCommand.Record: ToggleRecording(); break;
            case StartCommand.Settings: ShowSettings(); break;
            case StartCommand.Reopen:
                if (_history.Latest != null) ReopenLast(); else StartCapture();
                break;
        }
    }

    /// <summary>Anleitung zum Anheften — das kann nur der Benutzer selbst.</summary>
    public static void ShowPinHelp() =>
        MessageBox.Show(Taskbar.PinHelp, "HasiShot in der Taskleiste", MessageBoxButton.OK, MessageBoxImage.Information);

    /// <summary>Registriert die Hotkeys laut Einstellungen und liefert das Menü-Label.</summary>
    private string ApplyHotKeys()
    {
        if (_hotKeys == null) return "";
        _hotKeys.UnregisterAll();
        var labels = new List<string>();
        var s = Settings.Current;
        if (s.HotkeyRegion is { } r && _hotKeys.Register(IdF2, r.Mods, r.Vk)) labels.Add(r.Label);
        if (s.HotkeyRegionAlt is { } a && _hotKeys.Register(IdAltA, a.Mods, a.Vk)) labels.Add(a.Label);
        if (s.HotkeyFullScreen is { } f) _hotKeys.Register(IdShiftF2, f.Mods, f.Vk);
        if (s.HotkeyRecord is { } rec) _hotKeys.Register(IdRecord, rec.Mods, rec.Vk);
        return string.Join(" / ", labels);
    }

    public void CaptureFullScreen()
    {
        if (_busy) return;
        _busy = true;
        try
        {
            var captured = CaptureWithoutEditors();
            var rect = ScreenCapturer.ScreenUnderCursor(captured);
            var image = new CroppedBitmap(captured.Image, rect);
            image.Freeze();
            Finish();
            CopyImmediately(image);
            OpenEditor(image, Array.Empty<Annotation>());
        }
        catch (Exception ex)
        {
            MessageBox.Show(ex.Message, "Aufnahme fehlgeschlagen", MessageBoxButton.OK, MessageBoxImage.Error);
            Finish();
        }
    }

    // MARK: Bildschirmaufnahme

    public void ToggleRecording()
    {
        if (_recorder != null) { StopRecording(); return; }
        if (_busy) return;
        _busy = true;
        try
        {
            var captured = CaptureWithoutEditors();
            _overlay = new SelectionOverlayWindow(captured);
            _overlay.RegionCompleted += rect =>
            {
                _overlay = null;
                if (rect is not { } r) { Finish(); return; }
                var v = captured.VirtualBounds;
                StartRecording(new System.Drawing.Rectangle(v.Left + r.X, v.Top + r.Y, r.Width, r.Height));
            };
            _overlay.Show();
            _overlay.Activate();
        }
        catch (Exception ex)
        {
            MessageBox.Show(ex.Message, "Aufnahme fehlgeschlagen", MessageBoxButton.OK, MessageBoxImage.Error);
            Finish();
        }
    }

    private async void StartRecording(System.Drawing.Rectangle region)
    {
        try
        {
            var dir = Exporter.AutoSaveDirectory;
            System.IO.Directory.CreateDirectory(dir);
            var path = System.IO.Path.Combine(dir, Exporter.DefaultFileName(DateTime.Now).Replace(".png", ".mp4"));
            var recorder = new ScreenRecorder(region, path);
            await recorder.StartAsync();
            _recorder = recorder;
            _recordStart = DateTime.Now;
            _tray?.SetRecording(true);
            _recordTimer = new System.Windows.Threading.DispatcherTimer { Interval = TimeSpan.FromSeconds(1) };
            _recordTimer.Tick += (_, _) =>
            {
                var elapsed = DateTime.Now - _recordStart;
                _tray?.SetRecording(true, elapsed);
                if (elapsed >= ScreenRecorder.MaxDuration) StopRecording();
            };
            _recordTimer.Start();
        }
        catch (Exception ex)
        {
            MessageBox.Show(ex.Message, "Aufnahme konnte nicht gestartet werden", MessageBoxButton.OK, MessageBoxImage.Error);
            Finish();
        }
    }

    private async void StopRecording()
    {
        if (_recorder is not { } recorder || _stoppingRecording) return;
        _stoppingRecording = true;
        _recordTimer?.Stop(); _recordTimer = null;
        try
        {
            await recorder.StopAsync();
            var path = recorder.OutputPath;
            try
            {
                var files = new System.Collections.Specialized.StringCollection { path };
                Clipboard.SetFileDropList(files);
            }
            catch { /* Zwischenablage belegt */ }
            System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo("explorer.exe", $"/select,\"{path}\"") { UseShellExecute = true });
        }
        catch (Exception ex)
        {
            MessageBox.Show(ex.Message, "Aufnahme konnte nicht gespeichert werden", MessageBoxButton.OK, MessageBoxImage.Error);
        }
        finally
        {
            recorder.Dispose();
            _recorder = null;
            _stoppingRecording = false;
            _tray?.SetRecording(false);
            Finish();
        }
    }

    public void OpenFolder()
    {
        var dir = Exporter.AutoSaveDirectory;
        try { System.IO.Directory.CreateDirectory(dir); } catch { }
        System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo("explorer.exe", dir) { UseShellExecute = true });
    }

    private AboutWindow? _about;
    private GuideWindow? _guideWindow;

    private static GuideStorage GuideStorage => new(Exporter.AutoSaveDirectory);

    public void ShowGuide()
    {
        if (_guideWindow == null || !_guideWindow.IsLoaded)
        {
            _guideWindow = new GuideWindow(GuideStorage);
            _guideWindow.Closed += (_, _) => _guideWindow = null;
            _guideWindow.Show();
        }
        else _guideWindow.Reload();
        _guideWindow.Activate();
    }

    /// <summary>Bild als Schritt speichern und in die Zwischenablage legen; true = Editor schließen.</summary>
    private bool AddGuideStep(BitmapSource image, string caption)
    {
        try
        {
            var storage = GuideStorage;
            var guide = storage.Load();
            guide.Steps.Add(storage.AddImage(Exporter.PngBytes(image), caption));
            storage.Save(guide);
        }
        catch (Exception ex)
        {
            MessageBox.Show(ex.Message, "Schritt konnte nicht gespeichert werden", MessageBoxButton.OK, MessageBoxImage.Error);
            return false;
        }
        Exporter.Copy(image);
        if (_guideWindow is { IsLoaded: true }) _guideWindow.Reload();
        return true;
    }

    public void ShowAbout()
    {
        if (_about == null || !_about.IsLoaded)
        {
            _about = new AboutWindow();
            _about.Closed += (_, _) => _about = null;
            _about.Show();
        }
        _about.Activate();
    }

    /// <summary>Wie das Snipping Tool: direkt nach der Auswahl in die Zwischenablage, noch vor dem Bearbeiten.</summary>
    private static void CopyImmediately(BitmapSource image)
    {
        if (!Settings.Current.CopyOnCapture) return;
        Exporter.Copy(AnnotationRenderer.Render(image, Array.Empty<Annotation>(), Settings.Current.WatermarkString));
    }

    public void ShowSettings()
    {
        if (_settings == null || !_settings.IsLoaded)
        {
            _settings = new SettingsWindow();
            _settings.Closed += (_, _) => _settings = null;
            _settings.Show();
        }
        _settings.Activate();
    }

    public void StartCapture()
    {
        if (_busy) return;
        _busy = true;
        try
        {
            var captured = CaptureWithoutEditors();
            _overlay = new SelectionOverlayWindow(captured);
            _overlay.Completed += result =>
            {
                _overlay = null;
                Finish();
                if (result == null) return;
                CopyImmediately(result);
                OpenEditor(result, Array.Empty<Annotation>());
            };
            _overlay.Show();
            _overlay.Activate();
        }
        catch (Exception ex)
        {
            MessageBox.Show(ex.Message, "Aufnahme fehlgeschlagen", MessageBoxButton.OK, MessageBoxImage.Error);
            Finish();
        }
    }

    public void ReopenLast() => ReopenHistory(0);

    public void ReopenHistory(int index)
    {
        if (_busy || index < 0 || index >= _history.Items.Count) return;
        var session = _history.Items[index];
        OpenEditor(session.Image, session.Annotations, session.Id, session.Date);
    }

    // MARK: Verzögerte Aufnahme

    /// <summary>Wie beim Snipping Tool: erst nach ein paar Sekunden einfrieren — Zeit, ein Menü oder einen Tooltip zu öffnen.</summary>
    public void StartDelayedCapture(int seconds)
    {
        if (_busy || _countdownTimer != null) return;
        int remaining = seconds;
        _countdownWindow = new CountdownWindow();
        _countdownWindow.SetSeconds(remaining);
        _countdownWindow.Show();
        _tray?.SetCountdown(remaining);
        _countdownTimer = new System.Windows.Threading.DispatcherTimer { Interval = TimeSpan.FromSeconds(1) };
        _countdownTimer.Tick += (_, _) =>
        {
            remaining--;
            if (remaining > 0) { _countdownWindow?.SetSeconds(remaining); _tray?.SetCountdown(remaining); return; }
            CancelDelayedCapture();
            StartCapture();
        };
        _countdownTimer.Start();
    }

    public void CancelDelayedCapture()
    {
        _countdownTimer?.Stop();
        _countdownTimer = null;
        _countdownWindow?.Close();
        _countdownWindow = null;
        _tray?.SetCountdown(null);
    }

    // MARK: Anheften

    private void ShowPin(BitmapSource image)
    {
        var pin = new PinWindow(image);
        pin.Closed += (_, _) => _pins.Remove(pin);
        _pins.Add(pin);
        pin.Show();
    }

    private static TrayIcon.HistoryEntry HistoryEntryFor(Session session)
    {
        var marks = session.Annotations.Count;
        var title = $"{session.Date:HH:mm}  ·  {session.Image.PixelWidth} × {session.Image.PixelHeight}"
                    + (marks > 0 ? $"  ·  {marks} Markierung{(marks == 1 ? "" : "en")}" : "");
        System.Drawing.Image? thumb = null;
        try
        {
            double f = Math.Min(48.0 / session.Image.PixelWidth, 32.0 / session.Image.PixelHeight);
            var small = new TransformedBitmap(session.Image, new System.Windows.Media.ScaleTransform(f, f));
            using var stream = new System.IO.MemoryStream(Exporter.PngBytes(small));
            thumb = new System.Drawing.Bitmap(System.Drawing.Image.FromStream(stream));
        }
        catch { /* Vorschau ist optional */ }
        return new TrayIcon.HistoryEntry(title, thumb);
    }

    /// <summary>
    /// Bildschirm aufnehmen, ohne dass offene Editoren mit aufs Bild kommen:
    /// kurz ausblenden, aufnehmen, wieder zeigen.
    /// </summary>
    private Captured CaptureWithoutEditors()
    {
        var sichtbar = _editors.Cast<Window>().Concat(_pins).Where(w => w.IsVisible).ToList();
        foreach (var e in sichtbar) e.Visibility = Visibility.Hidden;
        try
        {
            // Ein Frame warten, damit der Fensterinhalt wirklich weg ist, bevor aufgenommen wird.
            Application.Current.Dispatcher.Invoke(() => { }, System.Windows.Threading.DispatcherPriority.Render);
            return ScreenCapturer.Capture();
        }
        finally
        {
            foreach (var e in sichtbar) e.Visibility = Visibility.Visible;
        }
    }

    private void OpenEditor(BitmapSource image, IReadOnlyList<Annotation> annotations, Guid? sessionId = null, DateTime? date = null)
    {
        var id = sessionId ?? Guid.NewGuid();
        var when = date ?? DateTime.Now;
        var editor = new EditorWindow(image, annotations, Settings.Current.WatermarkString, result =>
        {
            switch (result)
            {
                case EditorResult.Copy c:
                    var ok = Exporter.Copy(c.Image);
                    Exporter.AutoSave(c.Image);
                    return ok;
                case EditorResult.Save s:
                    return Exporter.Save(s.Image);
                case EditorResult.AddStep step:
                    return AddGuideStep(step.Image, step.Caption);
                case EditorResult.Pin pin:
                    ShowPin(pin.Image);
                    return true;
                default:
                    return true;
            }
        });
        editor.Closed += (_, _) =>
        {
            _history.Push(new Session(id, image, editor.Annotations.ToList(), when), s => s.Id == id);
            _tray?.SetReopenEnabled(true);
            _tray?.SetHistory(_history.Items.Select(HistoryEntryFor).ToList());
            _editors.Remove(editor);
        };
        // Ein zweites Fenster nicht genau auf das erste legen.
        if (_editors.Count > 0)
        {
            var vorheriges = _editors[^1];
            editor.WindowStartupLocation = WindowStartupLocation.Manual;
            editor.Left = vorheriges.Left + 28;
            editor.Top = vorheriges.Top + 28;
        }
        _editors.Add(editor);
        editor.Show();
        editor.Activate();
    }

    private void Finish() => _busy = false;

    private static void Quit() => Application.Current.Shutdown();

    public void Dispose()
    {
        CancelDelayedCapture();
        _hotKeys?.Dispose();
        _tray?.Dispose();
    }
}
