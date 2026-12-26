using HasiShot.Core;
using Xunit;
using static HasiShot.Core.AnnotationGeometry;

/// <summary>Drehen von Text/Stempel, Fokus, Sammel-Undo, Text scannen (Auswahl, Schwärzen), Verlauf — wie auf dem Mac.</summary>
public class NewFeaturesTests
{
    private static readonly Rgb Red = new(255, 0, 0);
    /// <summary>Feste Textmaße: 10 px je Zeichen, Höhe = Schriftgröße.</summary>
    private static (double, double) Measure(string s, double f) => (s.Length * 10, f);

    private static Pt Dir(double degrees, double r = 50) =>
        new(Math.Sin(degrees * Math.PI / 180) * r, -Math.Cos(degrees * Math.PI / 180) * r);

    // MARK: Drehen

    [Fact]
    public void AngleFromHandleDirection()
    {
        var c = new Pt(100, 100);
        Assert.Equal(0, Angle(c, new Pt(100, 50)), 9);
        Assert.Equal(90, Angle(c, new Pt(150, 100)), 9);
        Assert.Equal(180, Angle(c, new Pt(100, 150)), 9);
        Assert.Equal(-90, Angle(c, new Pt(50, 100)), 9);
    }

    [Fact]
    public void AngleSnapsNearRightAnglesAndToSteps()
    {
        var c = new Pt(0, 0);
        Assert.Equal(0, Angle(c, Dir(3)), 9);
        Assert.Equal(10, Angle(c, Dir(10)), 6);
        Assert.Equal(30, Angle(c, Dir(37), 15), 9);
    }

    [Fact]
    public void NormalizedAngles()
    {
        Assert.Equal(10, Normalized(370), 9);
        Assert.Equal(170, Normalized(-190), 9);
        Assert.Equal(180, Normalized(180), 9);
        Assert.Equal(180, Normalized(-180), 9);
    }

    [Fact]
    public void RotatedTextHitTestUsesRotatedFrame()
    {
        // Text 100×20 bei (0,0), Mitte (50,10). 90° gedreht steht er senkrecht: x 40…60, y −40…60.
        var text = new Annotation.Text(new Pt(0, 0), new string('x', 10), Red, 20, 90);
        Assert.Equal(0, HitTest(new Pt(50, 55), new[] { text }, 12, Measure));
        Assert.Equal(-1, HitTest(new Pt(95, 10), new[] { text }, 12, Measure));
        var box = BoundingBox(text, 12, Measure);
        Assert.Equal(20, box.W, 6);
        Assert.Equal(100, box.H, 6);
        Assert.Equal(50, box.X + box.W / 2, 6);
        Assert.Equal(10, box.Y + box.H / 2, 6);
    }

    [Fact]
    public void RotateHandleSitsAboveAndRotatesWithAnnotation()
    {
        var text = new Annotation.Text(new Pt(0, 0), "xxxxxxxxxx", Red, 20);
        Assert.Empty(Handles(text));
        var h = Handles(text, Measure);
        Assert.Single(h);
        Assert.Equal(Handle.Rotate, h[0].Handle);
        Assert.Equal(50, h[0].Point.X, 6);
        Assert.Equal(-RotateHandleDistance, h[0].Point.Y, 6);

        var rotated = Resize(text, Handle.Rotate, new Pt(200, 10), Measure);
        Assert.Equal(90, Rotation(rotated)!.Value, 9);
        var moved = Handles(rotated, Measure)[0].Point;
        Assert.Equal(50 + 10 + RotateHandleDistance, moved.X, 6);
        Assert.Equal(10, moved.Y, 6);
        Assert.Equal(Handle.Rotate, HandleHit(moved, rotated, 4, Measure));
    }

    [Fact]
    public void StampKeepsRotationWhenMoved()
    {
        var stamp = new Annotation.Stamp(new Pt(10, 10), "OK", Red, 30);
        Assert.Equal(new Annotation.Stamp(new Pt(15, 15), "OK", Red, 30), Translate(stamp, 5, 5));
        Assert.Equal(StampMetrics.AngleDegrees, Rotation(new Annotation.Stamp(new Pt(0, 0), "A", Red)));
        Assert.Null(Rotation(new Annotation.Blur(new Rc(0, 0, 1, 1))));
    }

    // MARK: Fokus

    [Fact]
    public void SpotlightHitsOnlyNearBorderAndResizes()
    {
        var s = new Annotation.Spotlight(new Rc(0, 0, 100, 100));
        Assert.Equal(0, HitTest(new Pt(2, 50), new[] { s }, 12, Measure));
        Assert.Equal(-1, HitTest(new Pt(50, 50), new[] { s }, 12, Measure));
        Assert.Equal(8, Handles(s).Count);
        Assert.Equal(new Annotation.Spotlight(new Rc(0, 0, 150, 100)), Resize(s, Handle.Right, new Pt(150, 0)));
    }

    // MARK: Sammel-Undo

    [Fact]
    public void AddAllIsOneUndoStep()
    {
        var store = new AnnotationStore();
        var blur = new Annotation.Blur(new Rc(0, 0, 0, 0));
        store.Add(blur);
        store.AddAll(new Annotation[] { new Annotation.FilledRect(new Rc(1, 1, 2, 2), new Rgb(0, 0, 0)), new Annotation.FilledRect(new Rc(5, 5, 2, 2), new Rgb(0, 0, 0)) });
        Assert.Equal(3, store.Annotations.Count);
        store.Undo();
        Assert.Equal(new Annotation[] { blur }, store.Annotations);
        store.Redo();
        Assert.Equal(3, store.Annotations.Count);
        store.AddAll(Array.Empty<Annotation>());
        store.Undo();
        Assert.Equal(new Annotation[] { blur }, store.Annotations);
    }

    // MARK: Text scannen

    private static OcrResult Sample()
    {
        static OcrLine Words(double y, params string[] texts)
        {
            double x = 10;
            var list = new List<OcrWord>();
            foreach (var t in texts) { list.Add(new OcrWord(t, new Rc(x, y, t.Length * 8, 14))); x += t.Length * 8 + 6; }
            return new OcrLine(list);
        }
        // Absichtlich ungeordnet: die zweite Zeile kommt zuerst.
        return new OcrResult(new[]
        {
            Words(40, "Tel.", "07042/16391", "oder", "0171", "3920000"),
            Words(10, "Kontakt:", "info@hasi-elektronic.de"),
            Words(70, "IBAN", "DE89", "3704", "0044", "0532", "0130", "00"),
            Words(100, "Termin", "24.11.2026", "Rechnung", "12345678"),
        });
    }

    [Fact]
    public void LinesAreInReadingOrder()
    {
        var r = Sample();
        Assert.Equal("Kontakt: info@hasi-elektronic.de", r.Lines[0].Text);
        Assert.StartsWith("Kontakt: info@hasi-elektronic.de\nTel. 07042/16391", r.AllText);
    }

    [Fact]
    public void SelectionByRectangleAndText()
    {
        var r = Sample();
        Assert.Equal("Tel. 07042/16391", r.TextOf(r.WordsIn(new Rc(0, 42, 60, 4))));
        Assert.Equal("Kontakt:\nTel.", r.TextOf(r.WordsIn(new Rc(0, 12, 30, 34))));
        Assert.Equal(new WordRef(1, 0), r.WordAt(new Pt(12, 45)));
        Assert.Null(r.WordAt(new Pt(900, 45)));
        Assert.Equal("Kontakt: info@hasi-elektronic.de", r.TextOf(r.LineOf(new WordRef(0, 1))));
    }

    [Fact]
    public void RedactionFindsEmailPhoneIbanButNotDatesOrPlainNumbers()
    {
        var r = Sample();
        Assert.Equal("info@hasi-elektronic.de", r.TextOf(r.SensitiveWords(new[] { RedactionKind.Email })));
        Assert.Equal("07042/16391 0171 3920000", r.TextOf(r.SensitiveWords(new[] { RedactionKind.Phone })));
        Assert.Equal("DE89 3704 0044 0532 0130 00", r.TextOf(r.SensitiveWords(new[] { RedactionKind.Iban })));
        var all = r.TextOf(r.SensitiveWords(RedactionKinds.All));
        Assert.DoesNotContain("24.11.2026", all);
        Assert.DoesNotContain("12345678", all);
    }

    [Theory]
    [InlineData("+49 7042 16391", true)]
    [InlineData("0049 7042 16391", true)]
    [InlineData("(07042) 16391", true)]
    [InlineData("0171-3920000", true)]
    [InlineData("07042/16391", true)]
    [InlineData("12.03.2026", false)]
    [InlineData("Preis 0,99", false)]
    [InlineData("PLZ 71665", false)]
    [InlineData("v1.10.1", false)]
    public void PhoneFormats(string text, bool expected)
    {
        var found = OcrResult.Matches($"Ruf an: {text} bitte", new HashSet<RedactionKind> { RedactionKind.Phone });
        Assert.Equal(expected, found.Count > 0);
    }

    [Fact]
    public void RedactionBoxesMergeNeighbours()
    {
        var r = Sample();
        var boxes = r.RedactionBoxes(r.SensitiveWords(new[] { RedactionKind.Phone }), 0);
        Assert.Equal(2, boxes.Count);
        var a = r.Word(new WordRef(1, 3))!.Box;
        var b = r.Word(new WordRef(1, 4))!.Box;
        Assert.Equal(new Rc(a.X, a.Y, b.X + b.W - a.X, a.H), boxes[1]);
    }

    // MARK: Verlauf

    [Fact]
    public void HistoryKeepsNewestFirstWithLimitAndReplacesSame()
    {
        var h = new CaptureHistory<(int Id, string Note)>(3);
        for (int i = 1; i <= 4; i++) h.Push((i, "v1"));
        Assert.Equal(new[] { 4, 3, 2 }, h.Items.Select(x => x.Id));
        h.Push((3, "v2"), x => x.Id == 3);
        Assert.Equal(new[] { 3, 4, 2 }, h.Items.Select(x => x.Id));
        Assert.Equal("v2", h.Latest.Note);
    }
}
