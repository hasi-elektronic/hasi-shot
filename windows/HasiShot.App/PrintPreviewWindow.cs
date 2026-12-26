using System;
using System.Collections.Generic;
using System.Linq;
using System.Printing;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Effects;
using System.Windows.Media.Imaging;
using HasiShot.Core;

namespace HasiShot.App;

/// <summary>
/// Eigene Druckvorschau. Der Windows-Druckdialog zeigt für WPF-Programme keine Vorschau
/// („Diese App unterstützt keine Vorschau“), deshalb wählt man hier Drucker, Ausrichtung,
/// Größe und Kopien und sieht das Blatt, bevor gedruckt wird.
/// </summary>
public sealed class PrintPreviewWindow : Window
{
    private readonly BitmapSource _image;
    private readonly string _jobTitle;
    private readonly ComboBox _printerBox = new() { MinWidth = 240 };
    private readonly ComboBox _orientationBox = new();
    private readonly ComboBox _scaleBox = new();
    private readonly TextBox _copiesBox = new() { Text = "1", Width = 48, HorizontalContentAlignment = HorizontalAlignment.Right };
    private readonly Canvas _page = new() { Background = Brushes.White };
    private readonly Image _pageImage = new() { Stretch = Stretch.Fill };
    private readonly TextBlock _info = new() { Foreground = SystemColors.GrayTextBrush, Margin = new Thickness(0, 8, 0, 0), TextWrapping = TextWrapping.Wrap };
    private readonly Button _printButton = new() { Content = "Drucken", IsDefault = true, Padding = new Thickness(18, 4, 18, 4), FontWeight = FontWeights.Bold };
    private readonly List<PrintQueue> _queues = new();
    /// <summary>Bleibt offen, solange das Fenster lebt — die Druckwarteschlangen hängen daran.</summary>
    private LocalPrintServer? _server;
    /// <summary>Druckeinstellungen je Drucker (Papier, Duplex, Farbe …), ggf. aus „Weitere Einstellungen…“.</summary>
    private readonly Dictionary<string, PrintTicket> _tickets = new();

    public PrintPreviewWindow(BitmapSource image, string jobTitle)
    {
        _image = image;
        _jobTitle = jobTitle;
        Title = "Drucken – Vorschau";
        Width = 900;
        Height = 620;
        MinWidth = 640;
        MinHeight = 420;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        ShowInTaskbar = false;
        Background = SystemColors.ControlBrush;
        try { Icon = BitmapFrame.Create(new Uri("pack://application:,,,/Assets/hasishot.ico")); } catch { /* optional */ }

        _pageImage.Source = image;
        RenderOptions.SetBitmapScalingMode(_pageImage, BitmapScalingMode.HighQuality);
        _page.Children.Add(_pageImage);
        _page.Effect = new DropShadowEffect { BlurRadius = 18, ShadowDepth = 3, Opacity = 0.35 };

        foreach (var text in new[] { "Automatisch (nach Bild)", "Hochformat", "Querformat" }) _orientationBox.Items.Add(text);
        _orientationBox.SelectedIndex = 0;
        foreach (var text in new[] { "Originalgröße (verkleinert, wenn zu groß)", "Seite füllen" }) _scaleBox.Items.Add(text);
        _scaleBox.SelectedIndex = 0;

        LoadPrinters();

        _printerBox.SelectionChanged += (_, _) => UpdatePreview();
        _orientationBox.SelectionChanged += (_, _) => UpdatePreview();
        _scaleBox.SelectionChanged += (_, _) => UpdatePreview();
        _copiesBox.PreviewTextInput += (_, e) => e.Handled = !e.Text.All(char.IsDigit);
        _copiesBox.LostFocus += (_, _) => _copiesBox.Text = Copies.ToString();

        // Links: Einstellungen
        var settings = new StackPanel { Width = 280, Margin = new Thickness(16, 16, 8, 16) };
        settings.Children.Add(Label("Drucker"));
        settings.Children.Add(_printerBox);
        var more = new Button { Content = "Weitere Einstellungen…", HorizontalAlignment = HorizontalAlignment.Left, Margin = new Thickness(0, 6, 0, 0), Padding = new Thickness(8, 2, 8, 2), ToolTip = "Windows-Druckdialog: Papier, Duplex, Farbe, Druckereigenschaften" };
        more.Click += (_, _) => MoreSettings();
        settings.Children.Add(more);
        settings.Children.Add(Label("Ausrichtung"));
        settings.Children.Add(_orientationBox);
        settings.Children.Add(Label("Größe"));
        settings.Children.Add(_scaleBox);
        settings.Children.Add(Label("Kopien"));
        settings.Children.Add(_copiesBox);
        settings.Children.Add(_info);

        // Rechts: das Blatt
        var preview = new Border
        {
            Background = new SolidColorBrush(Color.FromRgb(0xD8, 0xDB, 0xE0)),
            Padding = new Thickness(24),
            Margin = new Thickness(8, 16, 16, 0),
            Child = new Viewbox { Stretch = Stretch.Uniform, Child = _page },
        };

        // Unten: Knöpfe
        var cancel = new Button { Content = "Abbrechen", IsCancel = true, Padding = new Thickness(14, 4, 14, 4), Margin = new Thickness(0, 0, 8, 0) };
        _printButton.Click += (_, _) => PrintNow();
        var buttons = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right, Margin = new Thickness(16, 12, 16, 16) };
        buttons.Children.Add(cancel);
        buttons.Children.Add(_printButton);

        var root = new DockPanel();
        DockPanel.SetDock(buttons, Dock.Bottom);
        root.Children.Add(buttons);
        DockPanel.SetDock(settings, Dock.Left);
        root.Children.Add(settings);
        root.Children.Add(preview);
        Content = root;

        PreviewKeyDown += (_, e) =>
        {
            if (e.Key == Key.P && Keyboard.Modifiers.HasFlag(ModifierKeys.Control)) { PrintNow(); e.Handled = true; }
        };

        UpdatePreview();
    }

    private static TextBlock Label(string text) => new() { Text = text, FontWeight = FontWeights.SemiBold, Margin = new Thickness(0, 12, 0, 4) };

    private int Copies => int.TryParse(_copiesBox.Text, out var n) ? Math.Clamp(n, 1, 99) : 1;

    private PrintOrientation ChosenOrientation => _orientationBox.SelectedIndex switch
    {
        1 => PrintOrientation.Portrait,
        2 => PrintOrientation.Landscape,
        _ => PrintOrientation.Auto,
    };

    private PrintScale ChosenScale => _scaleBox.SelectedIndex == 1 ? PrintScale.FitPage : PrintScale.Original;

    private PrintQueue? SelectedQueue => _printerBox.SelectedIndex >= 0 && _printerBox.SelectedIndex < _queues.Count ? _queues[_printerBox.SelectedIndex] : null;

    private void LoadPrinters()
    {
        try
        {
            var server = _server = new LocalPrintServer();
            string? defaultName = null;
            try { defaultName = LocalPrintServer.GetDefaultPrintQueue()?.FullName; } catch { /* kein Standarddrucker */ }
            var queues = server.GetPrintQueues(new[] { EnumeratedPrintQueueTypes.Local, EnumeratedPrintQueueTypes.Connections });
            foreach (var queue in queues.OrderBy(q => q.FullName, StringComparer.CurrentCultureIgnoreCase))
            {
                _queues.Add(queue);
                _printerBox.Items.Add(queue.FullName);
            }
            var index = _queues.FindIndex(q => q.FullName == defaultName);
            _printerBox.SelectedIndex = index >= 0 ? index : (_queues.Count > 0 ? 0 : -1);
        }
        catch (Exception ex)
        {
            _info.Text = $"Drucker konnten nicht gelesen werden: {ex.Message}";
        }
        if (_queues.Count == 0)
        {
            _printerBox.Items.Add("Kein Drucker gefunden");
            _printerBox.SelectedIndex = 0;
            _printerBox.IsEnabled = false;
        }
    }

    /// <summary>Aktuelle Einstellungen des Druckers (eigene Änderungen, sonst die des Benutzers bzw. Standard).</summary>
    private PrintTicket? TicketFor(PrintQueue queue)
    {
        if (_tickets.TryGetValue(queue.FullName, out var t)) return t;
        try
        {
            var ticket = (queue.UserPrintTicket ?? queue.DefaultPrintTicket)?.Clone();
            if (ticket != null) _tickets[queue.FullName] = ticket;
            return ticket;
        }
        catch
        {
            return null;
        }
    }

    private (double Width, double Height, string Name) Paper()
    {
        var queue = SelectedQueue;
        var size = queue == null ? null : TicketFor(queue)?.PageMediaSize;
        if (size?.Width is double w && size.Height is double h && w > 0 && h > 0)
        {
            var name = size.PageMediaSizeName is { } n && n != PageMediaSizeName.Unknown
                ? n.ToString().Replace("ISO", "").Replace("NorthAmerica", "")
                : $"{w / 96 * 25.4:0} × {h / 96 * 25.4:0} mm";
            return (w, h, name);
        }
        return (PrintLayout.A4Width, PrintLayout.A4Height, "A4");
    }

    private PrintLayout.Result Layout()
    {
        var (w, h, _) = Paper();
        return PrintLayout.Compute(_image.PixelWidth, _image.PixelHeight, w, h, ChosenOrientation, ChosenScale);
    }

    private void UpdatePreview()
    {
        var layout = Layout();
        _page.Width = layout.PageWidth;
        _page.Height = layout.PageHeight;
        Canvas.SetLeft(_pageImage, layout.X);
        Canvas.SetTop(_pageImage, layout.Y);
        _pageImage.Width = layout.Width;
        _pageImage.Height = layout.Height;
        var queue = SelectedQueue;
        _printButton.IsEnabled = queue != null;
        if (queue == null) return;
        var paper = Paper().Name;
        var mm = $"{layout.Width / 96 * 25.4:0} × {layout.Height / 96 * 25.4:0} mm";
        _info.Text = $"{paper} · {(layout.Landscape ? "Querformat" : "Hochformat")} · Bild {mm} ({layout.Scale * 100:0} %)";
    }

    /// <summary>Windows-Druckdialog für Druckereigenschaften; das Ergebnis fließt in die Vorschau zurück.</summary>
    private void MoreSettings()
    {
        var queue = SelectedQueue;
        if (queue == null) return;
        var dialog = new PrintDialog { PrintQueue = queue, UserPageRangeEnabled = false };
        if (TicketFor(queue) is { } ticket) dialog.PrintTicket = ticket.Clone();
        if (dialog.ShowDialog() != true) return;

        var chosen = dialog.PrintQueue ?? queue;
        var index = _queues.FindIndex(q => q.FullName == chosen.FullName);
        if (index < 0) { _queues.Add(chosen); _printerBox.Items.Add(chosen.FullName); index = _queues.Count - 1; }
        _tickets[chosen.FullName] = dialog.PrintTicket.Clone();
        if (dialog.PrintTicket.CopyCount is int copies && copies > 0) _copiesBox.Text = copies.ToString();
        if (dialog.PrintTicket.PageOrientation is PageOrientation o && o != PageOrientation.Unknown)
            _orientationBox.SelectedIndex = o is PageOrientation.Landscape or PageOrientation.ReverseLandscape ? 2 : 1;
        _printerBox.SelectedIndex = index;
        UpdatePreview();
    }

    private void PrintNow()
    {
        var queue = SelectedQueue;
        if (queue == null) return;
        var layout = Layout();
        try
        {
            var ticket = TicketFor(queue)?.Clone() ?? new PrintTicket();
            ticket.PageOrientation = layout.Landscape ? PageOrientation.Landscape : PageOrientation.Portrait;
            ticket.CopyCount = Copies;
            var dialog = new PrintDialog { PrintQueue = queue, PrintTicket = ticket };

            var visual = new DrawingVisual();
            using (var dc = visual.RenderOpen())
                dc.DrawImage(_image, new Rect(layout.X, layout.Y, layout.Width, layout.Height));
            dialog.PrintVisual(visual, _jobTitle);
            DialogResult = true;
        }
        catch (Exception ex)
        {
            MessageBox.Show(this, ex.Message, "Drucken fehlgeschlagen", MessageBoxButton.OK, MessageBoxImage.Error);
        }
    }

    protected override void OnClosed(EventArgs e)
    {
        base.OnClosed(e);
        foreach (var queue in _queues) { try { queue.Dispose(); } catch { } }
        try { _server?.Dispose(); } catch { }
    }
}
