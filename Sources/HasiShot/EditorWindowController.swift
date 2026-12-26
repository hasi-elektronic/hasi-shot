import AppKit
import HasiShotCore

enum EditorResult {
    case copy(NSImage)
    case save(NSImage)
    case addStep(NSImage, caption: String)
    /// Anheften: Bild schwebt als eigenes Fenster über allem.
    case pin(NSImage)
    case cancel
}

final class EditorWindowController: NSWindowController, NSWindowDelegate, NSMenuItemValidation {
    private var base: CGImage
    private let scale: CGFloat
    private var cropHistory: [(image: CGImage, annotations: [Annotation])] = []
    private var lastActionWasCrop = false
    var watermark: String? { didSet { canvas.watermark = watermark; canvas.needsDisplay = true } }
    private let store: AnnotationStore
    private let canvas: CanvasView
    private let toolbar = ToolbarView(frame: .zero)
    private let completion: @MainActor (EditorResult) -> Bool
    private var finished = false
    var onClose: (() -> Void)?

    private static let toolbarHeight: CGFloat = 48
    private static let minWidth: CGFloat = 1330
    /// Text scannen: Ergebnis gilt für das aktuelle Basisbild, nach Zuschneiden neu erkennen.
    private var ocrCache: OcrResult?
    private var ocrTask: Task<Void, Never>?
    private let textBar = TextActionsBar(frame: .zero)

    /// Aktuelle Annotationen (für „Letzten Screenshot bearbeiten“).
    var annotations: [Annotation] { store.annotations }

    init(image: CGImage, scale: CGFloat, annotations: [Annotation] = [], completion: @escaping @MainActor (EditorResult) -> Bool) {
        self.base = image
        self.scale = scale
        self.completion = completion
        self.store = AnnotationStore(annotations: annotations)
        let pointSize = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        canvas = CanvasView(base: image, pointSize: pointSize, store: store)
        canvas.style = AnnotationStyle(color: Palette.colors[Settings.defaultColorIndex].color, lineWidth: Palette.lineWidths[min(Settings.defaultWidthIndex, Palette.lineWidths.count - 1)])
        canvas.stamp = Settings.stamps.first

        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: Self.minWidth, height: 400), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "HasiShot"
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self

        let container = NSView()
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        toolbar.autoresizingMask = [.width]
        container.addSubview(canvas)
        container.addSubview(toolbar)
        textBar.isHidden = true
        container.addSubview(textBar)
        window.contentView = container
        layout()

        toolbar.onTool = { [weak self] in self?.setTool($0) }
        toolbar.onColor = { [weak self] in self?.canvas.style.color = $0 }
        toolbar.selectColor(index: Settings.defaultColorIndex)
        toolbar.onWidth = { [weak self] in self?.canvas.style.lineWidth = $0 }
        toolbar.onUndo = { [weak self] in self?.undo(nil) }
        toolbar.onRedo = { [weak self] in self?.redo(nil) }
        toolbar.onCancel = { [weak self] in self?.deliver(.cancel) }
        toolbar.onSave = { [weak self] in self?.saveDocument(nil) }
        toolbar.onCopy = { [weak self] in self?.copyImage() }
        toolbar.onShare = { [weak self] anchor in self?.share(from: anchor) }
        toolbar.onOCR = { [weak self] in self?.toggleTextMode() }
        toolbar.onPin = { [weak self] in guard let self else { return }; self.deliver(.pin(self.render())) }
        toolbar.dragImageProvider = { [weak self] in self?.render() }
        textBar.onCopySelection = { [weak self] in self?.copyRecognizedText(all: false) }
        textBar.onCopyAll = { [weak self] in self?.copyRecognizedText(all: true) }
        textBar.onRedact = { [weak self] kinds in self?.redact(kinds) }
        textBar.onRedactSelection = { [weak self] in self?.redactSelection() }
        textBar.onDone = { [weak self] in self?.endTextMode() }
        canvas.onTextSelectionChange = { [weak self] in self?.updateTextBar() }
        canvas.onTextModeExit = { [weak self] in self?.endTextMode() }
        toolbar.onAddStep = { [weak self] in self?.addStep() }
        toolbar.onPrint = { [weak self] in self?.printDocument(nil) }
        toolbar.onStamp = { [weak self] index in
            guard let self else { return }
            let stamps = Settings.stamps
            guard stamps.indices.contains(index) else { return }
            self.canvas.stamp = stamps[index]
            self.setTool(.stamp)
        }
        toolbar.onManageStamps = { (NSApp.delegate as? AppDelegate)?.showSettings() }
        canvas.onCrop = { [weak self] rect in self?.applyCrop(rect) }
        canvas.onChange = { [weak self] in self?.lastActionWasCrop = false; self?.refresh() }
        canvas.onCancel = { [weak self] in self?.deliver(.cancel) }
        canvas.onToolKey = { [weak self] in self?.setTool($0) }
        refresh()
    }

    required init?(coder: NSCoder) { fatalError("nicht unterstützt") }

    /// Fenstergröße und Canvas-Position aus dem aktuellen Basisbild ableiten.
    private func layout() {
        guard let window else { return }
        let screen = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let maxW = screen.width * 0.9, maxH = screen.height * 0.9 - Self.toolbarHeight
        canvas.zoom = min(1, maxW / canvas.pointSize.width, maxH / canvas.pointSize.height)
        let cs = canvas.zoomedSize
        let width = max(cs.width, Self.minWidth)
        // Im Textmodus ein eigener Streifen über dem Bild für die Textaktionen.
        let barStrip: CGFloat = canvas.isTextMode ? TextActionsBar.height + 16 : 0
        let height = cs.height + Self.toolbarHeight + barStrip
        window.setContentSize(CGSize(width: width, height: height))
        canvas.frame = CGRect(x: (width - cs.width) / 2, y: Self.toolbarHeight, width: cs.width, height: cs.height)
        toolbar.frame = CGRect(x: 0, y: 0, width: width, height: Self.toolbarHeight)
        let barWidth = textBar.preferredWidth(max: width - 20)
        textBar.frame = CGRect(x: (width - barWidth) / 2, y: Self.toolbarHeight + cs.height + 8, width: barWidth, height: TextActionsBar.height)
        canvas.needsDisplay = true
    }

    // MARK: Zuschneiden

    private func applyCrop(_ rect: CGRect) {
        let r = rect.intersection(CGRect(origin: .zero, size: canvas.pointSize))
        guard r.width >= 3, r.height >= 3 else { return }
        let pixel = CGRect(x: r.minX * scale, y: r.minY * scale, width: r.width * scale, height: r.height * scale).integral
        guard let cropped = base.cropping(to: pixel) else { return }
        cropHistory.append((base, store.annotations))
        endTextMode()
        ocrCache = nil
        base = cropped
        store.reset(store.annotations.map { AnnotationGeometry.translate($0, by: CGSize(width: -r.minX, height: -r.minY)) })
        canvas.replaceBase(cropped, pointSize: CGSize(width: CGFloat(cropped.width) / scale, height: CGFloat(cropped.height) / scale))
        lastActionWasCrop = true
        setTool(.select)
        layout()
        refresh()
    }

    private func undoCrop() -> Bool {
        guard lastActionWasCrop, let previous = cropHistory.popLast() else { return false }
        endTextMode()
        ocrCache = nil
        base = previous.image
        store.reset(previous.annotations)
        canvas.replaceBase(base, pointSize: CGSize(width: CGFloat(base.width) / scale, height: CGFloat(base.height) / scale))
        lastActionWasCrop = false
        layout()
        refresh()
        return true
    }

    // MARK: Anleitung

    private func addStep() {
        let image = render()
        let alert = NSAlert()
        alert.messageText = "Schritt zur Anleitung hinzufügen"
        alert.informativeText = "Eine Zeile Beschreibung (kann später geändert werden):"
        let field = NSTextField(frame: CGRect(x: 0, y: 0, width: 380, height: 24))
        field.placeholderString = "z. B. Auf „Datei“ klicken"
        alert.accessoryView = field
        alert.addButton(withTitle: "Hinzufügen")
        alert.addButton(withTitle: "Abbrechen")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        deliver(.addStep(image, caption: field.stringValue.trimmingCharacters(in: .whitespaces)))
    }

    // MARK: Teilen und Texterkennung

    private func share(from anchor: NSView) {
        let image = render()
        guard let png = Exporter.pngData(image) else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(Exporter.defaultFileName())
        do { try png.write(to: url) } catch { return }
        let picker = NSSharingServicePicker(items: [url])
        picker.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
    }

    // MARK: Text scannen

    private func toggleTextMode() {
        if canvas.isTextMode { endTextMode() } else { beginTextMode() }
    }

    private func beginTextMode() {
        setTool(.select)
        canvas.beginTextMode()
        toolbar.setTextMode(true)
        textBar.isHidden = false
        layout()
        if let ocrCache {
            canvas.ocr = ocrCache
            updateTextBar()
            return
        }
        canvas.ocr = nil
        textBar.setState(recognizing: true, words: 0, selected: 0)
        let image = base, size = canvas.pointSize
        ocrTask?.cancel()
        ocrTask = Task { @MainActor [weak self] in
            let result = await TextRecognizer.recognize(in: image, pointSize: size)
            guard let self, !Task.isCancelled, self.base === image else { return }
            self.ocrCache = result
            if self.canvas.isTextMode { self.canvas.ocr = result; self.updateTextBar() }
        }
    }

    func endTextMode() {
        guard canvas.isTextMode else { return }
        canvas.endTextMode()
        toolbar.setTextMode(false)
        textBar.isHidden = true
        layout()
        window?.makeFirstResponder(canvas)
    }

    private func updateTextBar() {
        let words = canvas.ocr?.allWords.count ?? 0
        textBar.setState(recognizing: canvas.ocr == nil, words: words, selected: canvas.textSelection.count)
    }

    private func copyRecognizedText(all: Bool) {
        guard let ocr = canvas.ocr else { NSSound.beep(); return }
        let text = all || canvas.textSelection.isEmpty ? ocr.allText : ocr.text(of: canvas.textSelection)
        guard !text.isEmpty else { NSSound.beep(); return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        let lines = text.components(separatedBy: "\n").count
        textBar.flash(lines == 1 ? "Kopiert ✓" : "Kopiert ✓ (\(lines) Zeilen)")
    }

    /// Schnell schwärzen: Treffer als schwarze Balken, ein Undo nimmt alle zurück.
    private func redact(_ kinds: Set<RedactionKind>) {
        guard let ocr = canvas.ocr else { return }
        applyRedaction(ocr.redactionBoxes(for: ocr.sensitiveWords(kinds)), none: "Nichts gefunden")
    }

    private func redactSelection() {
        guard let ocr = canvas.ocr, !canvas.textSelection.isEmpty else { NSSound.beep(); return }
        applyRedaction(ocr.redactionBoxes(for: canvas.textSelection), none: "Nichts ausgewählt")
    }

    private func applyRedaction(_ boxes: [CGRect], none: String) {
        guard !boxes.isEmpty else { textBar.flash(none); return }
        store.addAll(boxes.map { .filledRect($0, color: .black) })
        lastActionWasCrop = false
        refresh()
        textBar.flash(boxes.count == 1 ? "1 Stelle geschwärzt (⌘Z nimmt zurück)" : "\(boxes.count) Stellen geschwärzt (⌘Z nimmt zurück)")
    }

    /// Nur für den Selbsttest: alle drei Arten schwärzen.
    func debugRedactAll() { redact(Set(RedactionKind.allCases)) }

    /// Nur für den Selbsttest: Textmodus mit vorgegebenem Ergebnis.
    func debugTextMode(_ result: OcrResult, select: Set<WordRef>) {
        ocrCache = result
        beginTextMode()
        canvas.debugSetTextSelection(select)
        updateTextBar()
    }

    func present(centered: Bool = true) {
        if centered { window?.center() }
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(canvas)
    }

    private func setTool(_ tool: Tool) {
        canvas.commitTextIfNeeded()
        endTextMode()
        if tool == .stamp, canvas.stamp == nil || !Settings.stamps.contains(where: { $0.id == canvas.stamp?.id }) {
            canvas.stamp = Settings.stamps.first
        }
        canvas.tool = tool
        toolbar.setTool(tool)
    }

    // MARK: Drucken

    /// Bild mit Anmerkungen auf eine Seite, passend verkleinert, zentriert. Querformat, wenn das Bild breiter als hoch ist.
    @objc func printDocument(_ sender: Any?) {
        guard let window else { return }
        let image = render()
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        info.orientation = image.size.width > image.size.height ? .landscape : .portrait
        info.horizontalPagination = .fit
        info.verticalPagination = .fit
        info.isHorizontallyCentered = true
        info.isVerticallyCentered = true
        info.topMargin = 28; info.bottomMargin = 28; info.leftMargin = 28; info.rightMargin = 28
        let page = info.imageablePageBounds
        let fit = min(page.width / image.size.width, page.height / image.size.height, 1)
        let view = NSImageView(frame: CGRect(x: 0, y: 0, width: image.size.width * fit, height: image.size.height * fit))
        view.image = image
        view.imageScaling = .scaleProportionallyUpOrDown
        let op = NSPrintOperation(view: view, printInfo: info)
        op.jobTitle = Exporter.defaultFileName().replacingOccurrences(of: ".png", with: "")
        op.showsPrintPanel = true
        op.showsProgressPanel = true
        op.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
    }

    private func refresh() {
        toolbar.setUndoEnabled(store.canUndo || lastActionWasCrop, redo: store.canRedo)
        canvas.needsDisplay = true
    }

    private func render() -> NSImage {
        canvas.commitTextIfNeeded()
        return AnnotationRenderer.render(base: base, annotations: store.annotations, scale: scale, watermark: watermark)
    }

    private func deliver(_ result: EditorResult) {
        guard !finished else { return }
        if completion(result) {
            finished = true
            close()
        }
    }

    /// Nur für den Selbsttest: alle Werkzeugtypen einmal einfügen.
    func debugAddSampleAnnotations() {
        let red = AnnotationStyle(color: Palette.colors[0].color, lineWidth: 4)
        let blue = AnnotationStyle(color: Palette.colors[3].color, lineWidth: 6)
        store.add(.blur(CGRect(x: 40, y: 130, width: 120, height: 80)))
        store.add(.rect(CGRect(x: 210, y: 120, width: 140, height: 100), style: red))
        store.add(.arrow(from: CGPoint(x: 120, y: 60), to: CGPoint(x: 270, y: 150), style: red))
        store.add(.line(from: CGPoint(x: 400, y: 60), to: CGPoint(x: 560, y: 60), style: blue))
        store.add(.freehand(points: (0..<40).map { CGPoint(x: 400 + Double($0) * 4, y: 260 + sin(Double($0) / 3) * 20) }, style: blue))
        store.add(.text(origin: CGPoint(x: 40, y: 280), string: "Hallo Welt", color: Palette.colors[0].color, fontSize: Palette.fontSize))
        store.add(.text(origin: CGPoint(x: 430, y: 300), string: "Gedreht 20°", color: Palette.colors[3].color, fontSize: Palette.fontSize, rotation: 20))
        store.add(.stamp(center: CGPoint(x: 120, y: 240), text: "GEPRÜFT", color: Palette.colors[3].color, rotation: 90))
        store.add(.spotlight(CGRect(x: 190, y: 100, width: 190, height: 140)))
        store.add(.counter(center: CGPoint(x: 100, y: 30), number: store.nextCounter, color: Palette.colors[0].color))
        store.add(.counter(center: CGPoint(x: 300, y: 30), number: store.nextCounter, color: Palette.colors[2].color))
        store.add(.filledRect(CGRect(x: 440, y: 110, width: 90, height: 40), color: .black))
        store.add(.highlight(CGRect(x: 20, y: 312, width: 200, height: 20), color: Palette.colors[1].color))
        store.add(.stamp(center: CGPoint(x: 470, y: 200), text: "ERLEDIGT 14.10.2026", color: Palette.colors[2].color))
        refresh()
    }

    /// Nur für den Selbsttest.
    func debugSelect(_ index: Int) { setTool(.select); canvas.debugSelect(index) }

    // MARK: Responder-Aktionen (Menü + Tastenkürzel)

    @objc func undo(_ sender: Any?) {
        canvas.commitTextIfNeeded()
        if undoCrop() { return }
        store.undo(); canvas.validateSelection(); refresh()
    }
    @objc func redo(_ sender: Any?) { canvas.commitTextIfNeeded(); store.redo(); canvas.validateSelection(); refresh() }
    @objc func delete(_ sender: Any?) { canvas.deleteSelection() }
    /// ⌘C: im Textmodus den markierten (oder ganzen) Text, sonst das Bild.
    @objc func copy(_ sender: Any?) {
        if canvas.isTextMode { copyRecognizedText(all: false); return }
        copyImage()
    }
    @objc override func selectAll(_ sender: Any?) {
        if canvas.isTextMode { canvas.selectAllText() } else { NSSound.beep() }
    }
    private func copyImage() { deliver(.copy(render())) }
    @objc func saveDocument(_ sender: Any?) { deliver(.save(render())) }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(undo(_:)): return store.canUndo || lastActionWasCrop
        case #selector(redo(_:)): return store.canRedo
        default: return true
        }
    }

    func windowWillClose(_ notification: Notification) {
        if !finished {
            finished = true
            _ = completion(.cancel)
        }
        onClose?()
    }
}
