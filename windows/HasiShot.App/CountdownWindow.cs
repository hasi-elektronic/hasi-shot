using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;

namespace HasiShot.App;

/// <summary>
/// Kleine Anzeige unten rechts während der verzögerten Aufnahme. Nimmt keinen Fokus und keine Klicks,
/// damit ein gerade geöffnetes Menü offen bleibt; vor der Aufnahme wird sie geschlossen.
/// </summary>
public sealed class CountdownWindow : Window
{
    private readonly TextBlock _text = new() { Foreground = Brushes.White, FontSize = 15, FontWeight = FontWeights.SemiBold };

    public CountdownWindow()
    {
        WindowStyle = WindowStyle.None;
        ResizeMode = ResizeMode.NoResize;
        AllowsTransparency = true;
        Background = Brushes.Transparent;
        Topmost = true;
        ShowInTaskbar = false;
        ShowActivated = false;
        Focusable = false;
        IsHitTestVisible = false;
        SizeToContent = SizeToContent.WidthAndHeight;
        Content = new Border
        {
            Background = new SolidColorBrush(Color.FromArgb(220, 30, 30, 30)),
            CornerRadius = new CornerRadius(8),
            Padding = new Thickness(14, 8, 14, 8),
            Child = _text,
        };
        Loaded += (_, _) =>
        {
            var work = SystemParameters.WorkArea;
            Left = work.Right - ActualWidth - 16;
            Top = work.Bottom - ActualHeight - 16;
        };
    }

    public void SetSeconds(int seconds) => _text.Text = $"⏱  Aufnahme in {seconds} s";
}
