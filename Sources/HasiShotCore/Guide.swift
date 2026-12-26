import Foundation

/// Ein Schritt der Anleitung: Bilddatei + eine Zeile Beschreibung.
public struct GuideStep: Codable, Equatable, Identifiable {
    public var id: UUID
    public var imageFile: String   // Dateiname im Anleitung-Ordner
    public var caption: String
    public var createdAt: Date

    public init(id: UUID = UUID(), imageFile: String, caption: String, createdAt: Date = Date()) {
        self.id = id
        self.imageFile = imageFile
        self.caption = caption
        self.createdAt = createdAt
    }
}

public struct Guide: Codable, Equatable {
    public var title: String
    public var customer: String
    public var steps: [GuideStep]

    public init(title: String = "", customer: String = "", steps: [GuideStep] = []) {
        self.title = title
        self.customer = customer
        self.steps = steps
    }
}

/// Persistenz: `<ordner>/Anleitung.json` + Bilder in `<ordner>/Anleitung/`.
public final class GuideStorage {
    public let baseDirectory: URL
    public var imagesDirectory: URL { baseDirectory.appendingPathComponent("Anleitung", isDirectory: true) }
    public var jsonURL: URL { baseDirectory.appendingPathComponent("Anleitung.json") }

    public init(baseDirectory: URL) {
        self.baseDirectory = baseDirectory
    }

    public func load() -> Guide {
        guard let data = try? Data(contentsOf: jsonURL), let guide = try? JSONDecoder().decode(Guide.self, from: data) else { return Guide() }
        // Schritte ohne Bilddatei still verwerfen
        var cleaned = guide
        cleaned.steps = guide.steps.filter { FileManager.default.fileExists(atPath: imageURL(for: $0).path) }
        return cleaned
    }

    public func save(_ guide: Guide) throws {
        try FileManager.default.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(guide).write(to: jsonURL)
    }

    /// Legt die Bilddatei ab und liefert den neuen Schritt (noch nicht in der Anleitung).
    public func addImage(pngData: Data, caption: String) throws -> GuideStep {
        try FileManager.default.createDirectory(at: imagesDirectory, withIntermediateDirectories: true)
        let step = GuideStep(imageFile: "step-\(UUID().uuidString.lowercased()).png", caption: caption)
        try pngData.write(to: imageURL(for: step))
        return step
    }

    public func imageURL(for step: GuideStep) -> URL { imagesDirectory.appendingPathComponent(step.imageFile) }

    /// Entfernt Bilddateien, die zu keinem Schritt mehr gehören.
    public func removeOrphans(keeping guide: Guide) {
        let keep = Set(guide.steps.map(\.imageFile))
        guard let files = try? FileManager.default.contentsOfDirectory(atPath: imagesDirectory.path) else { return }
        for file in files where file.hasPrefix("step-") && !keep.contains(file) {
            try? FileManager.default.removeItem(at: imagesDirectory.appendingPathComponent(file))
        }
    }
}
