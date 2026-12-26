import AppKit

/// Tabelle der eigenen Stempel in den Einstellungen: Text, Farbe, Datum ja/nein, plus „+“ und „−“.
/// Jede Änderung landet sofort in `Settings.stamps`; der Editor baut sein Stempel-Menü darauf neu auf.
final class StampTable: NSView, NSTableViewDataSource, NSTableViewDelegate {
    private let table = NSTableView()
    private var stamps: [StampDefinition] = Settings.stamps

    override init(frame: NSRect) {
        super.init(frame: frame)
        let text = NSTableColumn(identifier: .init("text")); text.title = "Text"; text.width = 190
        let color = NSTableColumn(identifier: .init("color")); color.title = "Farbe"; color.width = 90
        let swatch = NSImageCell(); swatch.imageAlignment = .alignLeft; swatch.imageScaling = .scaleNone
        color.dataCell = swatch
        let date = NSTableColumn(identifier: .init("date")); date.title = "mit Datum"; date.width = 80
        let check = NSButtonCell(); check.setButtonType(.switch); check.title = ""
        date.dataCell = check
        for column in [text, color, date] { table.addTableColumn(column) }
        table.dataSource = self
        table.delegate = self
        table.rowHeight = 22
        table.usesAlternatingRowBackgroundColors = true
        table.allowsEmptySelection = true
        table.target = self
        table.doubleAction = #selector(doubleClicked)

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false

        let add = NSButton(title: "+", target: self, action: #selector(addStamp)); add.toolTip = "Neuen Stempel anlegen"
        let remove = NSButton(title: "−", target: self, action: #selector(removeStamp)); remove.toolTip = "Markierten Stempel löschen"
        let pick = NSButton(title: "Farbe…", target: self, action: #selector(pickColor)); pick.toolTip = "Farbe des markierten Stempels frei wählen"
        let hint = NSTextField(labelWithString: "Doppelklick ändert Text oder Farbe. Im Editor: Taste S.")
        hint.textColor = .secondaryLabelColor; hint.font = .systemFont(ofSize: 11)
        let buttons = NSStackView(views: [add, remove, pick, hint]); buttons.spacing = 6
        buttons.translatesAutoresizingMaskIntoConstraints = false

        addSubview(scroll); addSubview(buttons)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.heightAnchor.constraint(equalToConstant: 110),
            buttons.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 6),
            buttons.leadingAnchor.constraint(equalTo: leadingAnchor),
            buttons.bottomAnchor.constraint(equalTo: bottomAnchor),
            widthAnchor.constraint(equalToConstant: 400),
        ])
    }

    required init?(coder: NSCoder) { fatalError("nicht unterstützt") }

    private func save() { Settings.stamps = stamps }

    /// Zeile, deren Farbe gerade im Farbpanel bearbeitet wird.
    private var colorRow: Int?

    @objc private func doubleClicked() {
        guard table.clickedRow >= 0 else { return }
        if table.clickedColumn == 1 { openColorPanel(for: table.clickedRow) }
        else if table.clickedColumn == 0 { table.editColumn(0, row: table.clickedRow, with: nil, select: true) }
    }

    @objc private func pickColor() {
        let row = table.selectedRow
        guard stamps.indices.contains(row) else { NSSound.beep(); return }
        openColorPanel(for: row)
    }

    /// Das System-Farbpanel: Palette, Farbkreis, Pipette — jede Änderung landet sofort in der Zeile.
    private func openColorPanel(for row: Int) {
        colorRow = row
        let panel = NSColorPanel.shared
        panel.showsAlpha = false
        panel.color = stamps[row].color
        panel.setTarget(self)
        panel.setAction(#selector(colorChanged(_:)))
        panel.orderFront(nil)
    }

    @objc private func colorChanged(_ panel: NSColorPanel) {
        guard let row = colorRow, stamps.indices.contains(row) else { return }
        stamps[row].color = panel.color
        save()
        table.reloadData(forRowIndexes: [row], columnIndexes: [1])
    }

    @objc private func addStamp() {
        stamps.append(StampDefinition(text: "NEU", color: Palette.colors[Settings.defaultColorIndex].color, withDate: false))
        save()
        table.reloadData()
        let row = stamps.count - 1
        table.selectRowIndexes([row], byExtendingSelection: false)
        table.editColumn(0, row: row, with: nil, select: true)
    }

    @objc private func removeStamp() {
        let row = table.selectedRow
        guard stamps.indices.contains(row) else { NSSound.beep(); return }
        stamps.remove(at: row)
        save()
        table.reloadData()
    }

    // MARK: NSTableViewDataSource

    func numberOfRows(in tableView: NSTableView) -> Int { stamps.count }

    func tableView(_ tableView: NSTableView, objectValueFor tableColumn: NSTableColumn?, row: Int) -> Any? {
        guard stamps.indices.contains(row) else { return nil }
        switch tableColumn?.identifier.rawValue {
        case "text": return stamps[row].text
        case "color": return Palette.swatch(stamps[row].color)
        case "date": return stamps[row].withDate
        default: return nil
        }
    }

    func tableView(_ tableView: NSTableView, setObjectValue object: Any?, for tableColumn: NSTableColumn?, row: Int) {
        guard stamps.indices.contains(row) else { return }
        switch tableColumn?.identifier.rawValue {
        case "text":
            let value = (object as? String ?? "").trimmingCharacters(in: .whitespaces)
            if !value.isEmpty { stamps[row].text = value }
        case "color": return
        case "date": stamps[row].withDate = (object as? Bool) ?? ((object as? Int ?? 0) != 0)
        default: return
        }
        save()
    }
}
