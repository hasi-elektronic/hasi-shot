using HasiShot.Core;
using Xunit;
using static HasiShot.Core.AnnotationGeometry;

public class HandleTests
{
    private static readonly StrokeStyle Red = new(new Rgb(255, 0, 0), 4);
    private static (double, double) Measure(string s, double f) => (s.Length * f * 0.6, f * 1.2);

    [Fact]
    public void HandlesCount()
    {
        Assert.Equal(8, Handles(new Annotation.Rect(new Rc(0, 0, 10, 10), Red)).Count);
        Assert.Equal(8, Handles(new Annotation.FilledRect(new Rc(0, 0, 10, 10), Red.Color)).Count);
        Assert.Equal(2, Handles(new Annotation.Arrow(new Pt(0, 0), new Pt(5, 5), Red)).Count);
        Assert.Empty(Handles(new Annotation.Counter(new Pt(0, 0), 1, Red.Color)));
    }

    [Fact]
    public void StampBoxHitAndTranslate()
    {
        var stamp = new Annotation.Stamp(new Pt(200, 100), "ERLEDIGT", Red.Color);
        var box = BoundingBox(stamp, 14, Measure);
        // Textbreite 8·24·0.6 = 115 + 32 Rand = 147 breit, 29+14 = 43 hoch; gedreht etwas größer, zentriert.
        Assert.Equal(200, box.X + box.W / 2, 3);
        Assert.Equal(100, box.Y + box.H / 2, 3);
        Assert.InRange(box.W, 147, 160);
        Assert.InRange(box.H, 43, 65);
        Assert.Equal(0, HitTest(new Pt(200, 100), new[] { stamp }, 14, Measure));
        Assert.Equal(-1, HitTest(new Pt(320, 100), new[] { stamp }, 14, Measure));
        Assert.Empty(Handles(stamp));
        Assert.Equal(new Annotation.Stamp(new Pt(210, 95), "ERLEDIGT", Red.Color), Translate(stamp, 10, -5));
    }

    [Fact]
    public void ResizeRectAndNormalize()
    {
        var r = new Annotation.Rect(new Rc(10, 10, 20, 20), Red);
        Assert.Equal(new Annotation.Rect(new Rc(10, 10, 40, 30), Red), Resize(r, Handle.BottomRight, new Pt(50, 40)));
        Assert.Equal(new Annotation.Rect(new Rc(10, 0, 20, 30), Red), Resize(r, Handle.Top, new Pt(99, 0)));
        Assert.Equal(new Annotation.Rect(new Rc(30, 10, 10, 20), Red), Resize(r, Handle.Left, new Pt(40, 0)));
    }

    [Fact]
    public void ResizeLineAndHandleHit()
    {
        var l = new Annotation.Line(new Pt(0, 0), new Pt(10, 0), Red);
        Assert.Equal(new Annotation.Line(new Pt(0, 0), new Pt(20, 5), Red), Resize(l, Handle.End, new Pt(20, 5)));
        Assert.Equal(Handle.End, HandleHit(new Pt(11, 1), l, 6));
        Assert.Null(HandleHit(new Pt(5, 0), l, 4));
    }

    [Fact]
    public void HighlightAndFilledRectHits()
    {
        var h = new Annotation.Highlight(new Rc(0, 40, 100, 22), Red.Color);
        var f = new Annotation.FilledRect(new Rc(200, 200, 50, 50), Red.Color);
        var list = new Annotation[] { h, f };
        Assert.Equal(0, HitTest(new Pt(50, 60), list, 14, Measure));
        Assert.Equal(-1, HitTest(new Pt(50, 75), list, 14, Measure));
        Assert.Equal(1, HitTest(new Pt(225, 225), list, 14, Measure));
        Assert.Equal(new Annotation.FilledRect(new Rc(201, 202, 50, 50), Red.Color), Translate(f, 1, 2));
        // Marker ist ein Rechteck: 8 Griffe, Größe änderbar, verschiebbar.
        Assert.Equal(8, Handles(h).Count);
        Assert.Equal(new Annotation.Highlight(new Rc(0, 40, 150, 30), Red.Color), Resize(h, Handle.BottomRight, new Pt(150, 70)));
        Assert.Equal(new Annotation.Highlight(new Rc(5, 45, 100, 22), Red.Color), Translate(h, 5, 5));
    }
}
