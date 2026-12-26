import AppKit
import HasiShotCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusBar: StatusBarController?
    private var hotKeys: HotKeyManager?
    private var selection: SelectionOverlayController?
    /// Alle offenen Editoren. Ein zweiter Screenshot schließt den ersten nicht —
    /// wer zwei Bilder nebeneinander vergleichen will, bekommt zwei Fenster.
    private var editors: [EditorWindowController] = []
    private var settingsWindow: SettingsWindowController?
    /// Nur während Aufnahme und Auswahl gesetzt — nicht, solange ein Editor offen ist.
    private var isBusy = false
    /// Eine Aufnahme im Verlauf: Bild, Maßstab, Markierungen, Zeitpunkt.
    struct Session {
        let id: UUID
        let image: CGImage
        let scale: CGFloat
        var annotations: [Annotation]
        let date: Date
    }
    /// Die letzten 10 Aufnahmen seit Programmstart, neueste zuerst.
    private var history = CaptureHistory<Session>(limit: 10)
    private var lastSession: Session? { history.latest }
    /// Angeheftete Screenshots (schweben über allem).
    private var pins: [PinWindowController] = []
    private var countdownTask: Task<Void, Never>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = MainMenu.build()
        if let dir = SelfTest.outputDirectory {
            SelfTest.run(into: dir)
            return
        }
        if let path = SelfTest.recordTestPath {
            SelfTest.runRecordTest(to: path)
            return
        }
        if SelfTest.wantsPermissionCheck {
            SelfTest.runPermissionCheck()
            return
        }
        Settings.applyAtLaunch()
        hotKeys = HotKeyManager { [weak self] hotKey in
            switch hotKey.action {
            case .region: self?.startCapture()
            case .fullScreen: self?.captureFullScreen()
            case .record: self?.toggleRecording()
            }
        }
        statusBar = StatusBarController(shortcutLabel: applyHotKeys(), actions: StatusBarActions(
            capture: { [weak self] in self?.startCapture() },
            fullScreen: { [weak self] in self?.captureFullScreen() },
            reopen: { [weak self] in self?.reopenLast() },
            openFolder: { [weak self] in self?.openFolder() },
            settings: { [weak self] in self?.showSettings() },
            about: { [weak self] in self?.showAbout() },
            toggleRecording: { [weak self] in self?.toggleRecording() },
            guide: { [weak self] in self?.showGuide() },
            delayedCapture: { [weak self] seconds in self?.startDelayedCapture(seconds: seconds) },
            cancelDelay: { [weak self] in self?.cancelDelayedCapture() },
            openHistory: { [weak self] index in self?.reopen(historyIndex: index) }))
        NotificationCenter.default.addObserver(forName: Settings.changed, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { guard let self else { return }; self.statusBar?.setShortcutLabel(self.applyHotKeys()) }
        }
    }

    /// Registriert die Hotkeys laut Einstellungen und liefert das Label für das Menü.
    @discardableResult
    private func applyHotKeys() -> String {
        guard let hotKeys else { return "" }
        hotKeys.unregisterAll()
        var labels: [String] = []
        for setting in [Settings.hotkeyRegion, Settings.hotkeyRegionAlt].compactMap({ $0 }) {
            if hotKeys.register(HotKeyManager.HotKey(setting, action: .region)) { labels.append(setting.label) }
        }
        var fullScreenLabel = "–"
        if let setting = Settings.hotkeyFullScreen, hotKeys.register(HotKeyManager.HotKey(setting, action: .fullScreen)) { fullScreenLabel = setting.label }
        statusBar?.setFullScreenLabel(fullScreenLabel)
        var recordLabel = "–"
        if let setting = Settings.hotkeyRecord, hotKeys.register(HotKeyManager.HotKey(setting, action: .record)) { recordLabel = setting.label }
        statusBar?.setRecordLabel(recordLabel)
        return labels.joined(separator: " / ")
    }

    func captureFullScreen() {
        guard !isBusy else { return }
        isBusy = true
        Task { @MainActor in
            do {
                let captures = try await captureWithoutEditors()
                let mouse = NSEvent.mouseLocation
                let chosen = captures.first { $0.screen.frame.contains(mouse) } ?? captures[0]
                let scale = CGFloat(chosen.image.width) / chosen.screen.frame.width
                finish()
                copyImmediately(image: chosen.image, scale: scale)
                openEditor(image: chosen.image, scale: scale, annotations: [])
            } catch CaptureError.notPermitted {
                PermissionAlert.show(); finish()
            } catch {
                let alert = NSAlert(); alert.messageText = "Aufnahme fehlgeschlagen"; alert.informativeText = error.localizedDescription; alert.runModal(); finish()
            }
        }
    }

    // MARK: Bildschirmaufnahme

    private var recording: RecordingSession?
    private var stoppingRecording = false

    func toggleRecording() {
        if recording != nil { stopRecording(); return }
        guard !isBusy else { return }
        isBusy = true
        Task { @MainActor in
            do {
                let captures = try await captureWithoutEditors()
                let controller = SelectionOverlayController(captures: captures) { [weak self] result in
                    guard let self else { return }
                    self.selection = nil
                    guard let result else { self.finish(); return }
                    self.startRecording(on: result.screen, rect: result.rect, scale: result.scale)
                }
                self.selection = controller
                controller.present()
            } catch CaptureError.notPermitted {
                PermissionAlert.show(); finish()
            } catch {
                showError("Aufnahme fehlgeschlagen", error); finish()
            }
        }
    }

    private func startRecording(on screen: NSScreen, rect: CGRect, scale: CGFloat) {
        Task { @MainActor in
            do {
                let display = try await RecordingSession.displayID(for: screen)
                let dir = Exporter.autoSaveDirectory
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let url = dir.appendingPathComponent(Exporter.defaultFileName().replacingOccurrences(of: ".png", with: ".mp4"))
                try? FileManager.default.removeItem(at: url)
                let recorder = ScreenRecorder(display: display, sourceRect: rect, scale: scale, outputURL: url)
                try await recorder.start()
                let session = RecordingSession(recorder: recorder)
                session.onTick = { [weak self] elapsed in self?.statusBar?.setRecording(true, elapsed: elapsed) }
                session.onAutoStop = { [weak self] in self?.stopRecording() }
                recording = session
                statusBar?.setRecording(true)
                stepAside()
            } catch {
                showError("Aufnahme konnte nicht gestartet werden", error)
                finish()
            }
        }
    }

    private func stopRecording() {
        guard let session = recording, !stoppingRecording else { return }
        stoppingRecording = true
        Task { @MainActor in
            defer { stoppingRecording = false; recording = nil; statusBar?.setRecording(false); finish() }
            do {
                let seconds = try await session.stop()
                let url = session.outputURL
                NSPasteboard.general.clearContents()
                NSPasteboard.general.writeObjects([url as NSURL])
                NSWorkspace.shared.activateFileViewerSelecting([url])
                NSLog("HasiShot: Aufnahme gespeichert (%.0f s): %@", seconds, url.path)
            } catch {
                showError("Aufnahme konnte nicht gespeichert werden", error)
            }
        }
    }

    private func showError(_ title: String, _ error: Error) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = error.localizedDescription
        alert.runModal()
    }

    func openFolder() {
        let dir = Exporter.autoSaveDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(dir)
    }

    private var aboutWindow: AboutWindowController?
    private var guideWindow: GuideWindowController?

    private var guideStorage: GuideStorage { GuideStorage(baseDirectory: Exporter.autoSaveDirectory) }

    func showGuide() {
        if guideWindow == nil { guideWindow = GuideWindowController(storage: guideStorage) }
        guideWindow?.present()
    }

    /// Bild als Schritt speichern, in die Zwischenablage legen; true = Editor schließen.
    private func addGuideStep(_ image: NSImage, caption: String) -> Bool {
        guard let png = Exporter.pngData(image) else { return false }
        let storage = guideStorage
        var guide = storage.load()
        do {
            let step = try storage.addImage(pngData: png, caption: caption)
            guide.steps.append(step)
            try storage.save(guide)
        } catch {
            showError("Schritt konnte nicht gespeichert werden", error)
            return false
        }
        Exporter.copy(image)
        guideWindow?.present()
        return true
    }

    func showAbout() {
        if aboutWindow == nil { aboutWindow = AboutWindowController() }
        aboutWindow?.present()
    }

    /// Wie das Windows-Snipping-Tool: direkt nach der Auswahl in die Zwischenablage, noch vor dem Bearbeiten.
    private func copyImmediately(image: CGImage, scale: CGFloat) {
        guard Settings.copyOnCapture else { return }
        Exporter.copy(AnnotationRenderer.render(base: image, annotations: [], scale: scale, watermark: Settings.watermarkString))
    }

    func showSettings() {
        if settingsWindow == nil { settingsWindow = SettingsWindowController() }
        settingsWindow?.present()
    }

    func startCapture() {
        guard !isBusy else { return }
        isBusy = true
        Task { @MainActor in
            do {
                let captures = try await captureWithoutEditors()
                let controller = SelectionOverlayController(captures: captures) { [weak self] result in
                    guard let self else { return }
                    self.selection = nil
                    guard let result else { self.finish(); return }
                    self.finish()
                    self.copyImmediately(image: result.image, scale: result.scale)
                    self.openEditor(image: result.image, scale: result.scale, annotations: [])
                }
                self.selection = controller
                controller.present()
            } catch CaptureError.notPermitted {
                PermissionAlert.show()
                finish()
            } catch {
                let alert = NSAlert()
                alert.messageText = "Aufnahme fehlgeschlagen"
                alert.informativeText = error.localizedDescription
                alert.runModal()
                finish()
            }
        }
    }

    func reopenLast() { reopen(historyIndex: 0) }

    func reopen(historyIndex index: Int) {
        guard !isBusy, history.items.indices.contains(index) else { return }
        let session = history.items[index]
        openEditor(image: session.image, scale: session.scale, annotations: session.annotations, sessionID: session.id, date: session.date)
    }

    // MARK: Verzögerte Aufnahme

    /// Wie beim Snipping Tool: erst nach ein paar Sekunden einfrieren — Zeit, ein Menü oder einen Tooltip zu öffnen.
    /// Der Countdown läuft im Menüleisten-Symbol; ein Klick darauf bricht ab.
    func startDelayedCapture(seconds: Int) {
        guard !isBusy, countdownTask == nil else { return }
        countdownTask = Task { @MainActor [weak self] in
            for remaining in stride(from: seconds, to: 0, by: -1) {
                self?.statusBar?.setCountdown(remaining)
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if Task.isCancelled { self?.statusBar?.setCountdown(nil); return }
            }
            guard let self else { return }
            self.statusBar?.setCountdown(nil)
            self.countdownTask = nil
            self.startCapture()
        }
    }

    func cancelDelayedCapture() {
        countdownTask?.cancel()
        countdownTask = nil
        statusBar?.setCountdown(nil)
    }

    // MARK: Anheften

    private func pin(_ image: NSImage) {
        let controller = PinWindowController(image: image)
        controller.onClose = { [weak self, weak controller] in
            self?.pins.removeAll { $0 === controller }
        }
        pins.append(controller)
        controller.present()
    }

    /// Bildschirm aufnehmen, ohne dass offene Editoren mit aufs Bild kommen:
    /// kurz ausblenden, aufnehmen, wieder zeigen. Die Auswahl legt sich danach
    /// ohnehin über alles.
    private func captureWithoutEditors() async throws -> [DisplayCapture] {
        let sichtbar = (editors.compactMap(\.window) + pins.compactMap(\.window)).filter(\.isVisible)
        sichtbar.forEach { $0.orderOut(nil) }
        defer { sichtbar.forEach { $0.orderFront(nil) } }
        return try await ScreenCapturer.capture()
    }

    private func openEditor(image: CGImage, scale: CGFloat, annotations: [Annotation], sessionID: UUID = UUID(), date: Date = Date()) {
        let controller = EditorWindowController(image: image, scale: scale, annotations: annotations) { outcome in
            switch outcome {
            case .copy(let rendered):
                Exporter.copy(rendered)
                Exporter.autoSave(rendered)
                return true
            case .save(let rendered):
                return Exporter.save(rendered)
            case .addStep(let rendered, let caption):
                return self.addGuideStep(rendered, caption: caption)
            case .pin(let rendered):
                self.pin(rendered)
                return true
            case .cancel:
                return true
            }
        }
        controller.watermark = Settings.watermarkString
        controller.onClose = { [weak self, weak controller] in
            guard let self else { return }
            if let controller {
                self.history.push(Session(id: sessionID, image: image, scale: scale, annotations: controller.annotations, date: date),
                                  sameAs: { $0.id == sessionID })
                self.editors.removeAll { $0 === controller }
            }
            self.statusBar?.setReopenEnabled(self.lastSession != nil)
            self.statusBar?.setHistory(self.history.items.map { StatusBarController.HistoryEntry(session: $0) })
            self.hideIfIdle()
        }
        // Ein zweites Fenster nicht genau auf das erste legen.
        if let vorheriges = editors.last?.window, let neues = controller.window {
            neues.setFrameTopLeftPoint(vorheriges.cascadeTopLeft(from: .zero))
            controller.present(centered: false)
        } else {
            controller.present()
        }
        editors.append(controller)
    }

    private func finish() {
        isBusy = false
        hideIfIdle()
    }

    /// Zurück zur vorherigen App — aber nur, wenn kein Editor mehr offen ist.
    /// Sonst verschwänden mit dem Ausblenden auch die Fenster, die gerade
    /// jemand bearbeitet.
    private func hideIfIdle() {
        guard editors.isEmpty, selection == nil else { return }
        stepAside()
    }

    /// Zurück zur vorherigen App. Mit angehefteten Bildern nur deaktivieren — Ausblenden nähme sie mit.
    private func stepAside() {
        if pins.isEmpty { NSApp.hide(nil) } else { NSApp.deactivate() }
    }
}
