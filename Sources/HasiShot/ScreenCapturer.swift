import AppKit
import ScreenCaptureKit

struct DisplayCapture {
    let screen: NSScreen
    let image: CGImage
}

struct SelectionResult {
    let image: CGImage
    let scale: CGFloat
    let screen: NSScreen
    let rect: CGRect   // Punkte, Ursprung oben links des Bildschirms
}

enum CaptureError: Error, LocalizedError {
    case notPermitted
    case noDisplays
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .notPermitted: return "Bildschirmaufnahme nicht erlaubt"
        case .noDisplays: return "Kein Bildschirm gefunden"
        case .failed(let message): return message
        }
    }
}

enum ScreenCapturer {
    @MainActor
    static func capture() async throws -> [DisplayCapture] {
        if !CGPreflightScreenCaptureAccess() {
            guard CGRequestScreenCaptureAccess() else { throw CaptureError.notPermitted }
        }
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            // Nur „Benutzer hat abgelehnt“ ist ein Berechtigungsproblem; alles andere als echten Fehler zeigen.
            let ns = error as NSError
            if ns.domain == SCStreamErrorDomain, ns.code == SCStreamError.userDeclined.rawValue { throw CaptureError.notPermitted }
            throw CaptureError.failed("ScreenCaptureKit: \(ns.domain) \(ns.code) – \(ns.localizedDescription)")
        }
        var results: [DisplayCapture] = []
        for display in content.displays {
            guard let screen = NSScreen.screens.first(where: { $0.displayID == display.displayID }) else { continue }
            let scale = screen.backingScaleFactor
            let config = SCStreamConfiguration()
            config.width = Int(CGFloat(display.width) * scale)
            config.height = Int(CGFloat(display.height) * scale)
            config.showsCursor = false
            config.captureResolution = .best
            let filter = SCContentFilter(display: display, excludingWindows: [])
            let image: CGImage
            do {
                image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            } catch {
                let ns = error as NSError
                throw CaptureError.failed("Screenshot fehlgeschlagen: \(ns.domain) \(ns.code) – \(ns.localizedDescription)")
            }
            results.append(DisplayCapture(screen: screen, image: image))
        }
        guard !results.isEmpty else { throw CaptureError.noDisplays }
        return results
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}

enum PermissionAlert {
    private static var watcher: Timer?

    /// Zeigt den Hinweis, öffnet die Systemeinstellungen und startet HasiShot automatisch neu,
    /// sobald die Berechtigung erteilt wurde (macOS liest sie erst nach einem Neustart des Prozesses).
    @MainActor
    static func show() {
        let alert = NSAlert()
        alert.messageText = "Bildschirmaufnahme nicht erlaubt"
        alert.informativeText = "HasiShot braucht die Berechtigung „Bildschirmaufnahme“.\n\nIn den Systemeinstellungen den Schalter für HasiShot einschalten. HasiShot startet danach automatisch neu."
        alert.addButton(withTitle: "Systemeinstellungen öffnen")
        alert.addButton(withTitle: "Abbrechen")
        let choice = alert.runModal()
        guard choice == .alertFirstButtonReturn else { return }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
        startWatchingForGrant()
    }

    /// Prüft alle 2 s, ob die Berechtigung inzwischen vorliegt, und startet die App dann neu.
    @MainActor
    private static func startWatchingForGrant() {
        watcher?.invalidate()
        var ticks = 0
        watcher = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { timer in
            ticks += 1
            if CGPreflightScreenCaptureAccess() {
                timer.invalidate()
                MainActor.assumeIsolated { relaunch() }
            } else if ticks > 300 { // 10 Minuten, dann aufgeben
                timer.invalidate()
            }
        }
    }

    @MainActor
    static func relaunch() {
        let bundleURL = Bundle.main.bundleURL
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: bundleURL, configuration: config) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }
}
