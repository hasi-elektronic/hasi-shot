using System;
using System.Reflection;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace HasiShot.App;

public sealed class AboutWindow : Window
{
    public AboutWindow()
    {
        Title = "Über HasiShot";
        SizeToContent = SizeToContent.WidthAndHeight;
        ResizeMode = ResizeMode.NoResize;
        WindowStartupLocation = WindowStartupLocation.CenterScreen;
        var version = Assembly.GetExecutingAssembly().GetName().Version;
        var versionText = version == null ? "?" : $"{version.Major}.{version.Minor}.{version.Build}";

        var stack = new StackPanel { Margin = new Thickness(28, 22, 28, 22), HorizontalAlignment = HorizontalAlignment.Center };
        try
        {
            var icon = new Image { Width = 96, Height = 96, Margin = new Thickness(0, 0, 0, 8), Source = BitmapFrame.Create(new Uri("pack://application:,,,/Assets/hasishot.ico")) };
            stack.Children.Add(icon);
        }
        catch { /* Icon optional */ }
        stack.Children.Add(new TextBlock { Text = "HasiShot", FontSize = 22, FontWeight = FontWeights.Bold, HorizontalAlignment = HorizontalAlignment.Center });
        stack.Children.Add(new TextBlock { Text = $"Version {versionText}", Foreground = SystemColors.GrayTextBrush, HorizontalAlignment = HorizontalAlignment.Center, Margin = new Thickness(0, 2, 0, 10) });
        stack.Children.Add(new TextBlock { Text = "Entwickelt von Hamdi Güncavdı", HorizontalAlignment = HorizontalAlignment.Center });
        stack.Children.Add(new TextBlock { Text = "Hasi Elektronic · Vaihingen/Enz", HorizontalAlignment = HorizontalAlignment.Center });
        stack.Children.Add(new TextBlock { Text = "hasi-elektronic.de · 07042/16391", Foreground = new SolidColorBrush(Color.FromRgb(59, 186, 223)), HorizontalAlignment = HorizontalAlignment.Center, Margin = new Thickness(0, 6, 0, 8) });
        stack.Children.Add(new TextBlock { Text = $"© {DateTime.Now.Year} Hasi Elektronic. Screenshots mit Markierung, für Mac und Windows.", FontSize = 11, Foreground = SystemColors.GrayTextBrush, HorizontalAlignment = HorizontalAlignment.Center });
        var ok = new Button { Content = "OK", Width = 90, Margin = new Thickness(0, 14, 0, 0), IsDefault = true, IsCancel = true };
        ok.Click += (_, _) => Close();
        stack.Children.Add(ok);
        Content = stack;
    }
}
