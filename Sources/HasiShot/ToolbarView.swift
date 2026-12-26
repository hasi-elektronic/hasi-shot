import AppKit

final class ToolbarView: NSView {
    var onTool: ((Tool) -> Void)?
    var onColor: ((NSColor) -> Void)?
    var onWidth: ((CGFloat) -> Void)?
    var onUndo: (() -> Void)?
    var onRedo: (() -> Void)?
    var onCancel: (() -> Void)?
    var onSave: (() -> Void)?
    var onCopy: (() -> Void)?
    var onShare: ((NSView) -> Void)?
    var onOCR: (() -> Void)?
    var onAddStep: (() -> Void)?
    var onPrint: (() -> Void)?
    /// Index in `Settings.stamps`.
    var onStamp: ((Int) -> Void)?
    var onManageStamps: (() -> Void)?
    var onPin: (() -> Void)?
    /// Für den Zieh-Knopf: gerendertes Bild im Moment des Ziehens.
    var dragImageProvider: (() -> NSImage?)? {
        get { dragButton.imageProvider }
        set { dragButton.imageProvider = newValue }
    }

    private let tools: NSSegmentedControl
    private let colors: NSSegmentedControl
    private let widths: NSSegmentedControl
    private let undoButton: NSButton
    private let redoButton: NSButton
    private let stampPopup = NSPopUpButton(frame: .zero, pullsDown: true)
    private let dragButton = DragImageButton()
    private let ocrButton = NSButton(title: "Text", target: nil, action: nil)

    override init(frame: NSRect) {
        tools = NSSegmentedControl(images: Tool.allCases.map { NSImage(systemSymbolName: $0.symbol, accessibilityDescription: $0.title)! }, trackingMode: .selectOne, target: nil, action: nil)
        colors = NSSegmentedControl(images: Palette.colors.map { Palette.swatch($0.color) } + [Palette.customSwatch(Settings.customColor)], trackingMode: .selectOne, target: nil, action: nil)
        widths = NSSegmentedControl(images: Palette.lineWidths.map { Palette.widthImage($0) }, trackingMode: .selectOne, target: nil, action: nil)
        undoButton = NSButton(image: NSImage(systemSymbolName: "arrow.uturn.backward", accessibilityDescription: "Widerrufen")!, target: nil, action: nil)
        redoButton = NSButton(image: NSImage(systemSymbolName: "arrow.uturn.forward", accessibilityDescription: "Wiederholen")!, target: nil, action: nil)
        super.init(frame: frame)

        for (i, t) in Tool.allCases.enumerated() { tools.setToolTip(t.title, forSegment: i) }
        for (i, c) in Palette.colors.enumerated() { colors.setToolTip(c.name, forSegment: i) }
        colors.setToolTip("Eigene Farbe… (Farbkreis, Palette, Pipette)", forSegment: Palette.colors.count)
        for (i, w) in Palette.lineWidths.enumerated() { widths.setToolTip("Stärke \(Int(w)) pt", forSegment: i) }
        tools.target = self; tools.action = #selector(toolChanged)
        colors.target = self; colors.action = #selector(colorChanged)
        widths.target = self; widths.action = #selector(widthChanged)
        undoButton.target = self; undoButton.action = #selector(undoTapped); undoButton.toolTip = "Widerrufen (⌘Z)"
        redoButton.target = self; redoButton.action = #selector(redoTapped); redoButton.toolTip = "Wiederholen (⌘⇧Z)"
        undoButton.bezelStyle = .texturedRounded; redoButton.bezelStyle = .texturedRounded

        let ocr = ocrButton
        ocr.target = self; ocr.action = #selector(ocrTapped)
        ocr.setButtonType(.pushOnPushOff)
        ocr.image = NSImage(systemSymbolName: "text.viewfinder", accessibilityDescription: "Text scannen")
        ocr.imagePosition = .imageLeading
        ocr.toolTip = "Text scannen: Wörter markieren, kopieren, sensible Daten schwärzen"
        let pin = NSButton(image: NSImage(systemSymbolName: "pin", accessibilityDescription: "Anheften")!, target: self, action: #selector(pinTapped))
        pin.bezelStyle = .texturedRounded
        pin.toolTip = "Anheften – Bild schwebt über allen Fenstern"
        rebuildStampMenu()
        stampPopup.toolTip = "Stempel wählen"
        stampPopup.bezelStyle = .texturedRounded
        NotificationCenter.default.addObserver(forName: Settings.changed, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.rebuildStampMenu() }
        }
        let printButton = NSButton(image: NSImage(systemSymbolName: "printer", accessibilityDescription: "Drucken")!, target: self, action: #selector(printTapped))
        printButton.bezelStyle = .texturedRounded
        printButton.toolTip = "Drucken… (⌘P)"

        let addStep = NSButton(title: "Schritt +", target: self, action: #selector(addStepTapped))
        addStep.toolTip = "Als Schritt zur Anleitung hinzufügen (PDF)"
        let share = NSButton(title: "Teilen", target: self, action: #selector(shareTapped))
        share.toolTip = "Mail, Nachrichten, AirDrop …"
        let cancel = NSButton(title: "Abbrechen", target: self, action: #selector(cancelTapped))
        let save = NSButton(title: "Sichern…", target: self, action: #selector(saveTapped))
        save.toolTip = "Als PNG oder PDF (A4) speichern (⌘S)"
        let copy = NSButton(title: "Kopieren", target: self, action: #selector(copyTapped))
        copy.keyEquivalent = "\r"
        copy.toolTip = "In die Zwischenablage (⌘C / Enter)"

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let stack = NSStackView(views: [tools, stampPopup, colors, widths, undoButton, redoButton, spacer, addStep, ocr, share, pin, dragButton, printButton, cancel, save, copy])
        stack.orientation = .horizontal
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        setTool(.arrow); colors.selectedSegment = 0; widths.selectedSegment = 1
    }

    required init?(coder: NSCoder) { fatalError("nicht unterstützt") }

    func setTool(_ tool: Tool) { tools.selectedSegment = tool.rawValue }

    /// Menü aus den Einstellungen neu aufbauen: ein Eintrag je Stempel, dann „verwalten“.
    private func rebuildStampMenu() {
        let menu = NSMenu()
        let head = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        head.image = NSImage(systemSymbolName: "seal", accessibilityDescription: "Stempel")
        menu.addItem(head)
        for (i, stamp) in Settings.stamps.enumerated() {
            let item = NSMenuItem(title: stamp.resolvedText, action: #selector(stampChosen(_:)), keyEquivalent: "")
            item.target = self; item.tag = i
            item.image = Palette.swatch(stamp.color)
            menu.addItem(item)
        }
        if Settings.stamps.isEmpty {
            let none = NSMenuItem(title: "Keine Stempel angelegt", action: nil, keyEquivalent: ""); none.isEnabled = false; menu.addItem(none)
        }
        menu.addItem(.separator())
        let manage = NSMenuItem(title: "Stempel verwalten…", action: #selector(manageStampsTapped), keyEquivalent: "")
        manage.target = self
        menu.addItem(manage)
        stampPopup.menu = menu
    }

    @objc private func stampChosen(_ sender: NSMenuItem) { onStamp?(sender.tag) }
    @objc private func manageStampsTapped() { onManageStamps?() }
    @objc private func printTapped() { onPrint?() }
    func setUndoEnabled(_ undo: Bool, redo: Bool) { undoButton.isEnabled = undo; redoButton.isEnabled = redo }

    @objc private func toolChanged() { if let t = Tool(rawValue: tools.selectedSegment) { onTool?(t) } }
    @objc private func colorChanged() {
        let index = colors.selectedSegment
        if index == Palette.colors.count { openColorPanel(); return }
        guard Palette.colors.indices.contains(index) else { return }
        onColor?(Palette.colors[index].color)
    }

    /// Wie bei den Stempeln: das System-Farbpanel. Die Farbe gilt sofort und wird für das nächste Mal gemerkt.
    private func openColorPanel() {
        let color = Settings.customColor
        onColor?(color)
        let panel = NSColorPanel.shared
        panel.showsAlpha = false
        panel.color = color
        panel.setTarget(self)
        panel.setAction(#selector(panelColorChanged(_:)))
        panel.orderFront(nil)
    }

    @objc private func panelColorChanged(_ panel: NSColorPanel) {
        guard colors.selectedSegment == Palette.colors.count else { return }
        let color = panel.color.usingColorSpace(.sRGB) ?? panel.color
        Settings.customColor = color
        colors.setImage(Palette.customSwatch(color), forSegment: Palette.colors.count)
        onColor?(color)
    }

    /// Farbe aus den Einstellungen vorwählen (Standardfarbe beim Öffnen des Editors).
    func selectColor(index: Int) { colors.selectedSegment = index }
    @objc private func widthChanged() { onWidth?(Palette.lineWidths[widths.selectedSegment]) }
    @objc private func undoTapped() { onUndo?() }
    @objc private func redoTapped() { onRedo?() }
    @objc private func cancelTapped() { onCancel?() }
    @objc private func saveTapped() { onSave?() }
    @objc private func copyTapped() { onCopy?() }
    @objc private func shareTapped(_ sender: NSButton) { onShare?(sender) }
    @objc private func ocrTapped() { onOCR?() }
    @objc private func addStepTapped() { onAddStep?() }
    @objc private func pinTapped() { onPin?() }

    /// Text-Knopf zeigt, ob der Textmodus aktiv ist.
    func setTextMode(_ on: Bool) { ocrButton.state = on ? .on : .off }
}
