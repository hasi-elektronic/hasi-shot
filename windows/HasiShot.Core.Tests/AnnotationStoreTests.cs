using HasiShot.Core;
using Xunit;

public class AnnotationStoreTests
{
    private static readonly StrokeStyle Red = new(new Rgb(255, 0, 0), 4);

    [Fact]
    public void AddThenUndoThenRedo()
    {
        var store = new AnnotationStore();
        var a = new Annotation.Rect(new Rc(0, 0, 10, 10), Red);
        store.Add(a);
        Assert.Equal(new Annotation[] { a }, store.Annotations);
        Assert.True(store.CanUndo);
        Assert.False(store.CanRedo);
        store.Undo();
        Assert.Empty(store.Annotations);
        Assert.True(store.CanRedo);
        store.Redo();
        Assert.Equal(new Annotation[] { a }, store.Annotations);
    }

    [Fact]
    public void AddClearsRedoStack()
    {
        var store = new AnnotationStore();
        store.Add(new Annotation.Blur(new Rc(0, 0, 0, 0)));
        store.Undo();
        Assert.True(store.CanRedo);
        store.Add(new Annotation.Blur(new Rc(1, 1, 1, 1)));
        Assert.False(store.CanRedo);
    }

    [Fact]
    public void CounterIncrementsAndUndoDecrements()
    {
        var store = new AnnotationStore();
        Assert.Equal(1, store.NextCounter);
        store.Add(new Annotation.Counter(new Pt(0, 0), store.NextCounter, Red.Color));
        Assert.Equal(2, store.NextCounter);
        store.Add(new Annotation.Rect(new Rc(0, 0, 0, 0), Red));
        Assert.Equal(2, store.NextCounter);
        store.Undo();
        store.Undo();
        Assert.Equal(1, store.NextCounter);
        store.Redo();
        Assert.Equal(2, store.NextCounter);
    }

    [Fact]
    public void UndoRedoOnEmptyIsNoop()
    {
        var store = new AnnotationStore();
        store.Undo();
        store.Redo();
        Assert.Empty(store.Annotations);
    }

    [Fact]
    public void RcFromPointsNormalizes()
    {
        var r = Rc.FromPoints(new Pt(10, 20), new Pt(4, 5));
        Assert.Equal(new Rc(4, 5, 6, 15), r);
    }
}
