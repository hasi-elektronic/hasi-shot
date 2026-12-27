using System.Text;
using HasiShot.Core;
using Xunit;

namespace HasiShot.Core.Tests;

public class WatermarkDefaultsTests
{
    private static PdfWriter.Image FakeJpeg(int w, int h) => new(new byte[] { 0xFF, 0xD8, 0xFF, 0xD9 }, w, h);

    [Fact]
    public void FreshInstall_DefaultsOffAndEmpty()
    {
        var state = WatermarkDefaults.Migrate(null, null, false);
        Assert.False(state.Enabled);
        Assert.Equal("", state.Text);
        Assert.True(state.Migrated);
        Assert.DoesNotContain("Hasi", WatermarkDefaults.Placeholder);
        Assert.DoesNotContain("07042", WatermarkDefaults.Placeholder);
    }

    [Fact]
    public void LegacyHasiDefault_IsTreatedAsUnsetOnce()
    {
        var state = WatermarkDefaults.Migrate(true, "Hasi Elektronic · 07042/16391", false);
        Assert.False(state.Enabled);
        Assert.Equal("", state.Text);
        Assert.True(state.Migrated);
    }

    [Fact]
    public void CustomUserTextAndSetting_ArePreserved()
    {
        var state = WatermarkDefaults.Migrate(true, "Musterbetrieb GmbH · 01234/56789", false);
        Assert.True(state.Enabled);
        Assert.Equal("Musterbetrieb GmbH · 01234/56789", state.Text);
        Assert.True(state.Migrated);
    }

    [Fact]
    public void DeliberateReEntryAfterMigration_IsNeverCleared()
    {
        var state = WatermarkDefaults.Migrate(true, "Hasi Elektronic · 07042/16391", true);
        Assert.True(state.Enabled);
        Assert.Equal("Hasi Elektronic · 07042/16391", state.Text);
        Assert.True(state.Migrated);
    }

    [Fact]
    public void GuidePdf_WithEmptyFooterAndNoLogo_ContainsNoHasiBranding()
    {
        var steps = new[] { new PdfWriter.Step("Schritt im Musterprogramm", FakeJpeg(64, 64)) };
        var footer = WatermarkDefaults.GuideFooter("");
        Assert.Equal("", footer);

        var pdf = PdfWriter.Render(new PdfWriter.Document("Musteranleitung", "27.12.2026", footer, null, steps));
        var text = Encoding.Latin1.GetString(pdf);
        Assert.StartsWith("%PDF-1.4", text);
        Assert.Contains("Seite 1/1", text);
        Assert.DoesNotContain("Hasi Elektronic", text);
        Assert.DoesNotContain("07042", text);
        Assert.DoesNotContain("() Tj", text);
    }

    [Fact]
    public void GuidePdf_UsesCustomFooterFromUserSettings()
    {
        var steps = new[] { new PdfWriter.Step("Schritt 1", FakeJpeg(64, 64)) };
        var footer = WatermarkDefaults.GuideFooter("  Musterbetrieb GmbH  ");

        var pdf = PdfWriter.Render(new PdfWriter.Document("Anleitung", "27.12.2026", footer, null, steps));
        var text = Encoding.Latin1.GetString(pdf);
        Assert.Contains("(Musterbetrieb GmbH) Tj", text);
        Assert.DoesNotContain("Hasi Elektronic", text);
    }
}
