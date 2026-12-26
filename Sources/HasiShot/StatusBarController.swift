import AppKit

struct StatusBarActions {
    var capture: () -> Void
    var fullScreen: () -> Void
    var reopen: () -> Void
    var openFolder: () -> Void
    var settings: () -> Void
    var about: () -> Void
    var toggleRecording: () -> Void
    var guide: () -> Void
    var delayedCapture: (Int) -> Void
    var cancelDelay: () -> Void
    var openHistory: (Int) -> Void
}

final class StatusBarController: NSObject, NSMenuDelegate {
    private let item: NSStatusItem
    private let actions: StatusBarActions
    private let menu = NSMenu()
    private let captureItem: NSMenuItem
    private let fullScreenItem: NSMenuItem
    private let recordItem: NSMenuItem
    private let reopenItem: NSMenuItem
    private var isRecording = false
    private var isCountingDown = false
    private let delayItem = NSMenuItem(title: "Mit Verzögerung aufnehmen", action: nil, keyEquivalent: "")
    private let historyItem = NSMenuItem(title: "Letzte Screenshots", action: nil, keyEquivalent: "")

    /// Eintrag im Verlauf-Menü.
    struct HistoryEntry {
        let title: String
        let thumbnail: NSImage

        @MainActor init(session: AppDelegate.Session) {
            let time = DateFormatter.localizedString(from: session.date, dateStyle: .none, timeStyle: .short)
            let w = Int(CGFloat(session.image.width) / session.scale), h = Int(CGFloat(session.image.height) / session.scale)
            let marks = session.annotations.count
            title = "\(time)  ·  \(w) × \(h)" + (marks > 0 ? "  ·  \(marks) Markierung\(marks == 1 ? "" : "en")" : "")
            let size = CGSize(width: 48, height: 32)
            let full = NSImage(cgImage: session.image, size: CGSize(width: session.image.width, height: session.image.height))
            thumbnail = NSImage(size: size, flipped: false) { rect in
                let f = min(rect.width / full.size.width, rect.height / full.size.height)
                let s = CGSize(width: full.size.width * f, height: full.size.height * f)
                full.draw(in: CGRect(x: (rect.width - s.width) / 2, y: (rect.height - s.height) / 2, width: s.width, height: s.height))
                return true
            }
        }
    }

    init(shortcutLabel: String, actions: StatusBarActions) {
        self.actions = actions
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        captureItem = NSMenuItem(title: "Bereich aufnehmen   \(shortcutLabel)", action: #selector(captureFromMenu), keyEquivalent: "")
        reopenItem = NSMenuItem(title: "Letzten Screenshot bearbeiten", action: #selector(reopenFromMenu), keyEquivalent: "")
        reopenItem.isEnabled = false
        fullScreenItem = NSMenuItem(title: "Ganzen Bildschirm aufnehmen   ⇧F2", action: #selector(fullScreenFromMenu), keyEquivalent: "")
        recordItem = NSMenuItem(title: "Bildschirmaufnahme starten (MP4)   ⌃F2", action: #selector(recordFromMenu), keyEquivalent: "")
        super.init()
        if let button = item.button {
            let config = NSImage.SymbolConfiguration(pointSize: 17, weight: .bold)
            button.image = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: "HasiShot")?.withSymbolConfiguration(config)
            button.toolTip = "HasiShot – Klick: Bereich · ⌥-Klick: ganzer Bildschirm"
            button.target = self
            button.action = #selector(clicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        menu.delegate = self
        menu.autoenablesItems = false
        let fullScreen = fullScreenItem
        let about = NSMenuItem(title: "Über HasiShot…", action: #selector(aboutFromMenu), keyEquivalent: "")
        let guideItem = NSMenuItem(title: "Anleitung erstellen (PDF)…", action: #selector(guideFromMenu), keyEquivalent: "")
        let folder = NSMenuItem(title: "HasiShot-Ordner öffnen", action: #selector(openFolderFromMenu), keyEquivalent: "")
        let settings = NSMenuItem(title: "Einstellungen…", action: #selector(settingsFromMenu), keyEquivalent: "")
        for menuItem in [captureItem, fullScreen, recordItem, reopenItem, folder, settings, about, guideItem] { menuItem.target = self }
        menu.addItem(captureItem)
        menu.addItem(fullScreen)
        menu.addItem(recordItem)
        let delayMenu = NSMenu()
        for seconds in [3, 5, 10] {
            let item = NSMenuItem(title: "\(seconds) Sekunden", action: #selector(delayFromMenu(_:)), keyEquivalent: "")
            item.target = self; item.tag = seconds
            delayMenu.addItem(item)
        }
        delayItem.submenu = delayMenu
        delayItem.toolTip = "Zeit, um ein Menü oder einen Tooltip zu öffnen – dann wie gewohnt auswählen"
        historyItem.submenu = NSMenu()
        historyItem.isEnabled = false
        menu.addItem(delayItem)
        menu.addItem(reopenItem)
        menu.addItem(historyItem)
        menu.addItem(guideItem)
        menu.addItem(.separator())
        menu.addItem(folder)
        menu.addItem(settings)
        menu.addItem(about)
        menu.addItem(.separator())
        menu.addItem(withTitle: "HasiShot beenden", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    @objc private func clicked() {
        guard let event = NSApp.currentEvent else { actions.capture(); return }
        if isCountingDown && event.type != .rightMouseUp { actions.cancelDelay(); return }
        if isRecording && event.type != .rightMouseUp { actions.toggleRecording(); return }
        if event.type == .rightMouseUp {
            item.menu = menu
            item.button?.performClick(nil)
        } else if event.modifierFlags.contains(.option) {
            actions.fullScreen()
        } else {
            actions.capture()
        }
    }

    @objc private func captureFromMenu() { actions.capture() }
    @objc private func fullScreenFromMenu() { actions.fullScreen() }
    @objc private func reopenFromMenu() { actions.reopen() }
    @objc private func openFolderFromMenu() { actions.openFolder() }
    @objc private func settingsFromMenu() { actions.settings() }
    @objc private func aboutFromMenu() { actions.about() }
    @objc private func recordFromMenu() { actions.toggleRecording() }
    @objc private func guideFromMenu() { actions.guide() }
    @objc private func delayFromMenu(_ sender: NSMenuItem) { actions.delayedCapture(sender.tag) }
    @objc private func historyFromMenu(_ sender: NSMenuItem) { actions.openHistory(sender.tag) }

    /// Verlauf-Menü neu aufbauen (neueste zuerst).
    func setHistory(_ entries: [HistoryEntry]) {
        let sub = NSMenu()
        for (i, entry) in entries.enumerated() {
            let item = NSMenuItem(title: entry.title, action: #selector(historyFromMenu(_:)), keyEquivalent: "")
            item.target = self; item.tag = i
            item.image = entry.thumbnail
            sub.addItem(item)
        }
        if !entries.isEmpty {
            sub.addItem(.separator())
            let note = NSMenuItem(title: "Seit Programmstart, höchstens 10", action: nil, keyEquivalent: "")
            note.isEnabled = false
            sub.addItem(note)
        }
        historyItem.submenu = sub
        historyItem.isEnabled = !entries.isEmpty
    }

    /// Countdown der verzögerten Aufnahme im Symbol; nil = vorbei.
    func setCountdown(_ seconds: Int?) {
        guard !isRecording, let button = item.button else { return }
        isCountingDown = seconds != nil
        if let seconds {
            let config = NSImage.SymbolConfiguration(pointSize: 15, weight: .bold)
            button.image = NSImage(systemSymbolName: "timer", accessibilityDescription: "Countdown")?.withSymbolConfiguration(config)
            button.title = " \(seconds)"
            button.imagePosition = .imageLeading
            item.length = NSStatusItem.variableLength
            button.toolTip = "Aufnahme in \(seconds) s – Klick bricht ab"
        } else {
            setRecording(false)
        }
    }

    private var recordLabel = "⌃F2"
    func setRecordLabel(_ label: String) { recordLabel = label; if !isRecording { recordItem.title = "Bildschirmaufnahme starten (MP4)   \(label)" } }

    /// Rotes Icon mit laufender Zeit während der Aufnahme.
    func setRecording(_ recording: Bool, elapsed: TimeInterval = 0) {
        isRecording = recording
        guard let button = item.button else { return }
        if recording {
            let config = NSImage.SymbolConfiguration(pointSize: 15, weight: .bold)
            button.image = NSImage(systemSymbolName: "record.circle.fill", accessibilityDescription: "Aufnahme läuft")?.withSymbolConfiguration(config)
            button.contentTintColor = .systemRed
            button.title = " " + RecordingSession.formatted(elapsed)
            button.imagePosition = .imageLeading
            item.length = NSStatusItem.variableLength
            button.toolTip = "Aufnahme läuft – Klick zum Stoppen"
            recordItem.title = "Aufnahme stoppen"
        } else {
            let config = NSImage.SymbolConfiguration(pointSize: 17, weight: .bold)
            button.image = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: "HasiShot")?.withSymbolConfiguration(config)
            button.contentTintColor = nil
            button.title = ""
            button.imagePosition = .imageOnly
            item.length = NSStatusItem.squareLength
            button.toolTip = "HasiShot – Klick: Bereich · ⌥-Klick: ganzer Bildschirm"
            recordItem.title = "Bildschirmaufnahme starten (MP4)   \(recordLabel)"
        }
    }
    func setFullScreenLabel(_ label: String) { fullScreenItem.title = "Ganzen Bildschirm aufnehmen   \(label)" }

    func setReopenEnabled(_ enabled: Bool) { reopenItem.isEnabled = enabled }
    func setShortcutLabel(_ label: String) { captureItem.title = "Bereich aufnehmen   \(label)" }

    func menuDidClose(_ menu: NSMenu) { item.menu = nil }
}
