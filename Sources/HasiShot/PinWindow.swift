import AppKit
import HasiShotCore

/// „Anheften“: der Screenshot schwebt als eigenes Fenster über allen anderen — zum Abtippen,
/// Vergleichen oder als Vorlage. Ziehen verschiebt, Mausrad zoomt, Doppelklick oder Esc schließt.
final class PinWindowController: NSWindowController, NSWindowDelegate {
    private let image: NSImage
    private var scaleFactor: CGFloat = 1
    var onClose: (() -> Void)?

    init(image: NSImage, near point: CGPoint? = nil) {
        self.image = image
        let screen = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let fit = min(1, screen.width * 0.6 / image.size.width, screen.height * 0.6 / image.size.height)
        scaleFactor = fit
        let size = CGSize(width: image.size.width * fit, height: image.size.height * fit)
        let origin = point.map { CGPoint(x: $0.x - size.width / 2, y: $0.y - size.height / 2) }
            ?? CGPoint(x: screen.maxX - size.width - 40, y: screen.maxY - size.height - 40)
        let panel = PinPanel(contentRect: CGRect(origin: origin, size: size), styleMask: [.borderless, .nonactivatingPanel, .resizable], backing: .buffered, defer: false)
        panel.level = .floating
        // NSPanel verschwindet sonst, sobald HasiShot nicht mehr vorne ist — angeheftet heißt: bleibt.
        panel.hidesOnDeactivate = false
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.contentAspectRatio = image.size
        super.init(window: panel)
        panel.delegate = self
        let view = PinView(image: image)
        view.onClose = { [weak self] in self?.close() }
        view.onCopy = { [weak self] in if let self { _ = Exporter.copy(self.image) } }
        view.onZoom = { [weak self] factor in self?.zoom(by: factor) }
        view.onOpacity = { [weak panel] alpha in panel?.alphaValue = alpha }
        panel.contentView = view
    }

    required init?(coder: NSCoder) { fatalError("nicht unterstützt") }

    func present() {
        window?.orderFrontRegardless()
        window?.makeKey()
    }

    /// Größe um den Mittelpunkt ändern, zwischen 15 % und 400 % der Originalgröße.
    private func zoom(by factor: CGFloat) {
        guard let window else { return }
        let newScale = min(4, max(0.15, scaleFactor * factor))
        guard newScale != scaleFactor else { return }
        scaleFactor = newScale
        let f = window.frame
        let size = CGSize(width: image.size.width * newScale, height: image.size.height * newScale)
        window.setFrame(CGRect(x: f.midX - size.width / 2, y: f.midY - size.height / 2, width: size.width, height: size.height), display: true)
    }

    func windowWillClose(_ notification: Notification) { onClose?() }
}

private final class PinPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

private final class PinView: NSView {
    let image: NSImage
    var onClose: (() -> Void)?
    var onCopy: (() -> Void)?
    var onZoom: ((CGFloat) -> Void)?
    var onOpacity: ((CGFloat) -> Void)?

    init(image: NSImage) {
        self.image = image
        super.init(frame: .zero)
        wantsLayer = true
        layer?.borderColor = NSColor(srgbRed: 0.23, green: 0.73, blue: 0.87, alpha: 1).cgColor
        layer?.borderWidth = 1.5
        toolTip = "Angeheftet – ziehen verschiebt, Mausrad zoomt, Doppelklick/Esc schließt, Rechtsklick: Menü"
    }

    required init?(coder: NSCoder) { fatalError("nicht unterstützt") }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        image.draw(in: bounds, from: .zero, operation: .copy, fraction: 1)
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount >= 2 { onClose?(); return }
        window?.performDrag(with: event)
    }

    override func scrollWheel(with event: NSEvent) {
        let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY / 120 : event.scrollingDeltaY / 10
        guard delta != 0 else { return }
        onZoom?(1 + max(-0.3, min(0.3, delta)))
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onClose?(); return }
        if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "c" { onCopy?(); return }
        super.keyDown(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        menu.addItem(withTitle: "Kopieren", action: #selector(copyItem), keyEquivalent: "c").target = self
        menu.addItem(.separator())
        for (title, alpha) in [("Deckkraft 100 %", 1.0), ("Deckkraft 70 %", 0.7), ("Deckkraft 40 %", 0.4)] {
            let item = NSMenuItem(title: title, action: #selector(opacityItem(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = alpha
            item.state = abs((window?.alphaValue ?? 1) - alpha) < 0.01 ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Schließen", action: #selector(closeItem), keyEquivalent: "").target = self
        return menu
    }

    @objc private func copyItem() { onCopy?() }
    @objc private func closeItem() { onClose?() }
    @objc private func opacityItem(_ sender: NSMenuItem) { onOpacity?(sender.representedObject as? CGFloat ?? 1) }
}
