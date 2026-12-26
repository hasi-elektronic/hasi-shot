using System.Text.Json;
using System.Text.Json.Serialization;

namespace HasiShot.Core;

/// <summary>Ein Schritt der Anleitung: Bilddatei + eine Zeile Beschreibung.</summary>
public sealed class GuideStep
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public string ImageFile { get; set; } = "";
    public string Caption { get; set; } = "";
    public DateTime CreatedAt { get; set; } = DateTime.Now;
}

public sealed class Guide
{
    public string Title { get; set; } = "";
    public string Customer { get; set; } = "";
    public List<GuideStep> Steps { get; set; } = new();
}

/// <summary>Persistenz: &lt;ordner&gt;/Anleitung.json + Bilder in &lt;ordner&gt;/Anleitung/.</summary>
public sealed class GuideStorage
{
    private static readonly JsonSerializerOptions Options = new() { WriteIndented = true, DefaultIgnoreCondition = JsonIgnoreCondition.Never };

    public string BaseDirectory { get; }
    public string ImagesDirectory => Path.Combine(BaseDirectory, "Anleitung");
    public string JsonPath => Path.Combine(BaseDirectory, "Anleitung.json");

    public GuideStorage(string baseDirectory) { BaseDirectory = baseDirectory; }

    public Guide Load()
    {
        try
        {
            if (!File.Exists(JsonPath)) return new Guide();
            var guide = JsonSerializer.Deserialize<Guide>(File.ReadAllText(JsonPath), Options) ?? new Guide();
            guide.Steps = guide.Steps.Where(s => File.Exists(ImagePath(s))).ToList();
            return guide;
        }
        catch { return new Guide(); }
    }

    public void Save(Guide guide)
    {
        Directory.CreateDirectory(BaseDirectory);
        File.WriteAllText(JsonPath, JsonSerializer.Serialize(guide, Options));
    }

    /// <summary>Legt die Bilddatei ab und liefert den neuen Schritt (noch nicht in der Anleitung).</summary>
    public GuideStep AddImage(byte[] pngData, string caption)
    {
        Directory.CreateDirectory(ImagesDirectory);
        var step = new GuideStep { ImageFile = $"step-{Guid.NewGuid():D}.png", Caption = caption };
        File.WriteAllBytes(ImagePath(step), pngData);
        return step;
    }

    public string ImagePath(GuideStep step) => Path.Combine(ImagesDirectory, step.ImageFile);

    public void RemoveOrphans(Guide guide)
    {
        if (!Directory.Exists(ImagesDirectory)) return;
        var keep = guide.Steps.Select(s => s.ImageFile).ToHashSet();
        foreach (var file in Directory.GetFiles(ImagesDirectory, "step-*"))
            if (!keep.Contains(Path.GetFileName(file))) { try { File.Delete(file); } catch { } }
    }
}
