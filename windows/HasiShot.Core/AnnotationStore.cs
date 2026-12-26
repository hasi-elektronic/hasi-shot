namespace HasiShot.Core;

/// <summary>Liste der Annotationen mit Change-Log für Undo/Redo. Counter-Nummern ergeben sich aus dem Bestand.</summary>
public sealed class AnnotationStore
{
    public abstract record Change
    {
        public sealed record Add(Annotation Item) : Change;
        /// <summary>Mehrere auf einmal (z. B. „Schnell schwärzen“) — ein Undo nimmt alle zurück.</summary>
        public sealed record AddMany(IReadOnlyList<Annotation> Items) : Change;
        public sealed record RemoveLast(IReadOnlyList<Annotation> Items) : Change;
        public sealed record Insert(int Index, Annotation Item) : Change;
        public sealed record Remove(int Index, Annotation Item) : Change;
        public sealed record Replace(int Index, Annotation Old, Annotation New) : Change;
    }

    private readonly List<Annotation> _annotations;
    private readonly Stack<Change> _undo = new();
    private readonly Stack<Change> _redo = new();

    public IReadOnlyList<Annotation> Annotations => _annotations;
    public int NextCounter { get; private set; } = 1;
    public bool CanUndo => _undo.Count > 0;
    public bool CanRedo => _redo.Count > 0;

    public AnnotationStore(IEnumerable<Annotation>? annotations = null)
    {
        _annotations = annotations?.ToList() ?? new List<Annotation>();
        Recount();
    }

    public void Add(Annotation annotation) => Apply(new Change.Add(annotation));

    /// <summary>Mehrere Annotationen als ein Schritt. Leere Liste: nichts passiert, kein Undo-Eintrag.</summary>
    public void AddAll(IEnumerable<Annotation> annotations)
    {
        var list = annotations.ToList();
        if (list.Count == 0) return;
        Apply(new Change.AddMany(list));
    }

    /// <summary>Ersetzt den Bestand komplett und verwirft Undo/Redo (z. B. nach Zuschneiden).</summary>
    public void Reset(IEnumerable<Annotation> annotations)
    {
        _annotations.Clear();
        _annotations.AddRange(annotations);
        _undo.Clear();
        _redo.Clear();
        Recount();
    }

    public void RemoveAt(int index)
    {
        if (index < 0 || index >= _annotations.Count) return;
        Apply(new Change.Remove(index, _annotations[index]));
    }

    public void Replace(int index, Annotation annotation)
    {
        if (index < 0 || index >= _annotations.Count || Equals(_annotations[index], annotation)) return;
        Apply(new Change.Replace(index, _annotations[index], annotation));
    }

    public void Undo()
    {
        if (_undo.Count == 0) return;
        var change = _undo.Pop();
        Perform(Inverse(change));
        _redo.Push(change);
    }

    public void Redo()
    {
        if (_redo.Count == 0) return;
        var change = _redo.Pop();
        Perform(change);
        _undo.Push(change);
    }

    private void Apply(Change change)
    {
        Perform(change);
        _undo.Push(change);
        _redo.Clear();
    }

    private void Perform(Change change)
    {
        switch (change)
        {
            case Change.Add a: _annotations.Add(a.Item); break;
            case Change.AddMany m: _annotations.AddRange(m.Items); break;
            case Change.RemoveLast l: _annotations.RemoveRange(Math.Max(0, _annotations.Count - l.Items.Count), Math.Min(l.Items.Count, _annotations.Count)); break;
            case Change.Insert i: _annotations.Insert(Math.Min(i.Index, _annotations.Count), i.Item); break;
            case Change.Remove r: if (r.Index < _annotations.Count) _annotations.RemoveAt(r.Index); break;
            case Change.Replace p: if (p.Index < _annotations.Count) _annotations[p.Index] = p.New; break;
        }
        Recount();
    }

    private Change Inverse(Change change) => change switch
    {
        Change.Add a => new Change.Remove(_annotations.Count - 1, a.Item),
        Change.AddMany m => new Change.RemoveLast(m.Items),
        Change.RemoveLast l => new Change.AddMany(l.Items),
        Change.Insert i => new Change.Remove(i.Index, i.Item),
        Change.Remove r => new Change.Insert(r.Index, r.Item),
        Change.Replace p => new Change.Replace(p.Index, p.New, p.Old),
        _ => throw new ArgumentOutOfRangeException(nameof(change)),
    };

    private void Recount()
    {
        int highest = 0;
        foreach (var a in _annotations) if (a is Annotation.Counter c && c.Number > highest) highest = c.Number;
        NextCounter = highest + 1;
    }
}
