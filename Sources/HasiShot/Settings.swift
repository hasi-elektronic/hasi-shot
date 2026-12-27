import AppKit
import ServiceManagement
import HasiShotCore

/// Ein selbst angelegter Stempel: Text, frei gewählte Farbe (als #RRGGBB), optional mit Tagesdatum.
struct StampDefinition: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var text: String
    var colorHex: String
    var withDate: Bool

    init(id: UUID = UUID(), text: String, colorHex: String, withDate: Bool) {
        self.id = id; self.text = text; self.colorHex = colorHex; self.withDate = withDate
    }

    init(text: String, color: NSColor, withDate: Bool) {
        self.init(text: text, colorHex: color.hexString, withDate: withDate)
    }

    static let defaults: [StampDefinition] = [
        StampDefinition(text: "ERLEDIGT", color: Palette.colors[2].color, withDate: true),
        StampDefinition(text: "GEPRÜFT", color: Palette.colors[3].color, withDate: false),
        StampDefinition(text: "WICHTIG", color: Palette.colors[0].color, withDate: false),
    ]

    var color: NSColor {
        get { NSColor(hex: colorHex) ?? Palette.colors[0].color }
        set { colorHex = newValue.hexString }
    }

    // Ältere Einträge (bis 1.8.0) speicherten einen Paletten-Index statt einer Farbe.
    private enum CodingKeys: String, CodingKey { case id, text, colorHex, colorIndex, withDate }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        text = try c.decode(String.self, forKey: .text)
        withDate = try c.decodeIfPresent(Bool.self, forKey: .withDate) ?? false
        if let hex = try c.decodeIfPresent(String.self, forKey: .colorHex), NSColor(hex: hex) != nil {
            colorHex = hex
        } else {
            let index = try c.decodeIfPresent(Int.self, forKey: .colorIndex) ?? 0
            colorHex = Palette.colors[min(max(index, 0), Palette.colors.count - 1)].color.hexString
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encode(text, forKey: .text)
        try c.encode(colorHex, forKey: .colorHex); try c.encode(withDate, forKey: .withDate)
    }

    /// Fertiger Text, wie er aufs Bild kommt.
    var resolvedText: String {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard withDate else { return t }
        let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "dd.MM.yyyy"
        return t.isEmpty ? f.string(from: Date()) : "\(t) \(f.string(from: Date()))"
    }
}

extension NSColor {
    /// `#RRGGBB` → Farbe; nil bei Unsinn.
    convenience init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }

    var hexString: String {
        let c = usingColorSpace(.sRGB) ?? self
        return String(format: "#%02X%02X%02X", Int(round(c.redComponent * 255)), Int(round(c.greenComponent * 255)), Int(round(c.blueComponent * 255)))
    }
}

/// Einstellungen in UserDefaults. Änderungen posten `Settings.changed`.
enum Settings {
    static let changed = Notification.Name("HasiShotSettingsChanged")
    private static let d = UserDefaults.standard

    // Tastenkürzel: gespeichert als JSON; „aus“ = explizit leerer Wert.
    static var hotkeyRegion: HotKeySetting? {
        get { hotKey(forKey: "hotkeyRegion", default: .f2) }
        set { setHotKey(newValue, forKey: "hotkeyRegion") }
    }
    static var hotkeyRegionAlt: HotKeySetting? {
        get { hotKey(forKey: "hotkeyRegionAlt", default: .optionA) }
        set { setHotKey(newValue, forKey: "hotkeyRegionAlt") }
    }
    static var hotkeyFullScreen: HotKeySetting? {
        get { hotKey(forKey: "hotkeyFullScreen", default: .shiftF2) }
        set { setHotKey(newValue, forKey: "hotkeyFullScreen") }
    }
    static var hotkeyRecord: HotKeySetting? {
        get { hotKey(forKey: "hotkeyRecord", default: .controlF2) }
        set { setHotKey(newValue, forKey: "hotkeyRecord") }
    }
    static var copyOnCapture: Bool {
        get { d.object(forKey: "copyOnCapture") as? Bool ?? true }
        set { d.set(newValue, forKey: "copyOnCapture"); notify() }
    }

    private static func hotKey(forKey key: String, default value: HotKeySetting) -> HotKeySetting? {
        guard let data = d.data(forKey: key) else { return value }
        if data.isEmpty { return nil }
        return try? JSONDecoder().decode(HotKeySetting.self, from: data)
    }

    private static func setHotKey(_ setting: HotKeySetting?, forKey key: String) {
        let data = setting.flatMap { try? JSONEncoder().encode($0) } ?? Data()
        d.set(data, forKey: key)
        notify()
    }
    static var saveFolder: URL? {
        get { d.string(forKey: "saveFolder").map { URL(fileURLWithPath: $0, isDirectory: true) } }
        set { d.set(newValue?.path, forKey: "saveFolder"); Exporter.autoSaveDirectoryOverride = newValue; notify() }
    }
    static var defaultColorIndex: Int {
        get { min(max(d.integer(forKey: "defaultColorIndex"), 0), Palette.colors.count - 1) }
        set { d.set(newValue, forKey: "defaultColorIndex"); notify() }
    }
    /// Zuletzt frei gewählte Farbe (Farbpalette im Editor). Ohne notify(): ändert sich beim Ziehen im Farbkreis laufend.
    static var customColor: NSColor {
        get { d.string(forKey: "customColor").flatMap { NSColor(hex: $0) } ?? NSColor(srgbRed: 0.58, green: 0.29, blue: 0.85, alpha: 1) }
        set { d.set(newValue.hexString, forKey: "customColor") }
    }
    static var defaultWidthIndex: Int {
        get { d.object(forKey: "defaultWidthIndex") as? Int ?? 1 }
        set { d.set(newValue, forKey: "defaultWidthIndex"); notify() }
    }
    private static let legacyMigrationKey = "legacyHasiWatermarkMigrated"

    private static func ensureWatermarkMigrated() {
        guard !d.bool(forKey: legacyMigrationKey) else { return }
        let state = WatermarkDefaults.migrate(
            enabled: d.object(forKey: "watermarkEnabled") as? Bool,
            text: d.string(forKey: "watermarkText"),
            migrated: false
        )
        d.set(state.enabled, forKey: "watermarkEnabled")
        d.set(state.text, forKey: "watermarkText")
        d.set(true, forKey: legacyMigrationKey)
    }

    static var watermarkEnabled: Bool {
        get { ensureWatermarkMigrated(); return d.object(forKey: "watermarkEnabled") as? Bool ?? false }
        set { d.set(true, forKey: legacyMigrationKey); d.set(newValue, forKey: "watermarkEnabled"); notify() }
    }
    static var watermarkText: String {
        get { ensureWatermarkMigrated(); return d.string(forKey: "watermarkText") ?? "" }
        set { d.set(true, forKey: legacyMigrationKey); d.set(newValue, forKey: "watermarkText"); notify() }
    }
    static var watermarkDate: Bool {
        get { d.object(forKey: "watermarkDate") as? Bool ?? true }
        set { d.set(newValue, forKey: "watermarkDate"); notify() }
    }
    /// Eigene Stempel. Leere Liste ist erlaubt — dann bietet der Editor keine an.
    static var stamps: [StampDefinition] {
        get {
            guard let data = d.data(forKey: "stamps") else { return StampDefinition.defaults }
            return (try? JSONDecoder().decode([StampDefinition].self, from: data)) ?? StampDefinition.defaults
        }
        set { d.set((try? JSONEncoder().encode(newValue)) ?? Data(), forKey: "stamps"); notify() }
    }
    static var autostart: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do { if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
            catch { NSLog("HasiShot: Autostart fehlgeschlagen: %@", error.localizedDescription) }
            notify()
        }
    }

    /// Fertiger Wasserzeichen-Text oder nil, wenn deaktiviert.
    static var watermarkString: String? {
        guard watermarkEnabled else { return nil }
        let text = watermarkText.trimmingCharacters(in: .whitespaces)
        guard watermarkDate else { return text.isEmpty ? nil : text }
        let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "dd.MM.yyyy"
        return text.isEmpty ? f.string(from: Date()) : "\(text) · \(f.string(from: Date()))"
    }

    static func applyAtLaunch() { ensureWatermarkMigrated(); Exporter.autoSaveDirectoryOverride = saveFolder }

    private static func notify() { NotificationCenter.default.post(name: changed, object: nil) }
}
