import AppKit
import UniformTypeIdentifiers

public enum Exporter {
    public static func pngData(_ image: NSImage) -> Data? {
        if let rep = image.representations.compactMap({ $0 as? NSBitmapImageRep }).first {
            return rep.representation(using: .png, properties: [:])
        }
        guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }

    @discardableResult
    public static func copy(_ image: NSImage, to pasteboard: NSPasteboard = .general) -> Bool {
        guard let png = pngData(image) else { return false }
        pasteboard.clearContents()
        pasteboard.setData(png, forType: .png)
        if let tiff = image.tiffRepresentation { pasteboard.setData(tiff, forType: .tiff) }
        return true
    }

    /// Screenshot als A4-PDF (ein Blatt, verlustfrei). Transparente Stellen werden weiß.
    public static func pdfData(_ image: NSImage) -> Data? {
        // Volle Pixelauflösung: erst die Bitmap selbst, sonst die Systemumwandlung.
        guard let cg = image.representations.compactMap({ ($0 as? NSBitmapImageRep)?.cgImage }).first
                ?? image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let w = cg.width, h = cg.height
        guard w > 0, h > 0, let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                                 space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let raw = ctx.data else { return nil }
        let rgba = raw.bindMemory(to: UInt8.self, capacity: w * h * 4)
        var rgb = Data(count: w * h * 3)
        rgb.withUnsafeMutableBytes { (out: UnsafeMutableRawBufferPointer) in
            let o = out.bindMemory(to: UInt8.self)
            for i in 0..<(w * h) {   // Bitmap-Kontext: erste Zeile im Speicher = oben
                o[i * 3] = rgba[i * 4]; o[i * 3 + 1] = rgba[i * 4 + 1]; o[i * 3 + 2] = rgba[i * 4 + 2]
            }
        }
        let size = image.size.width > 0 ? image.size : CGSize(width: w, height: h)
        return PdfWriter.singleImagePage(rgb: rgb, width: w, height: h, pointWidth: size.width, pointHeight: size.height)
    }

    public static func defaultFileName(date: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "yyyy-MM-dd HH-mm-ss"
        return "HasiShot \(f.string(from: date)).png"
    }

    /// Von den Einstellungen gesetzter Ordner; nil = Standard.
    public static var autoSaveDirectoryOverride: URL?

    /// Ordner für automatisch gespeicherte Screenshots: ~/Desktop/HasiShot (oder Einstellung).
    public static var autoSaveDirectory: URL {
        if let autoSaveDirectoryOverride { return autoSaveDirectoryOverride }
        let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first ?? FileManager.default.homeDirectoryForCurrentUser
        return desktop.appendingPathComponent("HasiShot", isDirectory: true)
    }

    /// Schreibt das PNG still in den Auto-Speichern-Ordner. Fehler werden ignoriert (Zwischenablage hat Vorrang).
    @discardableResult
    public static func autoSave(_ image: NSImage) -> URL? {
        guard let png = pngData(image) else { return nil }
        let dir = autoSaveDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(defaultFileName())
        return (try? png.write(to: url)) != nil ? url : nil
    }

    public enum FileFormat: Int { case png = 0, pdf = 1 }

    /// Zuletzt im Sichern-Dialog gewähltes Format.
    public static var lastFormat: FileFormat {
        get { FileFormat(rawValue: UserDefaults.standard.integer(forKey: "saveFormat")) ?? .png }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "saveFormat") }
    }

    /// true = gespeichert. false = abgebrochen oder Fehler (Fehler wird als Alert gezeigt).
    /// Im Dialog wählbar: PNG oder PDF (A4); die Wahl bleibt für das nächste Mal.
    @MainActor
    public static func save(_ image: NSImage) -> Bool {
        let panel = NSSavePanel()
        let base = defaultFileName().replacingOccurrences(of: ".png", with: "")
        let popup = NSPopUpButton(frame: .zero, pullsDown: false)
        popup.addItems(withTitles: ["PNG-Bild", "PDF-Dokument (A4)"])
        popup.selectItem(at: lastFormat.rawValue)
        let handler = FormatPopupHandler(panel: panel)
        popup.target = handler; popup.action = #selector(FormatPopupHandler.changed(_:))
        let label = NSTextField(labelWithString: "Format:")
        let row = NSStackView(views: [label, popup]); row.spacing = 8
        row.edgeInsets = NSEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)
        panel.accessoryView = row
        handler.apply(lastFormat)
        panel.nameFieldStringValue = base + (lastFormat == .pdf ? ".pdf" : ".png")
        try? FileManager.default.createDirectory(at: autoSaveDirectory, withIntermediateDirectories: true)
        panel.directoryURL = autoSaveDirectory
        let result = withExtendedLifetime(handler) { panel.runModal() }
        guard result == .OK, let url = panel.url else { return false }
        lastFormat = FileFormat(rawValue: popup.indexOfSelectedItem) ?? .png
        return write(image, to: url)
    }

    @MainActor
    private final class FormatPopupHandler: NSObject {
        weak var panel: NSSavePanel?
        init(panel: NSSavePanel) { self.panel = panel }
        func apply(_ format: FileFormat) {
            guard let panel else { return }
            panel.allowedContentTypes = [format == .pdf ? .pdf : .png]
            let name = (panel.nameFieldStringValue as NSString).deletingPathExtension
            if !name.isEmpty { panel.nameFieldStringValue = name + (format == .pdf ? ".pdf" : ".png") }
        }
        @objc func changed(_ sender: NSPopUpButton) { apply(FileFormat(rawValue: sender.indexOfSelectedItem) ?? .png) }
    }

    @MainActor
    public static func write(_ image: NSImage, to url: URL) -> Bool {
        let isPdf = url.pathExtension.lowercased() == "pdf"
        guard let data = isPdf ? pdfData(image) : pngData(image) else { return false }
        do { try data.write(to: url); return true } catch {
            let alert = NSAlert()
            alert.messageText = "Speichern fehlgeschlagen"
            alert.informativeText = error.localizedDescription
            alert.runModal()
            return false
        }
    }
}
