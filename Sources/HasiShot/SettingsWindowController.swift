import HasiShotCore
import AppKit

final class SettingsWindowController: NSWindowController {
    private let folderLabel = NSTextField(labelWithString: "")
    private let watermarkField = NSTextField(string: Settings.watermarkText)

    init() {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 600, height: 680), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "HasiShot – Einstellungen"
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.contentView = buildForm()
        window.center()
    }

    required init?(coder: NSCoder) { fatalError("nicht unterstützt") }

    private func buildForm() -> NSView {
        let region = HotKeyRecorder(setting: Settings.hotkeyRegion); region.onChange = { Settings.hotkeyRegion = $0 }
        let regionAlt = HotKeyRecorder(setting: Settings.hotkeyRegionAlt); regionAlt.onChange = { Settings.hotkeyRegionAlt = $0 }
        let full = HotKeyRecorder(setting: Settings.hotkeyFullScreen); full.onChange = { Settings.hotkeyFullScreen = $0 }
        let record = HotKeyRecorder(setting: Settings.hotkeyRecord); record.onChange = { Settings.hotkeyRecord = $0 }
        let hotkeys = NSGridView(views: [
            [NSTextField(labelWithString: "Bereich"), region],
            [NSTextField(labelWithString: "Bereich (alternativ)"), regionAlt],
            [NSTextField(labelWithString: "Ganzer Bildschirm"), full],
            [NSTextField(labelWithString: "Video-Aufnahme"), record],
        ])
        hotkeys.rowSpacing = 6; hotkeys.columnSpacing = 10
        let hint = NSTextField(labelWithString: "Feld anklicken, Kombination drücken. Esc = abbrechen, ⌫ = entfernen."); hint.textColor = .secondaryLabelColor; hint.font = .systemFont(ofSize: 11)
        let copyOnCapture = NSButton(checkboxWithTitle: "Nach der Auswahl sofort kopieren (wie Snipping Tool)", target: self, action: #selector(toggleCopyOnCapture)); copyOnCapture.state = Settings.copyOnCapture ? .on : .off

        updateFolderLabel()
        folderLabel.lineBreakMode = .byTruncatingMiddle
        let chooseFolder = NSButton(title: "Ändern…", target: self, action: #selector(chooseFolder))
        let resetFolder = NSButton(title: "Standard", target: self, action: #selector(resetFolder))
        let folderRow = NSStackView(views: [folderLabel, chooseFolder, resetFolder]); folderRow.spacing = 8
        folderLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let colorPopup = NSPopUpButton(); colorPopup.addItems(withTitles: Palette.colors.map(\.name)); colorPopup.selectItem(at: Settings.defaultColorIndex)
        colorPopup.target = self; colorPopup.action = #selector(colorChanged(_:))
        let widthPopup = NSPopUpButton(); widthPopup.addItems(withTitles: Palette.lineWidths.map { "\(Int($0)) pt" }); widthPopup.selectItem(at: Settings.defaultWidthIndex)
        widthPopup.target = self; widthPopup.action = #selector(widthChanged(_:))
        let defaults = NSStackView(views: [NSTextField(labelWithString: "Farbe"), colorPopup, NSTextField(labelWithString: "Stärke"), widthPopup]); defaults.spacing = 8

        let wmOn = NSButton(checkboxWithTitle: "Wasserzeichen unten rechts", target: self, action: #selector(toggleWatermark)); wmOn.state = Settings.watermarkEnabled ? .on : .off
        watermarkField.placeholderString = WatermarkDefaults.placeholder; watermarkField.target = self; watermarkField.action = #selector(watermarkTextChanged)
        watermarkField.delegate = self
        let wmDate = NSButton(checkboxWithTitle: "mit Datum", target: self, action: #selector(toggleWatermarkDate)); wmDate.state = Settings.watermarkDate ? .on : .off
        let wmRow = NSStackView(views: [watermarkField, wmDate]); wmRow.spacing = 8
        watermarkField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        watermarkField.widthAnchor.constraint(greaterThanOrEqualToConstant: 280).isActive = true

        let autostart = NSButton(checkboxWithTitle: "HasiShot beim Anmelden starten", target: self, action: #selector(toggleAutostart)); autostart.state = Settings.autostart ? .on : .off

        let grid = NSGridView(views: [
            [label("Tastenkürzel"), hotkeys],
            [NSGridCell.emptyContentView, hint],
            [label("Zwischenablage"), copyOnCapture],
            [label("Speicherordner"), folderRow],
            [label("Standard"), defaults],
            [label("Wasserzeichen"), wmOn],
            [NSGridCell.emptyContentView, wmRow],
            [label("Autostart"), autostart],
            [label("Stempel"), StampTable(frame: .zero)],
        ])
        grid.rowSpacing = 12
        grid.columnSpacing = 14
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 1).width = 400
        grid.translatesAutoresizingMaskIntoConstraints = false
        let container = NSView()
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        container.addSubview(grid)
        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: container.topAnchor, constant: 20),
            grid.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 20),
            grid.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -20),
            grid.bottomAnchor.constraint(lessThanOrEqualTo: container.bottomAnchor, constant: -20),
        ])
        return container
    }

    private func label(_ text: String) -> NSTextField {
        let l = NSTextField(labelWithString: text)
        l.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        return l
    }

    private func updateFolderLabel() {
        let dir = HasiShotCoreExporterBridge.autoSaveDirectory
        folderLabel.stringValue = dir.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
    }

    func present() {
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    @objc private func toggleCopyOnCapture(_ sender: NSButton) { Settings.copyOnCapture = sender.state == .on }
    @objc private func colorChanged(_ sender: NSPopUpButton) { Settings.defaultColorIndex = sender.indexOfSelectedItem }
    @objc private func widthChanged(_ sender: NSPopUpButton) { Settings.defaultWidthIndex = sender.indexOfSelectedItem }
    @objc private func toggleWatermark(_ sender: NSButton) { Settings.watermarkEnabled = sender.state == .on }
    @objc private func toggleWatermarkDate(_ sender: NSButton) { Settings.watermarkDate = sender.state == .on }
    @objc private func watermarkTextChanged() { Settings.watermarkText = watermarkField.stringValue }
    @objc private func toggleAutostart(_ sender: NSButton) { Settings.autostart = sender.state == .on; sender.state = Settings.autostart ? .on : .off }

    @objc private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.canCreateDirectories = true
        panel.directoryURL = HasiShotCoreExporterBridge.autoSaveDirectory
        panel.prompt = "Ordner wählen"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Settings.saveFolder = url
        updateFolderLabel()
    }

    @objc private func resetFolder() { Settings.saveFolder = nil; updateFolderLabel() }
}

extension SettingsWindowController: NSTextFieldDelegate {
    func controlTextDidChange(_ obj: Notification) { Settings.watermarkText = watermarkField.stringValue }
}

/// Kleiner Umweg, damit die Einstellungen den Exporter-Ordner ohne direkten Core-Import lesen.
enum HasiShotCoreExporterBridge {
    static var autoSaveDirectory: URL { HasiShotCore.Exporter.autoSaveDirectory }
}
