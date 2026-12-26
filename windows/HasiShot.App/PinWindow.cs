using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace HasiShot.App;

/// <summary>
/// „Anheften“: der Screenshot schwebt als eigenes Fenster über allen anderen — zum Abtippen,
/// Vergleichen oder als Vorlage. Ziehen verschiebt, Mausrad zoomt, Doppelklick oder Esc schließt.
/// </summary>
public sealed class PinWindow : Window
{
    private readonly BitmapSource _image;
    private double _scale;

    public PinWindow(BitmapSource image)
    {
        _image = image;
        WindowStyle = WindowStyle.None;
        ResizeMode = ResizeMode.NoResize;
        AllowsTransparency = true;
        Background = Brushes.Transparent;
        Topmost = true;
        ShowInTaskbar = false;
        ShowActivated = true;
        Title = "HasiShot – angeheftet";

        var work = SystemParameters.WorkArea;
        _scale = Math.Min(1.0, Math.Min(work.Width * 0.6 / image.PixelWidth, work.Height * 0.6 / image.PixelHeight));
        var picture = new Image { Source = image, Stretch = Stretch.Fill };
        RenderOptions.SetBitmapScalingMode(picture, BitmapScalingMode.HighQuality);
        Content = new Border
        {
            BorderBrush = new SolidColorBrush(Color.FromRgb(59, 186, 223)),
            BorderThickness = new Thickness(1.5),
            Background = Brushes.White,
            Child = picture,
            ToolTip = "Angeheftet – ziehen verschiebt, Mausrad zoomt, Doppelklick/Esc schließt, Rechtsklick: Menü",
            Effect = new System.Windows.Media.Effects.DropShadowEffect { BlurRadius = 14, ShadowDepth = 2, Opacity = 0.45 },
            Margin = new Thickness(10),
        };
        ApplySize();
        Left = work.Right - Width - 30;
        Top = work.Top + 30;

        MouseLeftButtonDown += (_, e) =>
        {
            if (e.ClickCount >= 2) { Close(); return; }
            try { DragMove(); } catch (InvalidOperationException) { /* Maus schon losgelassen */ }
        };
        MouseWheel += (_, e) => Zoom(e.Delta > 0 ? 1.1 : 1 / 1.1);
        KeyDown += (_, e) =>
        {
            if (e.Key == Key.Escape) Close();
            else if (e.Key == Key.C && Keyboard.Modifiers.HasFlag(ModifierKeys.Control)) Exporter.Copy(_image);
        };
        ContextMenu = BuildMenu();
    }

    /// <summary>Fenstergröße = Bild × Faktor + Rand für den Schatten.</summary>
    private void ApplySize()
    {
        Width = _image.PixelWidth * _scale + 20;
        Height = _image.PixelHeight * _scale + 20;
    }

    /// <summary>Größe um den Mittelpunkt ändern, zwischen 15 % und 400 %.</summary>
    private void Zoom(double factor)
    {
        double next = Math.Clamp(_scale * factor, 0.15, 4);
        if (Math.Abs(next - _scale) < 1e-6) return;
        double cx = Left + Width / 2, cy = Top + Height / 2;
        _scale = next;
        ApplySize();
        Left = cx - Width / 2;
        Top = cy - Height / 2;
    }

    private ContextMenu BuildMenu()
    {
        var menu = new ContextMenu();
        var copy = new MenuItem { Header = "Kopieren", InputGestureText = "Strg+C" };
        copy.Click += (_, _) => Exporter.Copy(_image);
        menu.Items.Add(copy);
        menu.Items.Add(new Separator());
        foreach (var (title, alpha) in new[] { ("Deckkraft 100 %", 1.0), ("Deckkraft 70 %", 0.7), ("Deckkraft 40 %", 0.4) })
        {
            var item = new MenuItem { Header = title };
            item.Click += (_, _) => Opacity = alpha;
            menu.Items.Add(item);
        }
        menu.Opened += (_, _) =>
        {
            foreach (var o in menu.Items)
                if (o is MenuItem m && m.Header is string h && h.StartsWith("Deckkraft"))
                    m.IsChecked = h.Contains(((int)Math.Round(Opacity * 100)).ToString());
        };
        menu.Items.Add(new Separator());
        var close = new MenuItem { Header = "Schließen", InputGestureText = "Esc" };
        close.Click += (_, _) => Close();
        menu.Items.Add(close);
        return menu;
    }
}
