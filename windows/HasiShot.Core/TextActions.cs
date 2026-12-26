using System.Text.RegularExpressions;

namespace HasiShot.Core;

/// <summary>Ein erkanntes Wort mit Rahmen in Bildpixeln (Ursprung oben links).</summary>
public sealed record OcrWord(string Text, Rc Box);

public sealed record OcrLine(IReadOnlyList<OcrWord> Words)
{
    /// <summary>Wörter mit je einem Leerzeichen — so wie sie auch die Schwärzen-Suche sieht.</summary>
    public string Text => string.Join(" ", Words.Select(w => w.Text));

    public Rc Box => Union(Words.Select(w => w.Box));

    internal static Rc Union(IEnumerable<Rc> boxes)
    {
        double minX = double.MaxValue, minY = double.MaxValue, maxX = double.MinValue, maxY = double.MinValue;
        foreach (var b in boxes) { minX = Math.Min(minX, b.X); minY = Math.Min(minY, b.Y); maxX = Math.Max(maxX, b.X + b.W); maxY = Math.Max(maxY, b.Y + b.H); }
        return minX == double.MaxValue ? new Rc(0, 0, 0, 0) : new Rc(minX, minY, maxX - minX, maxY - minY);
    }
}

/// <summary>Position eines Worts: Zeile und Wort in der Zeile.</summary>
public readonly record struct WordRef(int Line, int Word) : IComparable<WordRef>
{
    public int CompareTo(WordRef other) => Line != other.Line ? Line.CompareTo(other.Line) : Word.CompareTo(other.Word);
}

public enum RedactionKind { Email, Phone, Iban }

public static class RedactionKinds
{
    public static readonly RedactionKind[] All = { RedactionKind.Email, RedactionKind.Phone, RedactionKind.Iban };

    public static string Title(RedactionKind kind) => kind switch
    {
        RedactionKind.Email => "E-Mail-Adressen",
        RedactionKind.Phone => "Telefonnummern",
        _ => "IBAN",
    };
}

/// <summary>
/// Ergebnis der Texterkennung mit Wortrahmen — Grundlage für „Text scannen“ wie im Snipping Tool:
/// Wörter im Bild markieren, auswählen, kopieren und sensible Stellen schnell schwärzen.
/// </summary>
public sealed class OcrResult
{
    /// <summary>In Lesereihenfolge: oben nach unten, innerhalb einer Zeile links nach rechts.</summary>
    public IReadOnlyList<OcrLine> Lines { get; }

    public OcrResult(IEnumerable<OcrLine> lines)
    {
        var list = lines
            .Where(l => l.Words.Count > 0)
            .Select(l => new OcrLine(l.Words.OrderBy(w => w.Box.X).ToList()))
            .ToList();
        list.Sort((a, b) =>
        {
            Rc ba = a.Box, bb = b.Box;
            double ma = ba.Y + ba.H / 2, mb = bb.Y + bb.H / 2;
            // Gleiche Höhe (Mitten innerhalb der halben Zeilenhöhe): links vor rechts.
            if (Math.Abs(ma - mb) < Math.Min(ba.H, bb.H) / 2) return ba.X.CompareTo(bb.X);
            return ma.CompareTo(mb);
        });
        Lines = list;
    }

    public bool IsEmpty => Lines.Count == 0;

    public IReadOnlyList<WordRef> AllWords =>
        Lines.SelectMany((line, l) => line.Words.Select((_, w) => new WordRef(l, w))).ToList();

    public OcrWord? Word(WordRef r) =>
        r.Line >= 0 && r.Line < Lines.Count && r.Word >= 0 && r.Word < Lines[r.Line].Words.Count ? Lines[r.Line].Words[r.Word] : null;

    /// <summary>Wort unter dem Punkt (mit kleiner Toleranz), sonst null.</summary>
    public WordRef? WordAt(Pt p, double tolerance = 3)
    {
        foreach (var r in AllWords)
        {
            var b = Word(r)!.Box;
            if (p.X >= b.X - tolerance && p.X <= b.X + b.W + tolerance && p.Y >= b.Y - tolerance && p.Y <= b.Y + b.H + tolerance) return r;
        }
        return null;
    }

    /// <summary>Wörter, die das gezogene Rechteck berühren.</summary>
    public HashSet<WordRef> WordsIn(Rc rect) =>
        AllWords.Where(r => Intersects(Word(r)!.Box, rect)).ToHashSet();

    /// <summary>Alle Wörter der Zeile, in der <paramref name="r"/> liegt (Doppelklick).</summary>
    public HashSet<WordRef> LineOf(WordRef r) =>
        r.Line < 0 || r.Line >= Lines.Count ? new() : Lines[r.Line].Words.Select((_, i) => new WordRef(r.Line, i)).ToHashSet();

    /// <summary>Text der Auswahl: Wörter einer Zeile mit Leerzeichen, Zeilen mit Zeilenumbruch.</summary>
    public string TextOf(IEnumerable<WordRef> selection) =>
        string.Join("\n", selection.OrderBy(r => r).GroupBy(r => r.Line)
            .Select(g => string.Join(" ", g.Select(r => Word(r)?.Text).Where(t => t != null))));

    public string AllText => string.Join("\n", Lines.Select(l => l.Text));

    // MARK: Schnell schwärzen

    /// <summary>Wörter, die zu einem Treffer der gewählten Arten gehören.</summary>
    public HashSet<WordRef> SensitiveWords(IEnumerable<RedactionKind> kinds)
    {
        var kindSet = kinds.ToHashSet();
        var result = new HashSet<WordRef>();
        for (int l = 0; l < Lines.Count; l++)
        {
            var line = Lines[l];
            var ranges = new List<(int Start, int End)>();
            int pos = 0;
            foreach (var w in line.Words) { ranges.Add((pos, pos + w.Text.Length)); pos += w.Text.Length + 1; }
            foreach (var (start, length) in Matches(line.Text, kindSet))
                for (int i = 0; i < ranges.Count; i++)
                    if (ranges[i].Start < start + length && start < ranges[i].End) result.Add(new WordRef(l, i));
        }
        return result;
    }

    /// <summary>Rechtecke zum Abdecken: benachbarte Wörter einer Zeile werden zu einem Balken zusammengefasst.</summary>
    public List<Rc> RedactionBoxes(IEnumerable<WordRef> selection, double padding = 2)
    {
        var set = selection.ToHashSet();
        var boxes = new List<Rc>();
        for (int l = 0; l < Lines.Count; l++)
        {
            var run = new List<Rc>();
            for (int i = 0; i < Lines[l].Words.Count; i++)
            {
                if (set.Contains(new WordRef(l, i))) { run.Add(Lines[l].Words[i].Box); continue; }
                if (run.Count > 0) { boxes.Add(Pad(OcrLine.Union(run), padding)); run.Clear(); }
            }
            if (run.Count > 0) boxes.Add(Pad(OcrLine.Union(run), padding));
        }
        return boxes;
    }

    // MARK: Muster

    private static readonly Regex EmailPattern = new(@"[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}", RegexOptions.CultureInvariant);
    /// <summary>Deutsche und internationale Schreibweisen: +49 7042 16391, 07042/16391, 0171-3920000, (07042) 16391.</summary>
    private static readonly Regex PhonePattern = new(@"(?<![\w+])(?:\+|00|0|\(0)[0-9][0-9 /().\-]{4,}[0-9]", RegexOptions.CultureInvariant);
    private static readonly Regex DatePattern = new(@"^\(?0?[0-9]{1,2}\.[0-9]{1,2}\.[0-9]{2,4}\)?$", RegexOptions.CultureInvariant);
    private static readonly Regex IbanPattern = new(@"\b[A-Z]{2}[0-9]{2}(?: ?[A-Z0-9]){11,30}\b", RegexOptions.CultureInvariant);

    /// <summary>Trefferbereiche (Start, Länge) in einer Zeile.</summary>
    public static List<(int Start, int Length)> Matches(string text, ISet<RedactionKind> kinds)
    {
        var emails = EmailPattern.Matches(text).Select(m => (m.Index, m.Length)).ToList();
        var ibans = IbanPattern.Matches(text)
            .Where(m => m.Value.Replace(" ", "").Length is >= 15 and <= 34)
            .Select(m => (m.Index, m.Length)).ToList();
        // Ziffern in einer IBAN oder E-Mail sind keine Telefonnummer — auch wenn nur Telefon gewählt ist.
        var taken = emails.Concat(ibans).ToList();
        var phones = PhonePattern.Matches(text)
            .Where(m =>
            {
                int digits = m.Value.Count(char.IsAsciiDigit);
                if (digits < 7 || digits > 15) return false;
                if (DatePattern.IsMatch(m.Value.Trim())) return false;
                return !taken.Any(t => t.Index < m.Index + m.Length && m.Index < t.Index + t.Length);
            })
            .Select(m => (m.Index, m.Length)).ToList();
        var found = new List<(int, int)>();
        if (kinds.Contains(RedactionKind.Email)) found.AddRange(emails);
        if (kinds.Contains(RedactionKind.Iban)) found.AddRange(ibans);
        if (kinds.Contains(RedactionKind.Phone)) found.AddRange(phones);
        return found;
    }

    private static bool Intersects(Rc a, Rc b) => a.X < b.X + b.W && b.X < a.X + a.W && a.Y < b.Y + b.H && b.Y < a.Y + a.H;

    private static Rc Pad(Rc r, double p) => new(r.X - p, r.Y - p, r.W + p * 2, r.H + p * 2);
}

/// <summary>Die letzten Aufnahmen, neueste zuerst, mit fester Obergrenze.</summary>
public sealed class CaptureHistory<T>
{
    private readonly List<T> _items = new();
    public int Limit { get; }
    public IReadOnlyList<T> Items => _items;
    public T? Latest => _items.Count > 0 ? _items[0] : default;

    public CaptureHistory(int limit = 10) => Limit = Math.Max(1, limit);

    /// <summary>Neu oben einfügen. <paramref name="sameAs"/>: ersetzt einen vorhandenen Eintrag derselben Aufnahme.</summary>
    public void Push(T item, Func<T, bool>? sameAs = null)
    {
        if (sameAs != null) { int i = _items.FindIndex(x => sameAs(x)); if (i >= 0) _items.RemoveAt(i); }
        _items.Insert(0, item);
        if (_items.Count > Limit) _items.RemoveRange(Limit, _items.Count - Limit);
    }
}
