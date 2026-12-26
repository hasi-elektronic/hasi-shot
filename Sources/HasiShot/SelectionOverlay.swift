import AppKit

final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

@MainActor
final class SelectionOverlayController {
    private var windows: [OverlayWindow] = []
    private var completion: ((SelectionResult?) -> Void)?

    init(captures: [DisplayCapture], completion: @escaping (SelectionResult?) -> Void) {
        self.completion = completion
        let windowRects = WindowFinder.visibleWindows()
        for capture in captures {
            let window = OverlayWindow(contentRect: capture.screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.level = .screenSaver
            window.isOpaque = true
            window.backgroundColor = .black
            window.hasShadow = false
            window.isReleasedWhenClosed = false
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            let view = SelectionView(capture: capture, windows: WindowFinder.localRects(windowRects, on: capture.screen))
            view.onSelect = { [weak self] result in self?.finish(with: result) }
            view.onCancel = { [weak self] in self?.finish(with: nil) }
            window.contentView = view
            windows.append(window)
        }
    }

    func present() {
        NSApp.activate(ignoringOtherApps: true)
        for window in windows { window.makeKeyAndOrderFront(nil) }
        let mouse = NSEvent.mouseLocation
        (windows.first { $0.frame.contains(mouse) } ?? windows.first)?.makeKey()
    }

    private func finish(with result: SelectionResult?) {
        guard let completion else { return }
        self.completion = nil
        for window in windows { window.orderOut(nil) }
        windows.removeAll()
        completion(result)
    }
}

final class SelectionView: NSView {
    private let capture: DisplayCapture
    private let image: NSImage
    private let windows: [CGRect]
    private var start: CGPoint?
    private var current: CGPoint?
    private var hovered: CGRect?
    var onSelect: ((SelectionResult) -> Void)?
    var onCancel: (() -> Void)?

    init(capture: DisplayCapture, windows: [CGRect] = []) {
        self.capture = capture
        self.windows = windows
        self.image = NSImage(cgImage: capture.image, size: capture.screen.frame.size)
        super.init(frame: CGRect(origin: .zero, size: capture.screen.frame.size))
    }

    required init?(coder: NSCoder) { fatalError("nicht unterstützt") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.makeFirstResponder(self)
        window?.acceptsMouseMovedEvents = true
        window?.invalidateCursorRects(for: self)
        NSCursor.crosshair.set()
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.window else { return }
            let p = self.convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
            self.updateHover(at: p)
        }
    }

    private func updateHover(at p: CGPoint) {
        let next = bounds.contains(p) ? windows.first { $0.contains(p) }?.intersection(bounds) : nil
        if next != hovered { hovered = next; needsDisplay = true }
    }

    /// Nur für den Selbsttest.
    func debugSetHover(_ rect: CGRect) { hovered = rect; needsDisplay = true }

    private var selectionRect: CGRect? {
        guard let s = start, let c = current else { return nil }
        return CGRect(x: min(s.x, c.x), y: min(s.y, c.y), width: abs(c.x - s.x), height: abs(c.y - s.y))
    }

    override func draw(_ dirtyRect: NSRect) {
        image.draw(in: bounds)
        NSColor.black.withAlphaComponent(0.45).setFill()
        let isWindowHover = selectionRect == nil
        guard let sel = selectionRect ?? hovered else { bounds.fill(); return }
        let dim = NSBezierPath(rect: bounds)
        dim.appendRect(sel)
        dim.windingRule = .evenOdd
        dim.fill()
        (isWindowHover ? NSColor.systemBlue : NSColor.white).setStroke()
        let border = NSBezierPath(rect: isWindowHover ? sel.insetBy(dx: 1, dy: 1) : sel)
        border.lineWidth = isWindowHover ? 2 : 1
        border.stroke()

        let label = "\(Int(sel.width)) × \(Int(sel.height))"
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor.white]
        let text = NSAttributedString(string: label, attributes: attrs)
        let size = text.size()
        var origin = CGPoint(x: sel.minX, y: sel.maxY + 6)
        if origin.y + size.height + 4 > bounds.maxY { origin.y = sel.minY - size.height - 6 }
        let bg = CGRect(x: origin.x - 4, y: origin.y - 2, width: size.width + 8, height: size.height + 4)
        NSColor.black.withAlphaComponent(0.7).setFill()
        NSBezierPath(roundedRect: bg, xRadius: 4, yRadius: 4).fill()
        text.draw(at: origin)
    }

    override func mouseDown(with event: NSEvent) {
        start = convert(event.locationInWindow, from: nil)
        current = start
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        current = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseMoved(with event: NSEvent) {
        guard start == nil else { return }
        updateHover(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseUp(with event: NSEvent) {
        current = convert(event.locationInWindow, from: nil)
        var sel = selectionRect
        start = nil; current = nil; needsDisplay = true
        if let s = sel, s.width < 3 || s.height < 3 { sel = hovered } // Klick ohne Ziehen → Fenster
        guard let sel, sel.width >= 3, sel.height >= 3 else { return }
        let scale = CGFloat(capture.image.width) / bounds.width
        let pixelRect = CGRect(x: sel.minX * scale, y: sel.minY * scale, width: sel.width * scale, height: sel.height * scale).integral
        guard let cropped = capture.image.cropping(to: pixelRect) else { return }
        onSelect?(SelectionResult(image: cropped, scale: scale, screen: capture.screen, rect: sel))
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onCancel?() } else { super.keyDown(with: event) }
    }

    /// Nur für den Selbsttest: simulierte Auswahl anzeigen.
    func debugSetSelection(_ rect: CGRect) {
        start = rect.origin
        current = CGPoint(x: rect.maxX, y: rect.maxY)
        needsDisplay = true
    }
}
