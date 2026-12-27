using System;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using WF = System.Windows.Forms;

namespace HasiShot.App;

public sealed class SettingsWindow : Window
{
    private readonly Settings _s = Settings.Current;
    private readonly TextBlock _folderLabel = new() { VerticalAlignment = VerticalAlignment.Center, TextTrimming = TextTrimming.CharacterEllipsis };

    public SettingsWindow()
    {
        Title = "HasiShot – Einstellungen";
        Width = 560; SizeToContent = SizeToContent.Height;
        ResizeMode = ResizeMode.NoResize;
        WindowStartupLocation = WindowStartupLocation.CenterScreen;
        Content = BuildForm();
    }

    private UIElement BuildForm()
    {
        var grid = new Grid { Margin = new Thickness(20) };
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

        var region = new HotKeyRecorder(_s.HotkeyRegion); region.Changed += v => { _s.HotkeyRegion = v; _s.Save(); };
        var regionAlt = new HotKeyRecorder(_s.HotkeyRegionAlt); regionAlt.Changed += v => { _s.HotkeyRegionAlt = v; _s.Save(); };
        var full = new HotKeyRecorder(_s.HotkeyFullScreen); full.Changed += v => { _s.HotkeyFullScreen = v; _s.Save(); };
        var hotkeys = new StackPanel();
        hotkeys.Children.Add(Row(Label("Bereich"), region));
        hotkeys.Children.Add(Row(Label("Bereich (alternativ)"), regionAlt));
        hotkeys.Children.Add(Row(Label("Ganzer Bildschirm"), full));
        var record = new HotKeyRecorder(_s.HotkeyRecord); record.Changed += v => { _s.HotkeyRecord = v; _s.Save(); };
        hotkeys.Children.Add(Row(Label("Video-Aufnahme"), record));
        hotkeys.Children.Add(new TextBlock { Text = "Feld anklicken, dann Kombination drücken. Esc = abbrechen, Entf = Kürzel entfernen.", Foreground = SystemColors.GrayTextBrush, FontSize = 11, Margin = new Thickness(0, 4, 0, 0) });
        AddRow(grid, "Tastenkürzel", hotkeys);
        AddRow(grid, "Zwischenablage", Check("Nach der Auswahl sofort in die Zwischenablage (wie Snipping Tool)", _s.CopyOnCapture, v => { _s.CopyOnCapture = v; _s.Save(); }));

        UpdateFolderLabel();
        var choose = new Button { Content = "Ändern…", Padding = new Thickness(8, 2, 8, 2), Margin = new Thickness(8, 0, 0, 0) };
        choose.Click += (_, _) =>
        {
            using var dlg = new WF.FolderBrowserDialog { SelectedPath = _s.ResolvedSaveFolder, Description = "Ordner für Screenshots" };
            if (dlg.ShowDialog() == WF.DialogResult.OK) { _s.SaveFolder = dlg.SelectedPath; _s.Save(); UpdateFolderLabel(); }
        };
        var reset = new Button { Content = "Standard", Padding = new Thickness(8, 2, 8, 2), Margin = new Thickness(6, 0, 0, 0) };
        reset.Click += (_, _) => { _s.SaveFolder = null; _s.Save(); UpdateFolderLabel(); };
        var folderRow = new DockPanel();
        DockPanel.SetDock(reset, Dock.Right); DockPanel.SetDock(choose, Dock.Right);
        folderRow.Children.Add(reset); folderRow.Children.Add(choose); folderRow.Children.Add(_folderLabel);
        AddRow(grid, "Speicherordner", folderRow);

        var color = new ComboBox { ItemsSource = Palette.Colors.Select(c => c.Name).ToList(), SelectedIndex = _s.DefaultColorIndex, Width = 110 };
        color.SelectionChanged += (_, _) => { _s.DefaultColorIndex = color.SelectedIndex; _s.Save(); };
        var width = new ComboBox { ItemsSource = Palette.LineWidths.Select(w => $"{w} px").ToList(), SelectedIndex = _s.DefaultWidthIndex, Width = 80, Margin = new Thickness(8, 0, 0, 0) };
        width.SelectionChanged += (_, _) => { _s.DefaultWidthIndex = width.SelectedIndex; _s.Save(); };
        AddRow(grid, "Standard", Row(new TextBlock { Text = "Farbe", VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 6, 0) }, color,
            new TextBlock { Text = "Stärke", VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(12, 0, 0, 0) }, width));

        var wmOn = Check("Wasserzeichen unten rechts", _s.WatermarkEnabled, v => { _s.WatermarkEnabled = v; _s.Save(); });
        var wmText = new TextBox { Text = _s.WatermarkText, MinWidth = 260, Background = System.Windows.Media.Brushes.Transparent };
        var wmPlaceholder = new TextBlock
        {
            Text = HasiShot.Core.WatermarkDefaults.Placeholder,
            Foreground = SystemColors.GrayTextBrush,
            Margin = new Thickness(5, 3, 4, 0),
            IsHitTestVisible = false,
            Visibility = string.IsNullOrEmpty(_s.WatermarkText) ? Visibility.Visible : Visibility.Collapsed,
        };
        wmText.TextChanged += (_, _) =>
        {
            wmPlaceholder.Visibility = string.IsNullOrEmpty(wmText.Text) ? Visibility.Visible : Visibility.Collapsed;
            _s.WatermarkText = wmText.Text;
            _s.Save();
        };
        var wmInput = new Grid { MinWidth = 260, Background = SystemColors.WindowBrush };
        wmInput.Children.Add(wmPlaceholder);
        wmInput.Children.Add(wmText);
        var wmDate = Check("mit Datum", _s.WatermarkDate, v => { _s.WatermarkDate = v; _s.Save(); });
        wmDate.Margin = new Thickness(10, 0, 0, 0);
        var wmStack = new StackPanel();
        wmStack.Children.Add(wmOn);
        wmStack.Children.Add(Row(wmInput, wmDate));
        AddRow(grid, "Wasserzeichen", wmStack);

        var autostart = Check("HasiShot beim Anmelden starten", Settings.Autostart, v => { try { Settings.Autostart = v; } catch { } });
        AddRow(grid, "Autostart", autostart);
        AddRow(grid, "Stempel", BuildStampTable());
        return grid;
    }

    /// <summary>Tabelle der eigenen Stempel: Text, Farbe, Datum. Jede Änderung wird sofort gespeichert.</summary>
    private UIElement BuildStampTable()
    {
        var rows = new System.Collections.ObjectModel.ObservableCollection<StampDefinition>(_s.Stamps);
        var grid = new DataGrid
        {
            ItemsSource = rows, AutoGenerateColumns = false, CanUserAddRows = false, CanUserDeleteRows = true,
            CanUserResizeRows = false, CanUserReorderColumns = false, CanUserSortColumns = false, HeadersVisibility = DataGridHeadersVisibility.Column,
            Height = 130, SelectionMode = DataGridSelectionMode.Single, RowHeaderWidth = 0,
        };
        grid.Columns.Add(new DataGridTextColumn { Header = "Text", Binding = new System.Windows.Data.Binding("Text") { UpdateSourceTrigger = System.Windows.Data.UpdateSourceTrigger.PropertyChanged }, Width = new DataGridLength(1, DataGridLengthUnitType.Star) });
        var swatch = new FrameworkElementFactory(typeof(Button));
        swatch.SetBinding(Button.BackgroundProperty, new System.Windows.Data.Binding("Brush"));
        swatch.SetValue(Button.WidthProperty, 48.0);
        swatch.SetValue(Button.HeightProperty, 18.0);
        swatch.SetValue(Button.MarginProperty, new Thickness(4, 1, 4, 1));
        swatch.SetValue(Button.ToolTipProperty, "Farbe frei wählen");
        swatch.AddHandler(Button.ClickEvent, new RoutedEventHandler((sender, _) =>
        {
            if (sender is not Button b || b.DataContext is not StampDefinition def) return;
            var c = def.Color;
            using var dlg = new WF.ColorDialog { Color = System.Drawing.Color.FromArgb(c.R, c.G, c.B), FullOpen = true, AnyColor = true };
            if (dlg.ShowDialog() != WF.DialogResult.OK) return;
            def.Color = new HasiShot.Core.Rgb(dlg.Color.R, dlg.Color.G, dlg.Color.B);
            grid.Items.Refresh();
            Persist();
        }));
        grid.Columns.Add(new DataGridTemplateColumn { Header = "Farbe", CellTemplate = new DataTemplate { VisualTree = swatch }, Width = 70 });
        grid.Columns.Add(new DataGridCheckBoxColumn { Header = "mit Datum", Binding = new System.Windows.Data.Binding("WithDate") { UpdateSourceTrigger = System.Windows.Data.UpdateSourceTrigger.PropertyChanged }, Width = 85 });
        void Persist() { _s.Stamps = rows.ToList(); _s.Save(); }
        grid.CellEditEnding += (_, _) => Dispatcher.BeginInvoke(Persist);
        rows.CollectionChanged += (_, _) => Persist();

        var add = new Button { Content = "+", Width = 28, Margin = new Thickness(0, 6, 4, 0), ToolTip = "Neuen Stempel anlegen" };
        add.Click += (_, _) =>
        {
            var neu = new StampDefinition { Text = "NEU", ColorName = Palette.Colors[Math.Clamp(_s.DefaultColorIndex, 0, Palette.Colors.Length - 1)].Name };
            rows.Add(neu);
            grid.SelectedItem = neu;
            grid.CurrentCell = new DataGridCellInfo(neu, grid.Columns[0]);
            grid.BeginEdit();
        };
        var remove = new Button { Content = "−", Width = 28, Margin = new Thickness(0, 6, 8, 0), ToolTip = "Markierten Stempel löschen" };
        remove.Click += (_, _) => { if (grid.SelectedItem is StampDefinition sel) rows.Remove(sel); };
        var hint = new TextBlock { Text = "Im Editor: Taste S oder Liste neben den Werkzeugen.", Foreground = SystemColors.GrayTextBrush, FontSize = 11, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 6, 0, 0) };
        var stack = new StackPanel();
        stack.Children.Add(grid);
        stack.Children.Add(Row(add, remove, hint));
        return stack;
    }

    private static TextBlock Label(string text) => new() { Text = text, Width = 140, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 0, 4) };

    private static CheckBox Check(string text, bool value, Action<bool> onChange)
    {
        var cb = new CheckBox { Content = text, IsChecked = value, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 12, 0) };
        cb.Checked += (_, _) => onChange(true);
        cb.Unchecked += (_, _) => onChange(false);
        return cb;
    }

    private static StackPanel Row(params UIElement[] children)
    {
        var p = new StackPanel { Orientation = Orientation.Horizontal };
        foreach (var c in children) p.Children.Add(c);
        return p;
    }

    private static void AddRow(Grid grid, string label, UIElement content)
    {
        int row = grid.RowDefinitions.Count;
        grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        var l = new TextBlock { Text = label, FontWeight = FontWeights.Bold, Margin = new Thickness(0, 4, 14, 12), VerticalAlignment = VerticalAlignment.Top };
        Grid.SetRow(l, row); Grid.SetColumn(l, 0);
        var c = content as FrameworkElement ?? new ContentControl { Content = content };
        c.Margin = new Thickness(0, 0, 0, 12);
        Grid.SetRow(c, row); Grid.SetColumn(c, 1);
        grid.Children.Add(l); grid.Children.Add(c);
    }

    private void UpdateFolderLabel() => _folderLabel.Text = _s.ResolvedSaveFolder;
}
