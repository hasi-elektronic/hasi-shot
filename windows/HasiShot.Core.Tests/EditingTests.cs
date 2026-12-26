using HasiShot.Core;
using Xunit;

public class EditingTests
{
    private static readonly StrokeStyle Red = new(new Rgb(255, 0, 0), 4);
    private static Annotation R(double x) => new Annotation.Rect(new Rc(x, 0, 10, 10), Red);
    private static (double, double) Measure(string s, double f) => (s.Length * f * 0.6, f * 1.2);

    [Fact]
    public void RemoveIsUndoable()
    {
        var store = new AnnotationStore(new[] { R(0), R(1), R(2) });
        Assert.False(store.CanUndo);
        store.RemoveAt(1);
        Assert.Equal(new[] { R(0), R(2) }, store.Annotations);
        store.Undo();
        Assert.Equal(new[] { R(0), R(1), R(2) }, store.Annotations);
        store.Redo();
        Assert.Equal(new[] { R(0), R(2) }, store.Annotations);
    }

    [Fact]
    public void ReplaceIsUndoableAndSameValueIsNoop()
    {
        var store = new AnnotationStore(new[] { R(0) });
        store.Replace(0, R(0));
        Assert.False(store.CanUndo);
        store.Replace(0, R(5));
        Assert.Equal(new[] { R(5) }, store.Annotations);
        store.Undo();
        Assert.Equal(new[] { R(0) }, store.Annotations);
    }

    [Fact]
    public void CounterFollowsHighestNumberAfterDelete()
    {
        var store = new AnnotationStore();
        for (int n = 1; n <= 3; n++) store.Add(new Annotation.Counter(new Pt(0, 0), n, Red.Color));
        store.RemoveAt(1);
        Assert.Equal(4, store.NextCounter);
        store.RemoveAt(1);
        Assert.Equal(2, store.NextCounter);
        store.Undo();
        Assert.Equal(4, store.NextCounter);
    }

    [Fact]
    public void HitTestPicksTopmostWithTolerance()
    {
        var list = new Annotation[]
        {
            new Annotation.Rect(new Rc(0, 0, 100, 100), Red),
            new Annotation.Line(new Pt(0, 50), new Pt(100, 50), Red),
        };
        Assert.Equal(1, AnnotationGeometry.HitTest(new Pt(50, 53), list, 14, Measure));
        Assert.Equal(0, AnnotationGeometry.HitTest(new Pt(50, 80), list, 14, Measure));
        Assert.Equal(-1, AnnotationGeometry.HitTest(new Pt(150, 150), list, 14, Measure));
    }

    [Fact]
    public void CounterAndTextHits()
    {
        var list = new Annotation[]
        {
            new Annotation.Counter(new Pt(20, 20), 1, Red.Color),
            new Annotation.Text(new Pt(100, 100), "Hallo", Red.Color, 18),
        };
        Assert.Equal(0, AnnotationGeometry.HitTest(new Pt(32, 20), list, 14, Measure));
        Assert.Equal(-1, AnnotationGeometry.HitTest(new Pt(45, 20), list, 14, Measure));
        Assert.Equal(1, AnnotationGeometry.HitTest(new Pt(120, 110), list, 14, Measure));
    }

    [Fact]
    public void TranslateMovesEveryPoint()
    {
        var moved = AnnotationGeometry.Translate(new Annotation.Freehand(new[] { new Pt(0, 0), new Pt(1, 1) }, Red), 1, 1);
        Assert.Equal(new Annotation.Freehand(new[] { new Pt(1, 1), new Pt(2, 2) }, Red), moved);
        Assert.Equal(3, AnnotationGeometry.SegmentDistance(new Pt(5, 3), new Pt(0, 0), new Pt(10, 0)), 3);
    }
}
