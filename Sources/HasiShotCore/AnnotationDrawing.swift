import AppKit
import CoreImage

/// Zeichnet in den aktuellen NSGraphicsContext. Erwartet geflipptes System (oben links) in Punkten.
public enum AnnotationDrawing {
    public static let blurPixelSize: CGFloat = 12
    public static let counterRadius: CGFloat = 12
    public static let highlightAlpha: CGFloat = 0.4
    public static let highlightCornerRadius: CGFloat = 4
    /// Wie stark der Fokus den Rest abdunkelt.
    public static let spotlightDimAlpha: CGFloat = 0.55
    public static let spotlightCornerRadius: CGFloat = 6

    public static func drawScene(base: CGImage, pointSize: CGSize, annotations: [Annotation], pending: Annotation? = nil, watermark: String? = nil) {
        NSImage(cgImage: base, size: pointSize).draw(in: CGRect(origin: .zero, size: pointSize))
        let all = annotations + (pending.map { [$0] } ?? [])
        for a in all where a.isBlur { drawBlur(a, base: base, pointSize: pointSize) }
        drawSpotlights(all, in: pointSize)
        for a in all where !a.isBlur && !a.isSpotlight { draw(a) }
        if let watermark, !watermark.isEmpty { drawWatermark(watermark, in: pointSize) }
    }

    /// Unten rechts: weiße Schrift auf halbtransparentem dunklem Balken.
    public static func drawWatermark(_ text: String, in size: CGSize) {
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor.white]
        let string = NSAttributedString(string: text, attributes: attrs)
        let textSize = string.size()
        let pad: CGFloat = 6, margin: CGFloat = 10
        let box = CGRect(x: size.width - textSize.width - pad * 2 - margin, y: size.height - textSize.height - pad * 2 + 2 - margin,
                         width: textSize.width + pad * 2, height: textSize.height + pad * 2 - 2)
        NSColor.black.withAlphaComponent(0.55).setFill()
        NSBezierPath(roundedRect: box, xRadius: 5, yRadius: 5).fill()
        string.draw(at: CGPoint(x: box.minX + pad, y: box.minY + pad - 1))
    }

    /// Alle Fokus-Rechtecke gemeinsam: abgedunkelt wird nur, was in keinem liegt.
    /// Jedes Rechteck schneidet per even-odd-Clip ein Loch; die Clips schneiden sich, also bleibt
    /// genau „außerhalb aller Rechtecke“ übrig — auch wenn sie sich überlappen.
    static func drawSpotlights(_ annotations: [Annotation], in size: CGSize) {
        let rects = annotations.compactMap { a -> CGRect? in
            if case .spotlight(let r) = a, r.width >= 1, r.height >= 1 { return r.standardized }
            return nil
        }
        guard !rects.isEmpty else { return }
        let full = CGRect(origin: .zero, size: size)
        NSGraphicsContext.saveGraphicsState()
        for r in rects {
            let outside = NSBezierPath(rect: full)
            outside.append(NSBezierPath(roundedRect: r, xRadius: spotlightCornerRadius, yRadius: spotlightCornerRadius))
            outside.windingRule = .evenOdd
            outside.addClip()
        }
        NSColor.black.withAlphaComponent(spotlightDimAlpha).setFill()
        NSBezierPath(rect: full).fill()
        NSGraphicsContext.restoreGraphicsState()
        NSColor.white.withAlphaComponent(0.9).setStroke()
        for r in rects {
            let border = NSBezierPath(roundedRect: r, xRadius: spotlightCornerRadius, yRadius: spotlightCornerRadius)
            border.lineWidth = 1.5
            border.stroke()
        }
    }

    static func drawBlur(_ annotation: Annotation, base: CGImage, pointSize: CGSize) {
        guard case .blur(let rect) = annotation else { return }
        let r = rect.standardized
        guard r.width >= 1, r.height >= 1 else { return }
        let scale = CGFloat(base.width) / pointSize.width
        let pixelRect = CGRect(x: r.minX * scale, y: r.minY * scale, width: r.width * scale, height: r.height * scale).integral
        guard let cropped = base.cropping(to: pixelRect), let filter = CIFilter(name: "CIPixellate") else { return }
        let input = CIImage(cgImage: cropped)
        filter.setValue(input, forKey: kCIInputImageKey)
        filter.setValue(blurPixelSize * scale, forKey: kCIInputScaleKey)
        filter.setValue(CIVector(x: 0, y: 0), forKey: kCIInputCenterKey)
        guard let output = filter.outputImage?.cropped(to: input.extent),
              let cg = CIContext(options: nil).createCGImage(output, from: input.extent) else { return }
        NSImage(cgImage: cg, size: r.size).draw(in: r)
    }

    public static func draw(_ annotation: Annotation) {
        switch annotation {
        case .arrow(let from, let to, let style):
            drawArrow(from: from, to: to, style: style)
        case .rect(let rect, let style):
            let path = NSBezierPath(rect: rect.standardized)
            path.lineWidth = style.lineWidth
            style.color.setStroke(); path.stroke()
        case .line(let from, let to, let style):
            let path = NSBezierPath(); path.move(to: from); path.line(to: to)
            path.lineWidth = style.lineWidth; path.lineCapStyle = .round
            style.color.setStroke(); path.stroke()
        case .freehand(let points, let style):
            guard let first = points.first else { return }
            let path = NSBezierPath(); path.move(to: first)
            for p in points.dropFirst() { path.line(to: p) }
            path.lineWidth = style.lineWidth; path.lineCapStyle = .round; path.lineJoinStyle = .round
            style.color.setStroke(); path.stroke()
        case .text(let origin, let string, let color, let fontSize, let rotation):
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.boldSystemFont(ofSize: fontSize), .foregroundColor: color,
                .strokeColor: NSColor.white, .strokeWidth: -2.5,
            ]
            let text = NSAttributedString(string: string, attributes: attrs)
            if rotation == 0 {
                text.draw(at: origin)
            } else {
                // Um die Mitte drehen — dieselbe Mitte, die der Treffertest benutzt (Maß ohne Kontur).
                let size = NSAttributedString(string: string, attributes: [.font: NSFont.boldSystemFont(ofSize: fontSize)]).size()
                NSGraphicsContext.saveGraphicsState()
                let t = NSAffineTransform()
                t.translateX(by: origin.x + size.width / 2, yBy: origin.y + size.height / 2)
                t.rotate(byDegrees: rotation)
                t.concat()
                text.draw(at: CGPoint(x: -size.width / 2, y: -size.height / 2))
                NSGraphicsContext.restoreGraphicsState()
            }
        case .blur, .spotlight:
            break
        case .filledRect(let rect, let color):
            color.setFill()
            NSBezierPath(rect: rect.standardized).fill()
        case .highlight(let rect, let color):
            color.withAlphaComponent(highlightAlpha).setFill()
            NSBezierPath(roundedRect: rect.standardized, xRadius: highlightCornerRadius, yRadius: highlightCornerRadius).fill()
        case .stamp(let center, let text, let color, let rotation):
            drawStamp(center: center, text: text, color: color, rotation: rotation)
        case .counter(let center, let number, let color):
            let r = counterRadius
            let circle = NSBezierPath(ovalIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
            color.setFill(); circle.fill()
            NSColor.white.setStroke(); circle.lineWidth = 1.5; circle.stroke()
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.boldSystemFont(ofSize: 13), .foregroundColor: NSColor.white]
            let s = NSAttributedString(string: "\(number)", attributes: attrs)
            let size = s.size()
            s.draw(at: CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2))
        }
    }

    public static func stampFont() -> NSFont { NSFont.systemFont(ofSize: StampMetrics.fontSize, weight: .heavy) }

    /// Gummistempel: Rahmen mit runden Ecken und fetter Text, leicht gedreht, etwas durchscheinend.
    static func drawStamp(center: CGPoint, text: String, color: NSColor, rotation: CGFloat) {
        let attrs: [NSAttributedString.Key: Any] = [.font: stampFont(), .foregroundColor: color.withAlphaComponent(0.85), .kern: 1.5]
        let string = NSAttributedString(string: text, attributes: attrs)
        let size = string.size()
        let frame = StampMetrics.frame(center: .zero, textSize: size)
        NSGraphicsContext.saveGraphicsState()
        let t = NSAffineTransform()
        t.translateX(by: center.x, yBy: center.y)
        t.rotate(byDegrees: rotation)
        t.concat()
        let path = NSBezierPath(roundedRect: frame, xRadius: StampMetrics.cornerRadius, yRadius: StampMetrics.cornerRadius)
        path.lineWidth = StampMetrics.lineWidth
        NSColor.white.withAlphaComponent(0.35).setFill(); path.fill()
        color.withAlphaComponent(0.85).setStroke(); path.stroke()
        string.draw(at: CGPoint(x: -size.width / 2, y: -size.height / 2))
        NSGraphicsContext.restoreGraphicsState()
    }

    static func drawArrow(from: CGPoint, to: CGPoint, style: AnnotationStyle) {
        let dx = to.x - from.x, dy = to.y - from.y
        guard hypot(dx, dy) > 0.5 else { return }
        let angle = atan2(dy, dx)
        let headLength = max(12, style.lineWidth * 4)
        let headWidth = max(8, style.lineWidth * 3)
        let shaftEnd = CGPoint(x: to.x - cos(angle) * headLength * 0.8, y: to.y - sin(angle) * headLength * 0.8)
        let shaft = NSBezierPath(); shaft.move(to: from); shaft.line(to: shaftEnd)
        shaft.lineWidth = style.lineWidth; shaft.lineCapStyle = .round
        style.color.setStroke(); shaft.stroke()
        let base = CGPoint(x: to.x - cos(angle) * headLength, y: to.y - sin(angle) * headLength)
        let perp = CGPoint(x: -sin(angle) * headWidth, y: cos(angle) * headWidth)
        let head = NSBezierPath()
        head.move(to: to)
        head.line(to: CGPoint(x: base.x + perp.x, y: base.y + perp.y))
        head.line(to: CGPoint(x: base.x - perp.x, y: base.y - perp.y))
        head.close()
        style.color.setFill(); head.fill()
    }
}
