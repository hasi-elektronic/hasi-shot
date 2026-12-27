using System;
using System.Collections.Generic;
using System.Collections.ObjectModel;
using System.IO;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using HasiShot.Core;

namespace HasiShot.App;

/// <summary>Fenster „Anleitung“: Schritte ordnen, beschriften, als PDF ausgeben.</summary>
public sealed class GuideWindow : Window
{
    private sealed class Row
    {
        public GuideStep Step { get; init; } = new();
        public BitmapSource? Thumbnail { get; init; }
        public int Number { get; set; }
    }

    private readonly GuideStorage _storage;
    private Guide _guide;
    private readonly TextBox _title = new() { MinWidth = 420 };
    private readonly TextBox _customer = new() { MinWidth = 420 };
    private readonly ListView _list = new();
    private readonly TextBlock _count = new() { VerticalAlignment = VerticalAlignment.Center, Foreground = SystemColors.GrayTextBrush, Margin = new Thickness(0, 0, 10, 0) };
    private readonly ObservableCollection<Row> _rows = new();

    public GuideWindow(GuideStorage storage)
    {
        _storage = storage;
        _guide = storage.Load();
        Title = "HasiShot – Anleitung";
        Width = 760; Height = 600; MinWidth = 620; MinHeight = 420;
        WindowStartupLocation = WindowStartupLocation.CenterScreen;
        Content = Build();
        Reload();
    }

    private UIElement Build()
    {
        var root = new DockPanel { Margin = new Thickness(16) };

        var form = new Grid { Margin = new Thickness(0, 0, 0, 8) };
        form.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        form.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        form.RowDefinitions.Add(new RowDefinition()); form.RowDefinitions.Add(new RowDefinition());
        _title.Text = _guide.Title; _customer.Text = _guide.Customer;
        _title.TextChanged += (_, _) => Persist();
        _customer.TextChanged += (_, _) => Persist();
        AddFormRow(form, 0, "Titel", _title);
        AddFormRow(form, 1, "Kunde", _customer);
        DockPanel.SetDock(form, Dock.Top);
        root.Children.Add(form);

        var hint = new TextBlock { Text = "Schritte sammelst du im Editor mit „Schritt +“. Beschreibung direkt in der Liste bearbeiten.", Foreground = SystemColors.GrayTextBrush, FontSize = 11, Margin = new Thickness(0, 0, 0, 8) };
        DockPanel.SetDock(hint, Dock.Top);
        root.Children.Add(hint);

        var buttons = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 10, 0, 0) };
        buttons.Children.Add(Btn("↑ Nach oben", () => Move(-1)));
        buttons.Children.Add(Btn("↓ Nach unten", () => Move(1)));
        buttons.Children.Add(Btn("Entfernen", RemoveSelected));
        buttons.Children.Add(Btn("Bilder hinzufügen…", AddFromFiles));
        buttons.Children.Add(Btn("Neue Anleitung", ClearGuide));
        var export = Btn("PDF erstellen…", ExportPdf); export.IsDefault = true; export.FontWeight = FontWeights.Bold;
        var right = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right };
        right.Children.Add(_count); right.Children.Add(export);
        var bar = new DockPanel();
        DockPanel.SetDock(right, Dock.Right);
        bar.Children.Add(right); bar.Children.Add(buttons);
        DockPanel.SetDock(bar, Dock.Bottom);
        root.Children.Add(bar);

        var grid = new GridView();
        grid.Columns.Add(new GridViewColumn { Header = "", Width = 130, CellTemplate = ThumbTemplate() });
        grid.Columns.Add(new GridViewColumn { Header = "Nr.", Width = 45, DisplayMemberBinding = new System.Windows.Data.Binding("Number") });
        grid.Columns.Add(new GridViewColumn { Header = "Beschreibung (eine Zeile)", Width = 480, CellTemplate = CaptionTemplate() });
        _list.View = grid;
        _list.ItemsSource = _rows;
        root.Children.Add(_list);
        return root;
    }

    private static void AddFormRow(Grid grid, int row, string label, UIElement content)
    {
        var l = new TextBlock { Text = label, FontWeight = FontWeights.Bold, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 10, 6) };
        Grid.SetRow(l, row); Grid.SetColumn(l, 0);
        var c = (FrameworkElement)content; c.Margin = new Thickness(0, 0, 0, 6);
        Grid.SetRow(c, row); Grid.SetColumn(c, 1);
        grid.Children.Add(l); grid.Children.Add(c);
    }

    private static Button Btn(string text, Action action)
    {
        var b = new Button { Content = text, Padding = new Thickness(10, 4, 10, 4), Margin = new Thickness(0, 0, 6, 0) };
        b.Click += (_, _) => action();
        return b;
    }

    private static DataTemplate ThumbTemplate()
    {
        var factory = new FrameworkElementFactory(typeof(Image));
        factory.SetBinding(Image.SourceProperty, new System.Windows.Data.Binding("Thumbnail"));
        factory.SetValue(Image.HeightProperty, 70.0);
        factory.SetValue(Image.StretchProperty, Stretch.Uniform);
        factory.SetValue(FrameworkElement.MarginProperty, new Thickness(0, 3, 0, 3));
        return new DataTemplate { VisualTree = factory };
    }

    private DataTemplate CaptionTemplate()
    {
        var factory = new FrameworkElementFactory(typeof(TextBox));
        factory.SetBinding(TextBox.TextProperty, new System.Windows.Data.Binding("Step.Caption") { UpdateSourceTrigger = System.Windows.Data.UpdateSourceTrigger.PropertyChanged, Mode = System.Windows.Data.BindingMode.TwoWay });
        factory.SetValue(TextBox.BorderThicknessProperty, new Thickness(0));
        factory.SetValue(TextBox.BackgroundProperty, Brushes.Transparent);
        factory.SetValue(FrameworkElement.VerticalAlignmentProperty, VerticalAlignment.Center);
        factory.AddHandler(TextBox.TextChangedEvent, new TextChangedEventHandler((_, _) => Persist()));
        return new DataTemplate { VisualTree = factory };
    }

    public void Reload()
    {
        _guide = _storage.Load();
        _title.Text = _guide.Title; _customer.Text = _guide.Customer;
        _rows.Clear();
        int n = 1;
        foreach (var step in _guide.Steps)
        {
            BitmapSource? thumb = null;
            try
            {
                var bmp = new BitmapImage();
                bmp.BeginInit(); bmp.UriSource = new Uri(_storage.ImagePath(step)); bmp.DecodePixelWidth = 260; bmp.CacheOption = BitmapCacheOption.OnLoad; bmp.EndInit(); bmp.Freeze();
                thumb = bmp;
            }
            catch { }
            _rows.Add(new Row { Step = step, Thumbnail = thumb, Number = n++ });
        }
        _count.Text = $"{_guide.Steps.Count} Schritt{(_guide.Steps.Count == 1 ? "" : "e")}";
    }

    private void Persist()
    {
        _guide.Title = _title.Text; _guide.Customer = _customer.Text;
        _storage.Save(_guide);
    }

    private void Move(int delta)
    {
        int i = _list.SelectedIndex, j = i + delta;
        if (i < 0 || j < 0 || j >= _guide.Steps.Count) return;
        (_guide.Steps[i], _guide.Steps[j]) = (_guide.Steps[j], _guide.Steps[i]);
        Persist(); Reload(); _list.SelectedIndex = j;
    }

    private void RemoveSelected()
    {
        int i = _list.SelectedIndex;
        if (i < 0) return;
        _guide.Steps.RemoveAt(i);
        Persist(); _storage.RemoveOrphans(_guide); Reload();
    }

    private void AddFromFiles()
    {
        var dlg = new Microsoft.Win32.OpenFileDialog { Filter = "Bilder (*.png;*.jpg;*.jpeg)|*.png;*.jpg;*.jpeg", Multiselect = true, InitialDirectory = _storage.BaseDirectory };
        if (dlg.ShowDialog() != true) return;
        foreach (var file in dlg.FileNames)
        {
            try
            {
                var frame = BitmapFrame.Create(new Uri(file), BitmapCreateOptions.None, BitmapCacheOption.OnLoad);
                _guide.Steps.Add(_storage.AddImage(Exporter.PngBytes(frame), ""));
            }
            catch { }
        }
        Persist(); Reload();
    }

    private void ClearGuide()
    {
        if (MessageBox.Show($"Alle {_guide.Steps.Count} Schritte entfernen und neu beginnen?", "Neue Anleitung", MessageBoxButton.OKCancel, MessageBoxImage.Question) != MessageBoxResult.OK) return;
        _guide = new Guide();
        _title.Text = ""; _customer.Text = "";
        Persist(); _storage.RemoveOrphans(_guide); Reload();
    }

    private void ExportPdf()
    {
        Persist();
        if (_guide.Steps.Count == 0) { MessageBox.Show("Noch keine Schritte. Im Editor „Schritt +“ verwenden oder Bilder hinzufügen.", "HasiShot"); return; }
        var safeTitle = string.Concat(_guide.Title.Split(Path.GetInvalidFileNameChars())).Trim();
        var dlg = new Microsoft.Win32.SaveFileDialog
        {
            Filter = "PDF (*.pdf)|*.pdf", DefaultExt = ".pdf", InitialDirectory = _storage.BaseDirectory,
            FileName = $"Anleitung {(safeTitle.Length == 0 ? "" : safeTitle + " ")}{DateTime.Now:yyyy-MM-dd}.pdf",
        };
        if (dlg.ShowDialog() != true) return;
        try
        {
            File.WriteAllBytes(dlg.FileName, GuideExporter.Pdf(_guide, _storage));
            try { Clipboard.SetFileDropList(new System.Collections.Specialized.StringCollection { dlg.FileName }); } catch { }
            System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(dlg.FileName) { UseShellExecute = true });
        }
        catch (Exception ex)
        {
            MessageBox.Show(ex.Message, "PDF konnte nicht erstellt werden", MessageBoxButton.OK, MessageBoxImage.Error);
        }
    }
}

/// <summary>Baut das PDF aus Anleitung + Bilddateien (JPEG-Konvertierung, Logo, Untertitel).</summary>
public static class GuideExporter
{
    public static byte[] Pdf(Guide guide, GuideStorage storage)
    {
        var steps = new List<PdfWriter.Step>();
        foreach (var step in guide.Steps)
        {
            try { steps.Add(new PdfWriter.Step(step.Caption, Jpeg(BitmapFrame.Create(new Uri(storage.ImagePath(step)), BitmapCreateOptions.None, BitmapCacheOption.OnLoad)))); }
            catch { }
        }
        var customer = guide.Customer.Trim();
        var subtitle = (customer.Length == 0 ? "" : $"Kunde: {customer} · ") + DateTime.Now.ToString("dd.MM.yyyy");
        var footer = HasiShot.Core.WatermarkDefaults.GuideFooter(Settings.Current.WatermarkText);
        return PdfWriter.Render(new PdfWriter.Document(guide.Title, subtitle, footer, null, steps));
    }

    public static PdfWriter.Image Jpeg(BitmapSource source)
    {
        // Transparenz auf Weiß legen, damit JPEG keine schwarzen Ecken bekommt
        var visual = new DrawingVisual();
        using (var dc = visual.RenderOpen())
        {
            dc.DrawRectangle(Brushes.White, null, new Rect(0, 0, source.PixelWidth, source.PixelHeight));
            dc.DrawImage(source, new Rect(0, 0, source.PixelWidth, source.PixelHeight));
        }
        var flat = new RenderTargetBitmap(source.PixelWidth, source.PixelHeight, 96, 96, PixelFormats.Pbgra32);
        flat.Render(visual);
        var encoder = new JpegBitmapEncoder { QualityLevel = 85 };
        encoder.Frames.Add(BitmapFrame.Create(flat));
        using var ms = new MemoryStream();
        encoder.Save(ms);
        return new PdfWriter.Image(ms.ToArray(), source.PixelWidth, source.PixelHeight);
    }

    private static PdfWriter.Image? Logo()
    {
        try
        {
            var decoder = new IconBitmapDecoder(new Uri("pack://application:,,,/Assets/hasishot.ico"), BitmapCreateOptions.None, BitmapCacheOption.OnLoad);
            var frame = decoder.Frames.OrderByDescending(f => f.PixelWidth).First();
            return Jpeg(frame);
        }
        catch { return null; }
    }
}
