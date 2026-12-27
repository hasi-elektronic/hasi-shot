import AppKit
import HasiShotCore

/// Fenster „Anleitung“: Schritte ordnen, beschriften, als PDF ausgeben.
final class GuideWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    private let storage: GuideStorage
    private var guide: Guide
    private let titleField = NSTextField(string: "")
    private let customerField = NSTextField(string: "")
    private let table = NSTableView()
    private let countLabel = NSTextField(labelWithString: "")
    private var thumbnails: [UUID: NSImage] = [:]

    init(storage: GuideStorage) {
        self.storage = storage
        self.guide = storage.load()
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 720, height: 560), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = "HasiShot – Anleitung"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 600, height: 400)
        super.init(window: window)
        window.contentView = buildContent()
        window.center()
        reloadThumbnails()
    }

    required init?(coder: NSCoder) { fatalError("nicht unterstützt") }

    // MARK: Aufbau

    private func buildContent() -> NSView {
        titleField.placeholderString = "Titel der Anleitung, z. B. Outlook-Signatur einrichten"
        titleField.stringValue = guide.title
        titleField.delegate = self
        customerField.placeholderString = "Kunde (optional)"
        customerField.stringValue = guide.customer
        customerField.delegate = self
        let form = NSGridView(views: [[label("Titel"), titleField], [label("Kunde"), customerField]])
        form.rowSpacing = 8; form.columnSpacing = 10
        form.column(at: 0).xPlacement = .trailing

        let thumb = NSTableColumn(identifier: .init("thumb")); thumb.title = ""; thumb.width = 120; thumb.minWidth = 120; thumb.maxWidth = 120
        let number = NSTableColumn(identifier: .init("number")); number.title = "Nr."; number.width = 40; number.minWidth = 40; number.maxWidth = 50
        let caption = NSTableColumn(identifier: .init("caption")); caption.title = "Beschreibung (eine Zeile)"; caption.width = 400
        table.addTableColumn(thumb); table.addTableColumn(number); table.addTableColumn(caption)
        table.rowHeight = 76
        table.dataSource = self
        table.delegate = self
        table.usesAlternatingRowBackgroundColors = true
        table.allowsMultipleSelection = false
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder

        let up = NSButton(title: "↑ Nach oben", target: self, action: #selector(moveStepUp))
        let down = NSButton(title: "↓ Nach unten", target: self, action: #selector(moveStepDown))
        let remove = NSButton(title: "Entfernen", target: self, action: #selector(removeStep))
        let addFiles = NSButton(title: "Bilder hinzufügen…", target: self, action: #selector(addFromFiles))
        let clear = NSButton(title: "Neue Anleitung", target: self, action: #selector(clearGuide))
        countLabel.textColor = .secondaryLabelColor
        let export = NSButton(title: "PDF erstellen…", target: self, action: #selector(exportPDF))
        export.keyEquivalent = "\r"
        let spacer = NSView(); spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let buttons = NSStackView(views: [up, down, remove, addFiles, clear, spacer, countLabel, export])
        buttons.spacing = 8

        let hint = NSTextField(labelWithString: "Schritte sammelst du im Editor mit „Schritt hinzufügen“. Beschreibung direkt in der Liste bearbeiten.")
        hint.textColor = .secondaryLabelColor; hint.font = .systemFont(ofSize: 11)

        let stack = NSStackView(views: [form, hint, scroll, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let container = NSView()
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            form.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32),
            scroll.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32),
            buttons.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32),
            titleField.widthAnchor.constraint(greaterThanOrEqualToConstant: 400),
        ])
        return container
    }

    private func label(_ text: String) -> NSTextField {
        let l = NSTextField(labelWithString: text); l.font = .boldSystemFont(ofSize: NSFont.systemFontSize); return l
    }

    func present() {
        guide = storage.load()
        titleField.stringValue = guide.title
        customerField.stringValue = guide.customer
        reloadThumbnails()
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    private func reloadThumbnails() {
        thumbnails.removeAll()
        for step in guide.steps {
            if let image = NSImage(contentsOf: storage.imageURL(for: step)) { thumbnails[step.id] = image }
        }
        table.reloadData()
        countLabel.stringValue = "\(guide.steps.count) Schritt\(guide.steps.count == 1 ? "" : "e")"
    }

    private func persist() {
        guide.title = titleField.stringValue
        guide.customer = customerField.stringValue
        try? storage.save(guide)
    }

    // MARK: Tabelle

    func numberOfRows(in tableView: NSTableView) -> Int { guide.steps.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let step = guide.steps[row]
        switch tableColumn?.identifier.rawValue {
        case "thumb":
            let view = NSImageView(image: thumbnails[step.id] ?? NSImage())
            view.imageScaling = .scaleProportionallyUpOrDown
            return view
        case "number":
            let l = NSTextField(labelWithString: "\(row + 1)")
            l.font = .boldSystemFont(ofSize: 14)
            return l
        default:
            let field = NSTextField(string: step.caption)
            field.placeholderString = "Was passiert in diesem Schritt?"
            field.isBordered = false
            field.backgroundColor = .clear
            field.tag = row
            field.target = self
            field.action = #selector(captionEdited(_:))
            field.delegate = self
            return field
        }
    }

    @objc private func captionEdited(_ sender: NSTextField) {
        guard guide.steps.indices.contains(sender.tag) else { return }
        guide.steps[sender.tag].caption = sender.stringValue
        persist()
    }

    func controlTextDidChange(_ obj: Notification) {
        guard let field = obj.object as? NSTextField else { return }
        if field === titleField || field === customerField { persist(); return }
        if guide.steps.indices.contains(field.tag) { guide.steps[field.tag].caption = field.stringValue; persist() }
    }

    // MARK: Aktionen

    @objc private func moveStepUp() { move(by: -1) }
    @objc private func moveStepDown() { move(by: 1) }

    private func move(by delta: Int) {
        let row = table.selectedRow
        let target = row + delta
        guard row >= 0, guide.steps.indices.contains(target) else { return }
        guide.steps.swapAt(row, target)
        persist()
        table.reloadData()
        table.selectRowIndexes([target], byExtendingSelection: false)
    }

    @objc private func removeStep() {
        let row = table.selectedRow
        guard row >= 0 else { return }
        guide.steps.remove(at: row)
        persist()
        storage.removeOrphans(keeping: guide)
        reloadThumbnails()
    }

    @objc private func addFromFiles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg]
        panel.allowsMultipleSelection = true
        panel.directoryURL = storage.baseDirectory
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            guard let image = NSImage(contentsOf: url), let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                  let png = rep.representation(using: .png, properties: [:]),
                  let step = try? storage.addImage(pngData: png, caption: "") else { continue }
            guide.steps.append(step)
        }
        persist()
        reloadThumbnails()
    }

    @objc private func clearGuide() {
        let alert = NSAlert()
        alert.messageText = "Neue Anleitung beginnen?"
        alert.informativeText = "Alle \(guide.steps.count) Schritte werden entfernt."
        alert.addButton(withTitle: "Entfernen")
        alert.addButton(withTitle: "Abbrechen")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        guide = Guide()
        titleField.stringValue = ""
        customerField.stringValue = ""
        persist()
        storage.removeOrphans(keeping: guide)
        reloadThumbnails()
    }

    @objc private func exportPDF() {
        persist()
        guard !guide.steps.isEmpty else {
            let alert = NSAlert(); alert.messageText = "Noch keine Schritte"; alert.informativeText = "Im Editor „Schritt hinzufügen“ verwenden oder Bilder hinzufügen."; alert.runModal(); return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        let dateText = { () -> String in let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: Date()) }()
        let safeTitle = guide.title.replacingOccurrences(of: "/", with: "-").trimmingCharacters(in: .whitespaces)
        panel.nameFieldStringValue = "Anleitung \(safeTitle.isEmpty ? "" : safeTitle + " ")\(dateText).pdf"
        panel.directoryURL = storage.baseDirectory
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try GuideExporter.pdf(for: guide, storage: storage)
            try data.write(to: url)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([url as NSURL])
            NSWorkspace.shared.open(url)
        } catch {
            let alert = NSAlert(); alert.messageText = "PDF konnte nicht erstellt werden"; alert.informativeText = error.localizedDescription; alert.runModal()
        }
    }
}

/// Baut das PDF-Dokument aus Anleitung + Bilddateien (JPEG-Konvertierung, Logo, Untertitel).
enum GuideExporter {
    static func pdf(for guide: Guide, storage: GuideStorage) throws -> Data {
        var steps: [PdfWriter.Step] = []
        for step in guide.steps {
            guard let image = try? jpeg(from: storage.imageURL(for: step)) else { continue }
            steps.append(PdfWriter.Step(caption: step.caption, image: image))
        }
        let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "dd.MM.yyyy"
        let customer = guide.customer.trimmingCharacters(in: .whitespaces)
        let subtitle = (customer.isEmpty ? "" : "Kunde: \(customer) · ") + f.string(from: Date())
        let footer = WatermarkDefaults.guideFooter(watermarkText: Settings.watermarkText)
        let doc = PdfWriter.Document(title: guide.title, subtitle: subtitle, footer: footer, logo: nil, steps: steps)
        return PdfWriter.render(doc)
    }

    static func jpeg(from url: URL) throws -> PdfWriter.Image {
        guard let image = NSImage(contentsOf: url), let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else {
            throw CaptureError.failed("Bild nicht lesbar: \(url.lastPathComponent)")
        }
        return try jpeg(from: rep)
    }

    static func jpeg(from rep: NSBitmapImageRep) throws -> PdfWriter.Image {
        // Transparenz auf Weiß legen, damit JPEG keine schwarzen Ecken bekommt
        let w = rep.pixelsWide, h = rep.pixelsHigh
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
              let cg = rep.cgImage else { throw CaptureError.failed("Bild nicht konvertierbar") }
        ctx.setFillColor(CGColor(gray: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let flat = ctx.makeImage(), let data = NSBitmapImageRep(cgImage: flat).representation(using: .jpeg, properties: [.compressionFactor: 0.85]) else {
            throw CaptureError.failed("JPEG-Konvertierung fehlgeschlagen")
        }
        return PdfWriter.Image(jpeg: data, width: w, height: h)
    }

    static func logo() -> PdfWriter.Image? {
        let icon = NSApp.applicationIconImage
        guard let tiff = icon?.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff), rep.pixelsWide >= 64 else { return nil }
        return try? jpeg(from: rep)
    }
}
