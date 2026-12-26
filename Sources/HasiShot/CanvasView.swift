import AppKit
import HasiShotCore

final class CanvasView: NSView, NSTextFieldDelegate {
    private(set) var base: CGImage
    private(set) var pointSize: CGSize
    let store: AnnotationStore
    var watermark: String?
    var zoom: CGFloat = 1
    var tool: Tool = .arrow {
        didSet { if tool != .select { deselect() }; window?.invalidateCursorRects(for: self) }
    }
    var style = AnnotationStyle(color: Palette.colors[0].color, lineWidth: Palette.lineWidths[1])
    /// Der Stempel, den das Stempel-Werkzeug setzt. nil = keiner angelegt.
    var stamp: StampDefinition?

    var onChange: (() -> Void)?
    var onCancel: (() -> Void)?
    var onToolKey: ((Tool) -> Void)?
    var onCrop: ((CGRect) -> Void)?
    /// Textmodus: Auswahl hat sich geändert / Esc gedrückt.
    var onTextSelectionChange: (() -> Void)?
    var onTextModeExit: (() -> Void)?

    private var pending: Annotation?
    private var dragStart: CGPoint?
    private var textField: NSTextField?
    private var textOrigin: CGPoint?

    // Auswahlwerkzeug
    private(set) var selectedIndex: Int?
    private var moveOriginal: Annotation?
    private var movePreview: Annotation?
    private var activeHandle: AnnotationGeometry.Handle?

    // Text scannen
    /// Ist gesetzt, solange der Textmodus aktiv ist (auch während die Erkennung noch läuft).
    private(set) var isTextMode = false
    var ocr: OcrResult? { didSet { textSelection = []; needsDisplay = true } }
    private(set) var textSelection: Set<WordRef> = []
    private var textSelectionBase: Set<WordRef> = []
    private var textDragRect: CGRect?

    static let measureText: AnnotationGeometry.TextMeasurer = { string, fontSize in
        NSAttributedString(string: string, attributes: [.font: NSFont.boldSystemFont(ofSize: fontSize)]).size()
    }

    /// Stempel haben ihre eigene Schrift — für Treffertest und Drehgriff dieselbe wie beim Zeichnen.
    static let measure: AnnotationGeometry.TextMeasurer = { string, fontSize in
        if fontSize == StampMetrics.fontSize {
            return NSAttributedString(string: string, attributes: [.font: AnnotationDrawing.stampFont(), .kern: 1.5]).size()
        }
        return measureText(string, fontSize)
    }

    init(base: CGImage, pointSize: CGSize, store: AnnotationStore) {
        self.base = base
        self.pointSize = pointSize
        self.store = store
        super.init(frame: CGRect(origin: .zero, size: pointSize))
    }

    required init?(coder: NSCoder) { fatalError("nicht unterstützt") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    var zoomedSize: CGSize { CGSize(width: pointSize.width * zoom, height: pointSize.height * zoom) }

    /// Nach Zuschneiden: neues Basisbild.
    func replaceBase(_ image: CGImage, pointSize: CGSize) {
        base = image
        self.pointSize = pointSize
        deselect()
        needsDisplay = true
    }

    override func resetCursorRects() {
        let cursor: NSCursor = isTextMode ? .iBeam : (tool == .select ? .arrow : .crosshair)
        addCursorRect(bounds, cursor: cursor)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let gc = NSGraphicsContext.current else { return }
        gc.saveGraphicsState()
        gc.cgContext.scaleBy(x: zoom, y: zoom)
        var shown = store.annotations
        if let i = selectedIndex, let preview = movePreview, shown.indices.contains(i) { shown[i] = preview }
        AnnotationDrawing.drawScene(base: base, pointSize: pointSize, annotations: shown, pending: tool == .crop || isTextMode ? nil : pending, watermark: watermark)
        if tool == .crop, case .rect(let r, _)? = pending {
            NSColor.black.withAlphaComponent(0.35).setFill()
            let dim = NSBezierPath(rect: CGRect(origin: .zero, size: pointSize)); dim.appendRect(r); dim.windingRule = .evenOdd; dim.fill()
            let border = NSBezierPath(rect: r); border.lineWidth = 1 / zoom; border.setLineDash([4 / zoom, 3 / zoom], count: 2, phase: 0)
            NSColor.white.setStroke(); border.stroke()
        }
        if isTextMode {
            drawTextOverlay()
        } else if let i = selectedIndex, shown.indices.contains(i) {
            drawSelection(of: shown[i])
        }
        gc.restoreGraphicsState()
    }

    private func drawSelection(of annotation: Annotation) {
        let outline: NSBezierPath
        if let corners = AnnotationGeometry.outline(of: annotation, textSize: Self.measure) {
            // Gedrehter Rahmen, etwas nach außen versetzt.
            let center = CGPoint(x: corners.map(\.x).reduce(0, +) / 4, y: corners.map(\.y).reduce(0, +) / 4)
            let grown = corners.map { p -> CGPoint in
                let d = hypot(p.x - center.x, p.y - center.y)
                guard d > 0 else { return p }
                return CGPoint(x: p.x + (p.x - center.x) / d * 6, y: p.y + (p.y - center.y) / d * 6)
            }
            outline = NSBezierPath()
            outline.move(to: grown[0]); grown.dropFirst().forEach { outline.line(to: $0) }; outline.close()
        } else {
            let box = AnnotationGeometry.boundingBox(of: annotation, counterRadius: AnnotationDrawing.counterRadius, textSize: Self.measure).insetBy(dx: -5, dy: -5)
            outline = NSBezierPath(rect: box)
        }
        outline.lineWidth = 1.5 / zoom
        outline.setLineDash([5 / zoom, 3 / zoom], count: 2, phase: 0)
        NSColor.systemBlue.setStroke()
        outline.stroke()
        let size = 8 / zoom
        for (handle, point) in AnnotationGeometry.handles(for: annotation, textSize: Self.measure) {
            if handle == .rotate {
                // Stiel von der Oberkante zum runden Drehgriff.
                if let frame = AnnotationGeometry.localFrame(of: annotation, textSize: Self.measure), let angle = AnnotationGeometry.rotation(of: annotation) {
                    let stem = NSBezierPath()
                    stem.move(to: AnnotationGeometry.rotate(CGPoint(x: frame.center.x, y: frame.rect.minY - 6), around: frame.center, by: angle))
                    stem.line(to: point)
                    stem.lineWidth = 1 / zoom
                    NSColor.systemBlue.setStroke(); stem.stroke()
                }
                let r = 6 / zoom
                let circle = NSBezierPath(ovalIn: CGRect(x: point.x - r, y: point.y - r, width: r * 2, height: r * 2))
                NSColor.systemBlue.setFill(); circle.fill()
                NSColor.white.setStroke(); circle.lineWidth = 1.5 / zoom; circle.stroke()
                continue
            }
            let square = NSBezierPath(rect: CGRect(x: point.x - size / 2, y: point.y - size / 2, width: size, height: size))
            NSColor.white.setFill(); square.fill()
            NSColor.systemBlue.setStroke(); square.lineWidth = 1 / zoom; square.stroke()
        }
    }

    /// Textmodus: Bild leicht abdunkeln, erkannte Wörter hell hinterlegen, Auswahl blau.
    private func drawTextOverlay() {
        NSColor.black.withAlphaComponent(0.25).setFill()
        NSBezierPath(rect: CGRect(origin: .zero, size: pointSize)).fill()
        guard let ocr else { return }
        for ref in ocr.allWords {
            guard let word = ocr.word(ref) else { continue }
            let box = word.box.insetBy(dx: -2, dy: -1)
            let path = NSBezierPath(roundedRect: box, xRadius: 3, yRadius: 3)
            if textSelection.contains(ref) {
                NSColor.systemBlue.withAlphaComponent(0.45).setFill(); path.fill()
                NSColor.systemBlue.setStroke(); path.lineWidth = 1 / zoom; path.stroke()
            } else {
                NSColor.white.withAlphaComponent(0.35).setFill(); path.fill()
            }
        }
        if let r = textDragRect {
            let path = NSBezierPath(rect: r)
            path.lineWidth = 1 / zoom
            path.setLineDash([4 / zoom, 3 / zoom], count: 2, phase: 0)
            NSColor.white.setStroke(); path.stroke()
        }
    }

    // MARK: Textmodus

    func beginTextMode() {
        commitTextIfNeeded()
        deselect()
        isTextMode = true
        textSelection = []
        window?.invalidateCursorRects(for: self)
        window?.makeFirstResponder(self)
        needsDisplay = true
    }

    func endTextMode() {
        guard isTextMode else { return }
        isTextMode = false
        textSelection = []
        textDragRect = nil
        window?.invalidateCursorRects(for: self)
        needsDisplay = true
    }

    func selectAllText() {
        guard let ocr else { return }
        textSelection = Set(ocr.allWords)
        onTextSelectionChange?()
        needsDisplay = true
    }

    /// Nur für den Selbsttest.
    func debugSetTextSelection(_ selection: Set<WordRef>) { textSelection = selection; needsDisplay = true }

    private func textMouseDown(_ p: CGPoint, event: NSEvent) {
        guard let ocr else { return }
        let additive = event.modifierFlags.contains(.shift) || event.modifierFlags.contains(.command)
        textSelectionBase = additive ? textSelection : []
        if event.clickCount >= 2, let ref = ocr.word(at: p) {
            textSelection = textSelectionBase.union(ocr.line(of: ref))
        } else if let ref = ocr.word(at: p) {
            textSelection = textSelectionBase.union([ref])
        } else {
            textSelection = textSelectionBase
        }
        dragStart = p
        onTextSelectionChange?()
        needsDisplay = true
    }

    private func textMouseDragged(_ p: CGPoint) {
        guard let ocr, let start = dragStart else { return }
        let r = CGRect(x: min(start.x, p.x), y: min(start.y, p.y), width: abs(p.x - start.x), height: abs(p.y - start.y))
        textDragRect = r
        textSelection = textSelectionBase.union(ocr.words(in: r))
        onTextSelectionChange?()
        needsDisplay = true
    }

    // MARK: Auswahl

    func deselect() {
        guard selectedIndex != nil else { return }
        selectedIndex = nil
        movePreview = nil
        moveOriginal = nil
        needsDisplay = true
    }

    /// Nach Undo/Redo: Auswahl verwerfen, wenn der Index nicht mehr existiert.
    func validateSelection() {
        if let i = selectedIndex, !store.annotations.indices.contains(i) { deselect() }
        needsDisplay = true
    }

    func deleteSelection() {
        guard let i = selectedIndex else { return }
        store.remove(at: i)
        selectedIndex = nil
        movePreview = nil
        moveOriginal = nil
        onChange?()
        needsDisplay = true
    }

    /// Markierten Text oder Stempel um `degrees` weiterdrehen (Taste R).
    func rotateSelection(by degrees: CGFloat) {
        guard let i = selectedIndex, store.annotations.indices.contains(i),
              let current = AnnotationGeometry.rotation(of: store.annotations[i]) else { NSSound.beep(); return }
        // Auf das Raster einrasten, dann weiterdrehen — so landet man nach ein paar Tastendrücken wieder bei 0°.
        let snapped = (current / 15).rounded() * 15
        let next = abs(snapped - current) < 0.5 ? snapped + degrees : (degrees > 0 ? (current / 15).rounded(.up) * 15 : (current / 15).rounded(.down) * 15)
        store.replace(at: i, with: AnnotationGeometry.withRotation(store.annotations[i], next))
        onChange?()
        needsDisplay = true
    }

    /// Nur für den Selbsttest.
    func debugSelect(_ index: Int) { selectedIndex = index; needsDisplay = true }

    // MARK: Maus

    private func point(_ event: NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow, from: nil)
        return CGPoint(x: p.x / zoom, y: p.y / zoom)
    }

    override func mouseDown(with event: NSEvent) {
        commitTextIfNeeded()
        let p = point(event)
        if isTextMode { textMouseDown(p, event: event); return }
        switch tool {
        case .select:
            if let i = selectedIndex, store.annotations.indices.contains(i),
               let handle = AnnotationGeometry.handleHit(p, for: store.annotations[i], tolerance: 8 / zoom, textSize: Self.measure) {
                activeHandle = handle
                moveOriginal = store.annotations[i]
            } else {
                let hit = AnnotationGeometry.hitTest(p, in: store.annotations, counterRadius: AnnotationDrawing.counterRadius, textSize: Self.measure)
                selectedIndex = hit
                moveOriginal = hit.map { store.annotations[$0] }
                activeHandle = nil
            }
            movePreview = nil
            dragStart = p
        case .text:
            beginTextEntry(at: p)
        case .counter:
            store.add(.counter(center: p, number: store.nextCounter, color: style.color))
            onChange?()
        case .stamp:
            guard let stamp else { NSSound.beep(); return }
            store.add(.stamp(center: p, text: stamp.resolvedText, color: stamp.color))
            onChange?()
        case .freehand:
            dragStart = p
            pending = .freehand(points: [p], style: style)
        default:
            dragStart = p
            pending = shape(from: p, to: p)
        }
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let p = point(event)
        if isTextMode { textMouseDragged(p); return }
        if tool == .select {
            guard let start = dragStart, let original = moveOriginal else { return }
            if let handle = activeHandle {
                let step: CGFloat? = event.modifierFlags.contains(.shift) ? 15 : nil
                movePreview = AnnotationGeometry.resize(original, handle: handle, to: p, textSize: Self.measure, step: step)
            } else {
                movePreview = AnnotationGeometry.translate(original, by: CGSize(width: p.x - start.x, height: p.y - start.y))
            }
            needsDisplay = true
            return
        }
        updatePending(to: p)
    }

    override func mouseUp(with event: NSEvent) {
        guard dragStart != nil else { return }
        if isTextMode {
            textDragRect = nil
            dragStart = nil
            needsDisplay = true
            return
        }
        if tool == .select {
            if let i = selectedIndex, let preview = movePreview {
                store.replace(at: i, with: preview)
                onChange?()
            }
            movePreview = nil
            moveOriginal = nil
            activeHandle = nil
            dragStart = nil
            needsDisplay = true
            return
        }
        updatePending(to: point(event))
        if tool == .crop {
            if case .rect(let r, _)? = pending, r.width >= 3, r.height >= 3 { onCrop?(r) }
            pending = nil
            dragStart = nil
            needsDisplay = true
            return
        }
        if let p = pending, isMeaningful(p) {
            store.add(p)
            onChange?()
        }
        pending = nil
        dragStart = nil
        needsDisplay = true
    }

    private func updatePending(to p: CGPoint) {
        guard let s = dragStart else { return }
        if case .freehand(var pts, let st) = pending {
            pts.append(p)
            pending = .freehand(points: pts, style: st)
        } else {
            pending = shape(from: s, to: p)
        }
        needsDisplay = true
    }

    private func shape(from a: CGPoint, to b: CGPoint) -> Annotation? {
        let rect = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
        switch tool {
        case .arrow: return .arrow(from: a, to: b, style: style)
        case .line: return .line(from: a, to: b, style: style)
        case .rect: return .rect(rect, style: style)
        case .blur: return .blur(rect)
        case .filledRect: return .filledRect(rect, color: style.color)
        case .highlight: return .highlight(rect, color: style.color)
        case .spotlight: return .spotlight(rect)
        case .crop: return .rect(rect, style: AnnotationStyle(color: .white, lineWidth: 1))
        default: return nil
        }
    }

    private func isMeaningful(_ a: Annotation) -> Bool {
        switch a {
        case .arrow(let f, let t, _), .line(let f, let t, _): return hypot(t.x - f.x, t.y - f.y) >= 3
        case .rect(let r, _), .blur(let r), .filledRect(let r, _), .highlight(let r, _), .spotlight(let r): return r.width >= 3 && r.height >= 3
        case .freehand(let pts, _): return pts.count >= 2
        default: return true
        }
    }

    // MARK: Text

    private func beginTextEntry(at p: CGPoint) {
        let field = NSTextField(frame: CGRect(x: p.x * zoom, y: p.y * zoom, width: max(160, (pointSize.width - p.x) * zoom - 4), height: Palette.fontSize * zoom * 1.6))
        field.font = NSFont.boldSystemFont(ofSize: Palette.fontSize * zoom)
        field.textColor = style.color
        field.backgroundColor = NSColor.white.withAlphaComponent(0.85)
        field.isBordered = true
        field.focusRingType = .none
        field.placeholderString = "Text, Enter = OK"
        field.delegate = self
        field.target = self
        field.action = #selector(textEntered)
        addSubview(field)
        window?.makeFirstResponder(field)
        textField = field
        textOrigin = p
    }

    @objc private func textEntered() { commitTextIfNeeded() }

    func commitTextIfNeeded() {
        guard let field = textField else { return }
        let string = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let origin = textOrigin
        removeTextField()
        if !string.isEmpty, let origin {
            store.add(.text(origin: origin, string: string, color: style.color, fontSize: Palette.fontSize))
            onChange?()
        }
        needsDisplay = true
    }

    private func removeTextField() {
        textField?.removeFromSuperview()
        textField = nil
        textOrigin = nil
        window?.makeFirstResponder(self)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            removeTextField()
            needsDisplay = true
            return true
        }
        return false
    }

    // MARK: Tastatur

    override func keyDown(with event: NSEvent) {
        if isTextMode {
            if event.keyCode == 53 { onTextModeExit?(); return }
            super.keyDown(with: event)
            return
        }
        switch event.keyCode {
        case 53: // Esc
            if selectedIndex != nil { deselect() } else { onCancel?() }
            return
        case 51, 117: // Backspace, Entf
            if selectedIndex != nil { deleteSelection(); return }
        default:
            break
        }
        if let chars = event.charactersIgnoringModifiers?.lowercased() {
            if let n = Int(chars), let t = Tool(rawValue: n) { onToolKey?(t); return }
            if chars == "c" { onToolKey?(.crop); return }
            if chars == "s" { onToolKey?(.stamp); return }
            if chars == "f" { onToolKey?(.spotlight); return }
            if chars == "r", selectedIndex != nil {
                rotateSelection(by: event.modifierFlags.contains(.shift) ? -15 : 15)
                return
            }
        }
        super.keyDown(with: event)
    }
}
