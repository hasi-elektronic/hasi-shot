import AppKit
import HasiShotCore

/// `HasiShot --selftest <ordner>`: rendert Overlay und Editor ohne Mausbedienung in PNGs und beendet die App.
/// Dient der automatischen Sichtprüfung; kein Teil der normalen Bedienung.
@MainActor
enum SelfTest {
    static var outputDirectory: String? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--selftest"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    /// `HasiShot --check`: prüft Berechtigung und Aufnahme, schreibt das Ergebnis nach stdout und beendet die App.
    static var wantsPermissionCheck: Bool { CommandLine.arguments.contains("--check") }

    static func runPermissionCheck() {
        print("Bundle: \(Bundle.main.bundlePath)")
        print("Preflight (CGPreflightScreenCaptureAccess): \(CGPreflightScreenCaptureAccess())")
        Task { @MainActor in
            do {
                let captures = try await ScreenCapturer.capture()
                print("Aufnahme OK: \(captures.count) Display(s), \(captures[0].image.width)x\(captures[0].image.height)")
            } catch {
                print("Aufnahme FEHLER: \(error.localizedDescription)")
            }
            NSApp.terminate(nil)
        }
    }

    /// `HasiShot --record-test <datei.mp4>`: nimmt 3 s eines festen Bereichs auf und beendet die App.
    static var recordTestPath: String? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--record-test"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    static func runRecordTest(to path: String) {
        Task { @MainActor in
            do {
                guard let screen = NSScreen.main else { throw CaptureError.noDisplays }
                let display = try await RecordingSession.displayID(for: screen)
                let recorder = ScreenRecorder(display: display, sourceRect: CGRect(x: 100, y: 100, width: 640, height: 400), scale: screen.backingScaleFactor, outputURL: URL(fileURLWithPath: path))
                try await recorder.start()
                try await Task.sleep(nanoseconds: 3_000_000_000)
                let seconds = try await recorder.stop()
                let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int) ?? 0
                print("Aufnahme OK: \(String(format: "%.2f", seconds)) s, \(size) Bytes")
            } catch {
                print("Aufnahme FEHLER: \(error.localizedDescription)")
            }
            NSApp.terminate(nil)
        }
    }

    static func run(into dir: String) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let scale: CGFloat = 2
        let base = sampleImage(width: 1200, height: 700)

        // Overlay mit simulierter Auswahl
        if let screen = NSScreen.main {
            let capture = DisplayCapture(screen: screen, image: sampleImage(width: Int(screen.frame.width * scale), height: Int(screen.frame.height * scale)))
            let view = SelectionView(capture: capture)
            view.debugSetHover(CGRect(x: 120, y: 90, width: 700, height: 420))
            snapshot(view, to: "\(dir)/overlay-window.png")
            view.debugSetSelection(CGRect(x: 300, y: 200, width: 500, height: 300))
            snapshot(view, to: "\(dir)/overlay.png")
        }

        // Einstellungen, Info- und Anleitung-Fenster (Snapshot erst nach einem Runloop-Durchlauf, sonst fehlen Labels)
        let settings = SettingsWindowController(); settings.window?.orderFront(nil)
        let about = AboutWindowController(); about.window?.orderFront(nil)
        let guideDir = URL(fileURLWithPath: dir).appendingPathComponent("guide-store", isDirectory: true)
        let storage = GuideStorage(baseDirectory: guideDir)
        var guide = Guide(title: "Outlook-Signatur einrichten", customer: "Müller GmbH")
        for caption in ["Outlook öffnen und auf „Datei“ klicken.", "Optionen → E-Mail → Signaturen wählen."] {
            if let png = Exporter.pngData(AnnotationRenderer.render(base: base, annotations: [], scale: scale)), let step = try? storage.addImage(pngData: png, caption: caption) { guide.steps.append(step) }
        }
        try? storage.save(guide)
        let guideWindow = GuideWindowController(storage: storage); guideWindow.window?.orderFront(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            if let v = settings.window?.contentView { snapshot(v, to: "\(dir)/settings.png") }
            if let v = about.window?.contentView { snapshot(v, to: "\(dir)/about.png") }
            if let v = guideWindow.window?.contentView { snapshot(v, to: "\(dir)/guide.png") }
            if let pdf = try? GuideExporter.pdf(for: guide, storage: storage) { try? pdf.write(to: URL(fileURLWithPath: "\(dir)/anleitung.pdf")) }
            settings.close(); about.close(); guideWindow.close()
        }

        // Editor mit Beispiel-Annotationen
        let editor = EditorWindowController(image: base, scale: scale) { result in
            if case .save(let image) = result, let png = Exporter.pngData(image) {
                try? png.write(to: URL(fileURLWithPath: "\(dir)/export.png"))
            }
            return true
        }
        editor.watermark = "Hasi Elektronic · 07042/16391 · 11.09.2026"
        editor.debugAddSampleAnnotations()
        editor.debugSelect(editor.annotations.count - 1)
        editor.present()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            if let view = editor.window?.contentView { snapshot(view, to: "\(dir)/editor.png") }
            editor.saveDocument(nil)
            runTextScanTest(into: dir)
        }
    }

    /// Echte Texterkennung auf einem Bild mit bekanntem Text, dann Textmodus und Anheften als PNG.
    private static func runTextScanTest(into dir: String) {
        let scale: CGFloat = 2
        let image = textSampleImage(scale: scale)
        let pointSize = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        Task { @MainActor in
            let result = await TextRecognizer.recognize(in: image, pointSize: pointSize)
            print("OCR Zeilen: \(result.lines.count), Wörter: \(result.allWords.count)")
            print("OCR Text:\n\(result.allText)")
            for kind in RedactionKind.allCases {
                print("Schwärzen \(kind.title): \(result.text(of: result.sensitiveWords([kind])).replacingOccurrences(of: "\n", with: " | "))")
            }
            let editor = EditorWindowController(image: image, scale: scale) { result in
                if case .save(let rendered) = result, let png = Exporter.pngData(rendered) {
                    try? png.write(to: URL(fileURLWithPath: "\(dir)/redacted.png"))
                }
                return true
            }
            editor.debugTextMode(result, select: result.sensitiveWords([.phone]))
            editor.present()
            try? await Task.sleep(nanoseconds: 700_000_000)
            if let view = editor.window?.contentView { snapshot(view, to: "\(dir)/textmode.png") }
            editor.debugRedactAll()
            editor.endTextMode()
            try? await Task.sleep(nanoseconds: 300_000_000)
            if let view = editor.window?.contentView { snapshot(view, to: "\(dir)/textmode-redacted.png") }
            editor.saveDocument(nil)

            let pin = PinWindowController(image: AnnotationRenderer.render(base: image, annotations: [], scale: scale))
            pin.present()
            try? await Task.sleep(nanoseconds: 300_000_000)
            if let view = pin.window?.contentView { snapshot(view, to: "\(dir)/pin.png") }
            print("Pin-Fenster: \(pin.window.map { "\(Int($0.frame.width))×\(Int($0.frame.height)), Ebene \($0.level.rawValue), versteckt bei Deaktivierung: \($0.hidesOnDeactivate)" } ?? "-")")
            NSApp.terminate(nil)
        }
    }

    private static func textSampleImage(scale: CGFloat) -> CGImage {
        let size = CGSize(width: 620, height: 230)
        let ctx = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.scaleBy(x: scale, y: scale)
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(origin: .zero, size: size))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 20), .foregroundColor: NSColor.black]
        let lines = ["Kontakt: info@hasi-elektronic.de", "Tel. 07042/16391 oder 0171 3920000", "IBAN DE89 3704 0044 0532 0130 00", "Termin 24.11.2026, Rechnung 12345678"]
        for (i, line) in lines.enumerated() {
            NSAttributedString(string: line, attributes: attrs).draw(at: CGPoint(x: 24, y: size.height - 46 - CGFloat(i) * 48))
        }
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()!
    }

    private static func snapshot(_ view: NSView, to path: String) {
        view.window?.layoutIfNeeded()
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    private static func sampleImage(width: Int, height: Int) -> CGImage {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let colors = [CGColor(srgbRed: 0.23, green: 0.73, blue: 0.87, alpha: 1), CGColor(srgbRed: 0.95, green: 0.95, blue: 0.97, alpha: 1)]
        let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: colors as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: width, y: height), options: [])
        ctx.setFillColor(CGColor(srgbRed: 0.2, green: 0.2, blue: 0.25, alpha: 1))
        for i in 0..<6 { ctx.fill(CGRect(x: 80 + i * 180, y: height / 2 - 40, width: 120, height: 80)) }
        return ctx.makeImage()!
    }
}
