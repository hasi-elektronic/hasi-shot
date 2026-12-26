import AppKit
import HasiShotCore

/// Knopf, an dem man den fertigen Screenshot herauszieht — direkt in Mail, Finder, Nachrichten, Outlook …
/// Es wird eine PNG-Datei im temporären Ordner abgelegt und als Datei gezogen.
final class DragImageButton: NSButton, NSDraggingSource {
    /// Liefert das gerenderte Bild in dem Moment, in dem das Ziehen beginnt.
    var imageProvider: (() -> NSImage?)?

    convenience init() {
        self.init(frame: .zero)
        image = NSImage(systemSymbolName: "hand.draw", accessibilityDescription: "Bild herausziehen")
        bezelStyle = .texturedRounded
        toolTip = "Bild herausziehen – in Mail, Finder, Nachrichten, Outlook …"
        setButtonType(.momentaryPushIn)
    }

    override func mouseDown(with event: NSEvent) {
        highlight(true)
        defer { highlight(false) }
        let start = event.locationInWindow
        // Eigene Schleife: erst ab ein paar Punkten Bewegung beginnt das Ziehen; ein bloßer Klick zeigt den Hinweis.
        while let next = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if next.type == .leftMouseUp {
                showHint()
                return
            }
            if hypot(next.locationInWindow.x - start.x, next.locationInWindow.y - start.y) > 3 {
                beginDrag(with: next)
                return
            }
        }
    }

    private func beginDrag(with event: NSEvent) {
        guard let rendered = imageProvider?(), let png = Exporter.pngData(rendered) else { NSSound.beep(); return }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("HasiShot", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(Exporter.defaultFileName())
        do { try png.write(to: url) } catch { NSSound.beep(); return }

        let item = NSDraggingItem(pasteboardWriter: url as NSURL)
        let maxSide: CGFloat = 160
        let f = min(1, maxSide / max(rendered.size.width, rendered.size.height))
        let size = CGSize(width: rendered.size.width * f, height: rendered.size.height * f)
        let p = convert(event.locationInWindow, from: nil)
        item.setDraggingFrame(CGRect(x: p.x - size.width / 2, y: p.y - size.height / 2, width: size.width, height: size.height), contents: rendered)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    private func showHint() {
        let popover = NSPopover()
        popover.behavior = .transient
        let label = NSTextField(labelWithString: "Mit gedrückter Maustaste herausziehen –\nz. B. in eine Mail, den Finder oder einen Chat.")
        label.frame = CGRect(x: 12, y: 10, width: 300, height: 34)
        let vc = NSViewController()
        vc.view = NSView(frame: CGRect(x: 0, y: 0, width: 324, height: 54))
        vc.view.addSubview(label)
        popover.contentViewController = vc
        popover.show(relativeTo: bounds, of: self, preferredEdge: .minY)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? .copy : []
    }
}
