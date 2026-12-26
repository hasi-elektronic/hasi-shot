using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Shapes;
using HasiShot.Core;

namespace HasiShot.App;

public sealed class EditorWindow : Window
{
    private BitmapSource _base;
    private readonly AnnotationStore _store;
    private readonly string? _watermark;
    private readonly Stack<(BitmapSource Image, List<Annotation> Annotations)> _cropHistory = new();
    private bool _lastActionWasCrop;
    private readonly Grid _stage = new() { HorizontalAlignment = HorizontalAlignment.Center, Margin = new Thickness(8, 8, 8, 0) };
    private readonly CanvasElement _canvas;
    private readonly Canvas _textLayer = new();
    private readonly Func<EditorResult, bool> _completion;
    private readonly Dictionary<Tool, ToggleButton> _toolButtons = new();
    private Button? _undoButton;
    private Button? _redoButton;
    private ComboBox? _stampBox;
    private TextBox? _textBox;
    private Pt _textOrigin;
    private bool _finished;
    // Text scannen
    private OcrResult? _ocrCache;
    private Border? _textBar;
    private TextBlock? _textStatus;
    private ToggleButton? _textButton;
    private readonly List<Button> _textNeedsResult = new();
    private readonly List<Button> _textNeedsSelection = new();

    /// <summary>Aktuelle Annotationen (für „Letzten Screenshot bearbeiten“).</summary>
    public IReadOnlyList<Annotation> Annotations => _store.Annotations;

    public EditorWindow(BitmapSource image, IReadOnlyList<Annotation> annotations, string? watermark, Func<EditorResult, bool> completion)
    {
        _base = image;
        _completion = completion;
        _watermark = watermark;
        _store = new AnnotationStore(annotations);
        Title = "HasiShot";
        ResizeMode = ResizeMode.NoResize;
        SizeToContent = SizeToContent.WidthAndHeight;
        WindowStartupLocation = WindowStartupLocation.CenterScreen;
        Background = SystemColors.ControlBrush;
        try { Icon = BitmapFrame.Create(new Uri("pack://application:,,,/Assets/hasishot.ico")); } catch { /* Icon ist optional */ }

        _canvas = new CanvasElement(image, _store) { Watermark = watermark };
        var s = Settings.Current;
        _canvas.Stroke = new StrokeStyle(Palette.Colors[Math.Clamp(s.DefaultColorIndex, 0, Palette.Colors.Length - 1)].Color,
            Palette.LineWidths[Math.Clamp(s.DefaultWidthIndex, 0, Palette.LineWidths.Length - 1)]);
        _canvas.Stamp = s.Stamps.FirstOrDefault();
        ApplyZoom();
        _canvas.Changed += () => { _lastActionWasCrop = false; Refresh(); };
        _canvas.TextRequested += BeginText;
        _canvas.CropRequested += ApplyCrop;
        _canvas.PreviewMouseLeftButtonDown += (_, _) => CommitText();

        _stage.Children.Add(_canvas);
        _stage.Children.Add(_textLayer);

        var toolbar = BuildToolbar();
        _textBar = BuildTextBar();
        _canvas.TextSelectionChanged += UpdateTextBar;
        var dock = new DockPanel();
        DockPanel.SetDock(toolbar, Dock.Bottom);
        dock.Children.Add(toolbar);
        DockPanel.SetDock(_textBar, Dock.Top);
        dock.Children.Add(_textBar);
        dock.Children.Add(_stage);
        Content = dock;

        PreviewKeyDown += OnPreviewKeyDown;
        Closing += (_, _) =>
        {
            if (_finished) return;
            _finished = true;
            _completion(new EditorResult.Cancel());
        };
        Loaded += (_, _) => _canvas.Focus();
        Settings.Changed += OnSettingsChanged;
        Closed += (_, _) => Settings.Changed -= OnSettingsChanged;
        Refresh();
    }

    private void OnSettingsChanged() => Dispatcher.BeginInvoke(FillStampBox);

    /// <summary>Liste aus den Einstellungen neu aufbauen: ein Eintrag je Stempel.</summary>
    private void FillStampBox()
    {
        if (_stampBox == null) return;
        var stamps = Settings.Current.Stamps;
        _stampBox.ItemsSource = stamps.Select(st => st.ResolvedText).ToList();
        int i = _canvas.Stamp == null ? -1 : stamps.IndexOf(_canvas.Stamp);
        if (i < 0 && stamps.Count > 0) { i = 0; _canvas.Stamp = stamps[0]; }
        _stampBox.SelectedIndex = i;
        _stampBox.IsEnabled = stamps.Count > 0;
        _stampBox.ToolTip = stamps.Count > 0 ? "Stempel wählen (Einstellungen: anlegen und ändern)" : "Keine Stempel – in den Einstellungen anlegen";
    }

    private UIElement BuildToolbar()
    {
        // Bricht auf schmalen Bildschirmen in eine zweite Zeile um, statt aus dem Bild zu laufen.
        var panel = new WrapPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(8, 6, 8, 8), MaxWidth = SystemParameters.WorkArea.Width * 0.95 };

        foreach (var (tool, label, tip) in Tools.All)
        {
            var button = new ToggleButton { Content = label, ToolTip = tip, Margin = new Thickness(0, 0, 2, 0), Padding = new Thickness(8, 3, 8, 3) };
            button.Click += (_, _) => SetTool(tool);
            _toolButtons[tool] = button;
            panel.Children.Add(button);
        }
        _stampBox = new ComboBox { Width = 150, Margin = new Thickness(2, 0, 0, 0), VerticalAlignment = VerticalAlignment.Center };
        _stampBox.SelectionChanged += (_, _) =>
        {
            var stamps = Settings.Current.Stamps;
            if (_stampBox.SelectedIndex < 0 || _stampBox.SelectedIndex >= stamps.Count) return;
            _canvas.Stamp = stamps[_stampBox.SelectedIndex];
            if (IsLoaded) SetTool(Tool.Stamp);
        };
        FillStampBox();
        panel.Children.Add(_stampBox);
        panel.Children.Add(Spacer());

        foreach (var (name, color) in Palette.Colors)
        {
            var swatch = new Ellipse { Width = 16, Height = 16, Fill = Palette.Brush(color), Stroke = Brushes.Gray, StrokeThickness = 1 };
            var button = new Button { Content = swatch, ToolTip = name, Margin = new Thickness(0, 0, 2, 0), Padding = new Thickness(4) };
            button.Click += (_, _) => _canvas.Stroke = _canvas.Stroke with { Color = color };
            panel.Children.Add(button);
        }
        panel.Children.Add(BuildCustomColorButton());
        panel.Children.Add(Spacer());

        foreach (var width in Palette.LineWidths)
        {
            var dot = new Ellipse { Width = width + 3, Height = width + 3, Fill = Brushes.Black };
            var button = new Button { Content = dot, ToolTip = $"Stärke {width} px", Width = 30, Margin = new Thickness(0, 0, 2, 0) };
            button.Click += (_, _) => _canvas.Stroke = _canvas.Stroke with { LineWidth = width };
            panel.Children.Add(button);
        }
        panel.Children.Add(Spacer());

        _undoButton = new Button { Content = "↶", ToolTip = "Widerrufen (Strg+Z)", Width = 32, Margin = new Thickness(0, 0, 2, 0) };
        _undoButton.Click += (_, _) => Undo();
        _redoButton = new Button { Content = "↷", ToolTip = "Wiederholen (Strg+Y)", Width = 32 };
        _redoButton.Click += (_, _) => Redo();
        panel.Children.Add(_undoButton);
        panel.Children.Add(_redoButton);
        panel.Children.Add(Spacer(24));

        var addStep = new Button { Content = "Schritt +", ToolTip = "Als Schritt zur Anleitung hinzufügen (PDF)", Padding = new Thickness(10, 3, 10, 3), Margin = new Thickness(0, 0, 4, 0) };
        addStep.Click += (_, _) => AddStep();
        panel.Children.Add(addStep);
        _textButton = new ToggleButton { Content = "⌕ Text", ToolTip = "Text scannen: Wörter markieren, kopieren, sensible Daten schwärzen", Padding = new Thickness(10, 3, 10, 3), Margin = new Thickness(0, 0, 4, 0) };
        _textButton.Click += (_, _) => ToggleTextMode();
        var share = new Button { Content = "Teilen", ToolTip = "Windows-Teilen-Dialog", Padding = new Thickness(10, 3, 10, 3), Margin = new Thickness(0, 0, 4, 0) };
        share.Click += (_, _) => ShareImage();
        var pin = new Button { Content = "📌 Anheften", ToolTip = "Bild schwebt über allen Fenstern (Mausrad zoomt, Doppelklick schließt)", Padding = new Thickness(8, 3, 8, 3), Margin = new Thickness(0, 0, 4, 0) };
        pin.Click += (_, _) => Deliver(new EditorResult.Pin(Render()));
        panel.Children.Add(_textButton);
        panel.Children.Add(share);
        panel.Children.Add(pin);
        panel.Children.Add(BuildDragButton());
        panel.Children.Add(Spacer(8));
        var print = new Button { Content = "Drucken…", ToolTip = "Druckvorschau und Drucken (Strg+P)", Padding = new Thickness(10, 3, 10, 3), Margin = new Thickness(0, 0, 12, 0) };
        print.Click += (_, _) => Print();
        panel.Children.Add(print);
        var cancel = new Button { Content = "Abbrechen", Padding = new Thickness(10, 3, 10, 3), Margin = new Thickness(0, 0, 4, 0) };
        cancel.Click += (_, _) => Deliver(new EditorResult.Cancel());
        var save = new Button { Content = "Sichern…", ToolTip = "Als PNG oder PDF (A4) speichern (Strg+S)", Padding = new Thickness(10, 3, 10, 3), Margin = new Thickness(0, 0, 4, 0) };
        save.Click += (_, _) => Save();
        var copy = new Button { Content = "Kopieren", ToolTip = "In die Zwischenablage (Strg+C / Enter)", Padding = new Thickness(12, 3, 12, 3), IsDefault = true, FontWeight = FontWeights.Bold };
        copy.Click += (_, _) => Copy();
        panel.Children.Add(cancel);
        panel.Children.Add(save);
        panel.Children.Add(copy);
        return panel;
    }

    /// <summary>
    /// „Eigene Farbe“ wie bei den Stempeln: Windows-Farbdialog (Palette + Farbfeld). Die Farbe gilt sofort
    /// und wird gemerkt; die Mitte des Knopfs zeigt die zuletzt gewählte Farbe.
    /// </summary>
    private Button BuildCustomColorButton()
    {
        var current = StampDefinition.FromHex(Settings.Current.CustomColorHex) ?? new Rgb(148, 74, 217);
        var ring = new Ellipse
        {
            Width = 18, Height = 18, StrokeThickness = 4,
            Stroke = new LinearGradientBrush(new GradientStopCollection
            {
                new(Colors.Red, 0), new(Colors.Yellow, 0.2), new(Colors.Lime, 0.4), new(Colors.Cyan, 0.6), new(Colors.Blue, 0.8), new(Colors.Magenta, 1),
            }, 45),
        };
        var dot = new Ellipse { Width = 9, Height = 9, Fill = Palette.Brush(current), Stroke = Brushes.White, StrokeThickness = 1 };
        var content = new Grid();
        content.Children.Add(ring);
        content.Children.Add(dot);
        var button = new Button { Content = content, ToolTip = "Eigene Farbe… (Farbpalette)", Margin = new Thickness(0, 0, 2, 0), Padding = new Thickness(3) };
        button.Click += (_, _) =>
        {
            using var dlg = new System.Windows.Forms.ColorDialog { Color = System.Drawing.Color.FromArgb(current.R, current.G, current.B), FullOpen = true, AnyColor = true };
            if (dlg.ShowDialog() != System.Windows.Forms.DialogResult.OK) return;
            current = new Rgb(dlg.Color.R, dlg.Color.G, dlg.Color.B);
            dot.Fill = Palette.Brush(current);
            _canvas.Stroke = _canvas.Stroke with { Color = current };
            Settings.Current.CustomColorHex = StampDefinition.ToHex(current);
            Settings.Current.Save();
        };
        return button;
    }

    private static UIElement Spacer(double width = 12) => new Border { Width = width };

    private void ApplyZoom()
    {
        var work = SystemParameters.WorkArea;
        _canvas.Zoom = Math.Min(1.0, Math.Min(work.Width * 0.9 / _base.PixelWidth, (work.Height * 0.9 - 60) / _base.PixelHeight));
        _canvas.InvalidateMeasure();
    }

    // MARK: Zuschneiden

    private void ApplyCrop(Rc rect)
    {
        int x = Math.Clamp((int)Math.Round(rect.X), 0, _base.PixelWidth - 1);
        int y = Math.Clamp((int)Math.Round(rect.Y), 0, _base.PixelHeight - 1);
        int w = Math.Clamp((int)Math.Round(rect.W), 0, _base.PixelWidth - x);
        int h = Math.Clamp((int)Math.Round(rect.H), 0, _base.PixelHeight - y);
        if (w < 3 || h < 3) return;
        _cropHistory.Push((_base, new List<Annotation>(_store.Annotations)));
        EndTextMode();
        _ocrCache = null;
        var cropped = new CroppedBitmap(_base, new Int32Rect(x, y, w, h));
        cropped.Freeze();
        _base = cropped;
        _store.Reset(_store.Annotations.Select(a => AnnotationGeometry.Translate(a, -x, -y)).ToList());
        _canvas.ReplaceBase(cropped);
        _lastActionWasCrop = true;
        SetTool(Tool.Select);
        ApplyZoom();
        Refresh();
    }

    private bool UndoCrop()
    {
        if (!_lastActionWasCrop || _cropHistory.Count == 0) return false;
        var previous = _cropHistory.Pop();
        EndTextMode();
        _ocrCache = null;
        _base = previous.Image;
        _store.Reset(previous.Annotations);
        _canvas.ReplaceBase(_base);
        _lastActionWasCrop = false;
        ApplyZoom();
        Refresh();
        return true;
    }

    // MARK: Anleitung

    private void AddStep()
    {
        var image = Render();
        var dialog = new Window { Title = "Schritt zur Anleitung hinzufügen", Width = 460, SizeToContent = SizeToContent.Height, Owner = this, WindowStartupLocation = WindowStartupLocation.CenterOwner, ResizeMode = ResizeMode.NoResize };
        var box = new TextBox { Margin = new Thickness(12, 4, 12, 12) };
        var ok = new Button { Content = "Hinzufügen", IsDefault = true, Padding = new Thickness(12, 4, 12, 4), Margin = new Thickness(0, 0, 8, 12) };
        var cancel = new Button { Content = "Abbrechen", IsCancel = true, Padding = new Thickness(12, 4, 12, 4), Margin = new Thickness(0, 0, 12, 12) };
        ok.Click += (_, _) => { dialog.DialogResult = true; dialog.Close(); };
        var buttons = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right };
        buttons.Children.Add(ok); buttons.Children.Add(cancel);
        var stack = new StackPanel();
        stack.Children.Add(new TextBlock { Text = "Eine Zeile Beschreibung (kann später geändert werden):", Margin = new Thickness(12, 12, 12, 0) });
        stack.Children.Add(box);
        stack.Children.Add(buttons);
        dialog.Content = stack;
        dialog.Loaded += (_, _) => box.Focus();
        if (dialog.ShowDialog() != true) return;
        Deliver(new EditorResult.AddStep(image, box.Text.Trim()));
    }

    // MARK: Teilen und Texterkennung

    private void ShareImage() => Share.Show(this, Render());

    // MARK: Text scannen

    /// <summary>Leiste über dem Bild, solange „Text scannen“ aktiv ist — wie die Textaktionen im Snipping Tool.</summary>
    private Border BuildTextBar()
    {
        var row = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(10, 6, 10, 6) };
        _textStatus = new TextBlock { Width = 270, VerticalAlignment = VerticalAlignment.Center, FontWeight = FontWeights.SemiBold, TextTrimming = TextTrimming.CharacterEllipsis };
        row.Children.Add(new TextBlock { Text = "⌕", FontSize = 16, Margin = new Thickness(0, 0, 8, 0), VerticalAlignment = VerticalAlignment.Center, Foreground = new SolidColorBrush(Color.FromRgb(59, 186, 223)) });
        row.Children.Add(_textStatus);

        Button Make(string text, string tip, Action action, bool needsSelection)
        {
            var b = new Button { Content = text, ToolTip = tip, Padding = new Thickness(10, 3, 10, 3), Margin = new Thickness(0, 0, 6, 0) };
            b.Click += (_, _) => action();
            (needsSelection ? _textNeedsSelection : _textNeedsResult).Add(b);
            row.Children.Add(b);
            return b;
        }
        Make("Auswahl kopieren", "Markierte Wörter kopieren (Strg+C)", () => CopyRecognizedText(false), true);
        Make("Alles kopieren", "Den ganzen erkannten Text kopieren", () => CopyRecognizedText(true), false);
        var redact = Make("Schnell schwärzen ▾", "E-Mail-Adressen, Telefonnummern oder IBAN automatisch abdecken", () => { }, false);
        var menu = new ContextMenu { PlacementTarget = redact, Placement = PlacementMode.Bottom };
        foreach (var kind in RedactionKinds.All)
        {
            var item = new MenuItem { Header = RedactionKinds.Title(kind) };
            item.Click += (_, _) => Redact(new[] { kind });
            menu.Items.Add(item);
        }
        menu.Items.Add(new Separator());
        var everything = new MenuItem { Header = "Alles davon" };
        everything.Click += (_, _) => Redact(RedactionKinds.All);
        menu.Items.Add(everything);
        redact.Click += (_, _) => menu.IsOpen = true;
        Make("Auswahl schwärzen", "Markierte Wörter schwarz abdecken", RedactSelection, true);
        var done = new Button { Content = "Fertig", ToolTip = "Textmodus beenden (Esc)", Padding = new Thickness(12, 3, 12, 3) };
        done.Click += (_, _) => EndTextMode();
        row.Children.Add(done);

        return new Border
        {
            Child = row,
            Background = SystemColors.WindowBrush,
            BorderBrush = SystemColors.ActiveBorderBrush,
            BorderThickness = new Thickness(1),
            CornerRadius = new CornerRadius(6),
            Margin = new Thickness(8, 8, 8, 0),
            HorizontalAlignment = HorizontalAlignment.Center,
            Visibility = Visibility.Collapsed,
        };
    }

    private void ToggleTextMode()
    {
        if (_canvas.IsTextMode) EndTextMode(); else BeginTextMode();
    }

    private async void BeginTextMode()
    {
        SetTool(Tool.Select);
        _canvas.BeginTextMode();
        if (_textButton != null) _textButton.IsChecked = true;
        if (_textBar != null) _textBar.Visibility = Visibility.Visible;
        if (_ocrCache != null) { _canvas.Ocr = _ocrCache; UpdateTextBar(); return; }
        _canvas.Ocr = null;
        UpdateTextBar();
        var image = _base;
        OcrResult result;
        try { result = await TextRecognizer.RecognizeAsync(image); }
        catch (Exception ex)
        {
            if (_textStatus != null) _textStatus.Text = "Texterkennung fehlgeschlagen";
            MessageBox.Show(this, ex.Message, "Texterkennung fehlgeschlagen", MessageBoxButton.OK, MessageBoxImage.Warning);
            return;
        }
        if (!ReferenceEquals(image, _base)) return; // inzwischen zugeschnitten
        _ocrCache = result;
        if (_canvas.IsTextMode) { _canvas.Ocr = result; UpdateTextBar(); }
    }

    private void EndTextMode()
    {
        if (!_canvas.IsTextMode) return;
        _canvas.EndTextMode();
        if (_textButton != null) _textButton.IsChecked = false;
        if (_textBar != null) _textBar.Visibility = Visibility.Collapsed;
        _canvas.Focus();
    }

    private void UpdateTextBar()
    {
        if (_textStatus == null) return;
        var ocr = _canvas.Ocr;
        int words = ocr?.AllWords.Count ?? 0, selected = _canvas.TextSelection.Count;
        _textStatus.Text = ocr == null ? "Text wird erkannt …"
            : words == 0 ? "Kein Text erkannt"
            : selected == 0 ? $"{words} Wörter – ziehen oder klicken zum Auswählen"
            : $"{selected} von {words} Wörtern ausgewählt";
        foreach (var b in _textNeedsResult) b.IsEnabled = words > 0;
        foreach (var b in _textNeedsSelection) b.IsEnabled = words > 0 && selected > 0;
    }

    private void Flash(string message) { if (_textStatus != null) _textStatus.Text = message; }

    private void CopyRecognizedText(bool all)
    {
        if (_canvas.Ocr is not { } ocr) { System.Media.SystemSounds.Beep.Play(); return; }
        var text = all || _canvas.TextSelection.Count == 0 ? ocr.AllText : ocr.TextOf(_canvas.TextSelection);
        if (text.Length == 0) { System.Media.SystemSounds.Beep.Play(); return; }
        try { Clipboard.SetText(text.Replace("\n", Environment.NewLine)); } catch { /* Zwischenablage belegt */ }
        int lines = text.Split('\n').Length;
        Flash(lines == 1 ? "Kopiert ✓" : $"Kopiert ✓ ({lines} Zeilen)");
    }

    /// <summary>Schnell schwärzen: Treffer als schwarze Balken, ein Undo nimmt alle zurück.</summary>
    private void Redact(IEnumerable<RedactionKind> kinds)
    {
        if (_canvas.Ocr is not { } ocr) return;
        ApplyRedaction(ocr.RedactionBoxes(ocr.SensitiveWords(kinds)), "Nichts gefunden");
    }

    private void RedactSelection()
    {
        if (_canvas.Ocr is not { } ocr || _canvas.TextSelection.Count == 0) return;
        ApplyRedaction(ocr.RedactionBoxes(_canvas.TextSelection), "Nichts ausgewählt");
    }

    private void ApplyRedaction(List<Rc> boxes, string none)
    {
        if (boxes.Count == 0) { Flash(none); return; }
        _store.AddAll(boxes.Select(b => (Annotation)new Annotation.FilledRect(b, new Rgb(0, 0, 0))));
        _lastActionWasCrop = false;
        Refresh();
        Flash(boxes.Count == 1 ? "1 Stelle geschwärzt (Strg+Z nimmt zurück)" : $"{boxes.Count} Stellen geschwärzt (Strg+Z nimmt zurück)");
    }

    // MARK: Ziehen

    /// <summary>Knopf, an dem man den fertigen Screenshot herauszieht — in Outlook, Explorer, WhatsApp …</summary>
    private Button BuildDragButton()
    {
        var button = new Button { Content = "✋ Ziehen", ToolTip = "Bild herausziehen – in Outlook, Explorer, WhatsApp …", Padding = new Thickness(8, 3, 8, 3), Margin = new Thickness(0, 0, 4, 0) };
        Point? start = null;
        bool dragged = false;
        button.PreviewMouseLeftButtonDown += (_, e) => { start = e.GetPosition(button); dragged = false; };
        button.PreviewMouseMove += (_, e) =>
        {
            if (start is not { } s || e.LeftButton != MouseButtonState.Pressed) return;
            var p = e.GetPosition(button);
            if (Math.Abs(p.X - s.X) < 4 && Math.Abs(p.Y - s.Y) < 4) return;
            start = null;
            dragged = true;
            var image = Render();
            try
            {
                var dir = System.IO.Path.Combine(System.IO.Path.GetTempPath(), "HasiShot");
                System.IO.Directory.CreateDirectory(dir);
                var path = System.IO.Path.Combine(dir, Exporter.DefaultFileName(DateTime.Now));
                System.IO.File.WriteAllBytes(path, Exporter.PngBytes(image));
                var data = new DataObject();
                data.SetFileDropList(new System.Collections.Specialized.StringCollection { path });
                data.SetImage(image);
                DragDrop.DoDragDrop(button, data, DragDropEffects.Copy);
            }
            catch (Exception ex)
            {
                MessageBox.Show(this, ex.Message, "Ziehen nicht möglich", MessageBoxButton.OK, MessageBoxImage.Warning);
            }
        };
        button.Click += (_, _) =>
        {
            if (dragged) { dragged = false; return; }
            var tip = new ToolTip { Content = "Mit gedrückter Maustaste herausziehen –\nz. B. in eine Mail, den Explorer oder einen Chat.", PlacementTarget = button, Placement = PlacementMode.Top, IsOpen = true };
            var timer = new System.Windows.Threading.DispatcherTimer { Interval = TimeSpan.FromSeconds(3) };
            timer.Tick += (_, _) => { tip.IsOpen = false; timer.Stop(); };
            timer.Start();
        };
        return button;
    }

    // MARK: Drucken

    /// <summary>Bild mit Anmerkungen auf eine Seite, passend verkleinert, zentriert. Querformat, wenn das Bild breiter als hoch ist.</summary>
    /// <summary>Eigene Vorschau statt Windows-Druckdialog (der zeigt für WPF keine Vorschau).</summary>
    private void Print()
    {
        var preview = new PrintPreviewWindow(Render(), Exporter.DefaultFileName(DateTime.Now).Replace(".png", "")) { Owner = this };
        preview.ShowDialog();
    }

    private void SetTool(Tool tool)
    {
        CommitText();
        EndTextMode();
        if (tool == Tool.Stamp && (_canvas.Stamp == null || !Settings.Current.Stamps.Contains(_canvas.Stamp)))
            _canvas.Stamp = Settings.Current.Stamps.FirstOrDefault();
        _canvas.Tool = tool;
        foreach (var (t, button) in _toolButtons) button.IsChecked = t == tool;
    }

    private void Refresh()
    {
        if (_undoButton != null) _undoButton.IsEnabled = _store.CanUndo || _lastActionWasCrop;
        if (_redoButton != null) _redoButton.IsEnabled = _store.CanRedo;
        foreach (var (t, button) in _toolButtons) button.IsChecked = t == _canvas.Tool;
        _canvas.Refresh();
    }

    private void Undo() { CommitText(); if (UndoCrop()) return; _store.Undo(); _canvas.ValidateSelection(); Refresh(); }
    private void Redo() { CommitText(); _store.Redo(); _canvas.ValidateSelection(); Refresh(); }
    private void Copy() => Deliver(new EditorResult.Copy(Render()));
    private void Save() => Deliver(new EditorResult.Save(Render()));

    private BitmapSource Render()
    {
        CommitText();
        return AnnotationRenderer.Render(_base, _store.Annotations, _watermark);
    }

    private void Deliver(EditorResult result)
    {
        if (_finished) return;
        if (!_completion(result)) return;
        _finished = true;
        Close();
    }

    // MARK: Text

    private void BeginText(Pt origin)
    {
        CommitText();
        _textOrigin = origin;
        var box = new TextBox
        {
            FontSize = Palette.FontSize * _canvas.Zoom,
            FontWeight = FontWeights.Bold,
            Foreground = Palette.Brush(_canvas.Stroke.Color),
            Background = new SolidColorBrush(Color.FromArgb(220, 255, 255, 255)),
            MinWidth = 160,
        };
        Canvas.SetLeft(box, origin.X * _canvas.Zoom);
        Canvas.SetTop(box, origin.Y * _canvas.Zoom);
        box.KeyDown += (_, e) =>
        {
            if (e.Key == Key.Enter) { CommitText(); e.Handled = true; }
            else if (e.Key == Key.Escape) { RemoveTextBox(); e.Handled = true; }
        };
        _textLayer.Children.Add(box);
        _textBox = box;
        box.Focus();
    }

    private void CommitText()
    {
        if (_textBox == null) return;
        var value = _textBox.Text.Trim();
        RemoveTextBox();
        if (value.Length == 0) return;
        _store.Add(new Annotation.Text(_textOrigin, value, _canvas.Stroke.Color, Palette.FontSize));
        Refresh();
    }

    private void RemoveTextBox()
    {
        if (_textBox == null) return;
        _textLayer.Children.Remove(_textBox);
        _textBox = null;
        _canvas.Focus();
    }

    // MARK: Tastatur

    private void OnPreviewKeyDown(object sender, KeyEventArgs e)
    {
        if (_textBox != null && _textBox.IsKeyboardFocusWithin) return;
        bool ctrl = Keyboard.Modifiers.HasFlag(ModifierKeys.Control);
        bool shift = Keyboard.Modifiers.HasFlag(ModifierKeys.Shift);
        if (_canvas.IsTextMode)
        {
            // Im Textmodus gehören Esc, Strg+C und Strg+A dem Text.
            if (e.Key == Key.Escape) EndTextMode();
            else if (ctrl && e.Key == Key.C) CopyRecognizedText(false);
            else if (ctrl && e.Key == Key.A) _canvas.SelectAllText();
            else return;
            e.Handled = true;
            return;
        }
        if (e.Key == Key.Escape) { if (_canvas.SelectedIndex >= 0) _canvas.Deselect(); else Deliver(new EditorResult.Cancel()); }
        else if ((e.Key == Key.Delete || e.Key == Key.Back) && _canvas.SelectedIndex >= 0) _canvas.DeleteSelection();
        else if (ctrl && e.Key == Key.Z && shift) Redo();
        else if (ctrl && e.Key == Key.Z) Undo();
        else if (ctrl && e.Key == Key.Y) Redo();
        else if (ctrl && e.Key == Key.C) Copy();
        else if (ctrl && e.Key == Key.S) Save();
        else if (ctrl && e.Key == Key.P) Print();
        else if (e.Key == Key.S && !ctrl) SetTool(Tool.Stamp);
        else if (e.Key >= Key.D0 && e.Key <= Key.D9) SetTool((Tool)(e.Key - Key.D0));
        else if (e.Key == Key.C && !ctrl) SetTool(Tool.Crop);
        else if (e.Key == Key.F && !ctrl) SetTool(Tool.Spotlight);
        else if (e.Key == Key.R && !ctrl && _canvas.SelectedIndex >= 0) _canvas.RotateSelection(shift ? -15 : 15);
        else return;
        e.Handled = true;
    }
}
