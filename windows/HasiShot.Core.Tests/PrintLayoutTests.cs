using HasiShot.Core;
using Xunit;

public class PrintLayoutTests
{
    private const double A4W = PrintLayout.A4Width, A4H = PrintLayout.A4Height;

    [Fact]
    public void AutoPicksLandscapeForWideImages()
    {
        var r = PrintLayout.Compute(1600, 900, A4W, A4H, PrintOrientation.Auto, PrintScale.Original);
        Assert.True(r.Landscape);
        Assert.Equal(A4H, r.PageWidth);
        Assert.Equal(A4W, r.PageHeight);
        Assert.False(PrintLayout.Compute(400, 900, A4W, A4H, PrintOrientation.Auto, PrintScale.Original).Landscape);
    }

    [Fact]
    public void ExplicitOrientationWins()
    {
        Assert.False(PrintLayout.Compute(1600, 900, A4W, A4H, PrintOrientation.Portrait, PrintScale.Original).Landscape);
        Assert.True(PrintLayout.Compute(300, 900, A4H, A4W, PrintOrientation.Landscape, PrintScale.Original).Landscape);
    }

    [Fact]
    public void OriginalKeepsSmallImagesAndCentersThem()
    {
        var r = PrintLayout.Compute(200, 100, A4W, A4H, PrintOrientation.Portrait, PrintScale.Original);
        Assert.Equal(1, r.Scale);
        Assert.Equal(200, r.Width);
        Assert.Equal((A4W - 200) / 2, r.X, 6);
        Assert.Equal((A4H - 100) / 2, r.Y, 6);
    }

    [Fact]
    public void LargeImagesShrinkInsideTheMargin()
    {
        var r = PrintLayout.Compute(3000, 2000, A4W, A4H, PrintOrientation.Auto, PrintScale.Original);
        Assert.True(r.Scale < 1);
        Assert.True(r.X >= PrintLayout.DefaultMargin - 1e-9 && r.Y >= PrintLayout.DefaultMargin - 1e-9);
        Assert.True(r.X + r.Width <= r.PageWidth - PrintLayout.DefaultMargin + 1e-9);
        Assert.True(r.Y + r.Height <= r.PageHeight - PrintLayout.DefaultMargin + 1e-9);
        Assert.Equal(1.5, r.Width / r.Height, 6);
    }

    [Fact]
    public void FitPageEnlargesSmallImages()
    {
        var r = PrintLayout.Compute(200, 100, A4W, A4H, PrintOrientation.Landscape, PrintScale.FitPage);
        Assert.True(r.Scale > 1);
        Assert.Equal(A4H - 2 * PrintLayout.DefaultMargin, r.Width, 6);
    }

    [Fact]
    public void MissingPaperSizeFallsBackToA4AndZeroImageIsSafe()
    {
        var r = PrintLayout.Compute(0, 0, 0, 0, PrintOrientation.Portrait, PrintScale.Original);
        Assert.Equal(A4W, r.PageWidth);
        Assert.Equal(A4H, r.PageHeight);
        Assert.True(double.IsFinite(r.Scale));
    }
}
