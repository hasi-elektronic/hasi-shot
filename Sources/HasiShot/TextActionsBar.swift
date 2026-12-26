import AppKit
import HasiShotCore

/// Leiste über dem Bild, solange „Text scannen“ aktiv ist — wie die Textaktionen im Snipping Tool.
/// Sitzt in einem eigenen Streifen über dem Bild, damit sie bei flachen Screenshots keinen Text verdeckt.
final class TextActionsBar: NSView {
    var onCopySelection: (() -> Void)?
    var onCopyAll: (() -> Void)?
    var onRedact: ((Set<RedactionKind>) -> Void)?
    var onRedactSelection: (() -> Void)?
    var onDone: (() -> Void)?

    private let status = NSTextField(labelWithString: "Text wird erkannt …")
    private let copySelection = NSButton(title: "Auswahl kopieren", target: nil, action: nil)
    private let copyAll = NSButton(title: "Alles kopieren", target: nil, action: nil)
    private let redactPopup = NSPopUpButton(frame: .zero, pullsDown: true)
    private let redactSelection = NSButton(title: "Auswahl schwärzen", target: nil, action: nil)
    static let height: CGFloat = 40

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.borderWidth = 1

        let icon = NSImageView(image: NSImage(systemSymbolName: "text.viewfinder", accessibilityDescription: "Text scannen")!)
        icon.contentTintColor = .controlAccentColor
        status.textColor = .labelColor
        status.font = .systemFont(ofSize: 12, weight: .medium)
        status.lineBreakMode = .byTruncatingTail
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        copySelection.target = self; copySelection.action = #selector(copySelectionTapped)
        copySelection.toolTip = "Markierte Wörter kopieren (⌘C)"
        copyAll.target = self; copyAll.action = #selector(copyAllTapped)
        copyAll.toolTip = "Den ganzen erkannten Text kopieren"
        redactSelection.target = self; redactSelection.action = #selector(redactSelectionTapped)
        redactSelection.toolTip = "Markierte Wörter schwarz abdecken"

        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Schnell schwärzen", action: nil, keyEquivalent: ""))
        for (i, kind) in RedactionKind.allCases.enumerated() {
            let item = NSMenuItem(title: kind.title, action: #selector(redactKindTapped(_:)), keyEquivalent: "")
            item.target = self; item.tag = i
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let everything = NSMenuItem(title: "Alles davon", action: #selector(redactAllTapped), keyEquivalent: "")
        everything.target = self
        menu.addItem(everything)
        redactPopup.menu = menu
        redactPopup.toolTip = "E-Mail-Adressen, Telefonnummern oder IBAN automatisch abdecken"

        let done = NSButton(title: "Fertig", target: self, action: #selector(doneTapped))
        done.keyEquivalent = "\u{1b}"
        done.toolTip = "Textmodus beenden (Esc)"
        for b in [copySelection, copyAll, redactSelection, done] { b.bezelStyle = .rounded }
        redactPopup.bezelStyle = .rounded

        let stack = NSStackView(views: [icon, status, copySelection, copyAll, redactPopup, redactSelection, done])
        stack.orientation = .horizontal
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 10)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            status.widthAnchor.constraint(equalToConstant: 250),
        ])
        setState(recognizing: true, words: 0, selected: 0)
    }

    required init?(coder: NSCoder) { fatalError("nicht unterstützt") }

    /// Statuszeile und Knöpfe passend zum Stand der Erkennung.
    func setState(recognizing: Bool, words: Int, selected: Int) {
        let ready = !recognizing && words > 0
        if recognizing {
            status.stringValue = "Text wird erkannt …"
        } else if words == 0 {
            status.stringValue = "Kein Text erkannt"
        } else if selected == 0 {
            status.stringValue = "\(words) Wörter – ziehen oder klicken zum Auswählen"
        } else {
            status.stringValue = "\(selected) von \(words) Wörtern ausgewählt"
        }
        copyAll.isEnabled = ready
        redactPopup.isEnabled = ready
        copySelection.isEnabled = ready && selected > 0
        redactSelection.isEnabled = ready && selected > 0
    }

    /// Kurze Rückmeldung in der Statuszeile („Kopiert“, „3 Stellen geschwärzt“).
    func flash(_ message: String) { status.stringValue = message }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        layer?.borderColor = NSColor.separatorColor.cgColor
    }
    override var wantsUpdateLayer: Bool { true }

    /// Größe für die Leiste: so breit wie nötig, höchstens `maxWidth`.
    func preferredWidth(max maxWidth: CGFloat) -> CGFloat {
        layoutSubtreeIfNeeded()
        return min(maxWidth, max(700, fittingSize.width))
    }

    @objc private func copySelectionTapped() { onCopySelection?() }
    @objc private func copyAllTapped() { onCopyAll?() }
    @objc private func redactSelectionTapped() { onRedactSelection?() }
    @objc private func redactKindTapped(_ sender: NSMenuItem) { onRedact?([RedactionKind.allCases[sender.tag]]) }
    @objc private func redactAllTapped() { onRedact?(Set(RedactionKind.allCases)) }
    @objc private func doneTapped() { onDone?() }
}
