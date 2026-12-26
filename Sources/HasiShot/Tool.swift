import AppKit
import HasiShotCore

enum Tool: Int, CaseIterable {
    case select = 0, arrow, rect, line, freehand, text, blur, counter, filledRect, highlight, crop, stamp, spotlight

    var symbol: String {
        switch self {
        case .select: return "cursorarrow"
        case .arrow: return "arrow.up.right"
        case .rect: return "rectangle"
        case .line: return "line.diagonal"
        case .freehand: return "scribble"
        case .text: return "textformat"
        case .blur: return "eye.slash"
        case .counter: return "1.circle"
        case .filledRect: return "rectangle.fill"
        case .highlight: return "highlighter"
        case .crop: return "crop"
        case .stamp: return "seal"
        case .spotlight: return "scope"
        }
    }

    var title: String {
        switch self {
        case .select: return "Auswählen, verschieben, löschen (0)"
        case .arrow: return "Pfeil (1)"
        case .rect: return "Rechteck (2)"
        case .line: return "Linie (3)"
        case .freehand: return "Freihand (4)"
        case .text: return "Text (5)"
        case .blur: return "Unkenntlich machen (6)"
        case .counter: return "Nummer (7)"
        case .filledRect: return "Gefülltes Rechteck – abdecken (8)"
        case .highlight: return "Marker (9)"
        case .crop: return "Zuschneiden (C)"
        case .stamp: return "Stempel (S) – Auswahl im Menü daneben"
        case .spotlight: return "Fokus (F) – alles außerhalb abdunkeln"
        }
    }
}

enum Palette {
    static let colors: [(name: String, color: NSColor)] = [
        ("Rot", NSColor(srgbRed: 0.93, green: 0.11, blue: 0.14, alpha: 1)),
        ("Gelb", NSColor(srgbRed: 1.0, green: 0.84, blue: 0.0, alpha: 1)),
        ("Grün", NSColor(srgbRed: 0.20, green: 0.78, blue: 0.35, alpha: 1)),
        ("Blau", NSColor(srgbRed: 0.23, green: 0.73, blue: 0.87, alpha: 1)),
        ("Weiß", .white),
        ("Schwarz", .black),
    ]
    static let lineWidths: [CGFloat] = [2, 4, 6]
    static let fontSize: CGFloat = 18

    static func swatch(_ color: NSColor) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            let path = NSBezierPath(ovalIn: rect.insetBy(dx: 2, dy: 2))
            color.setFill(); path.fill()
            NSColor.gray.withAlphaComponent(0.6).setStroke(); path.lineWidth = 1; path.stroke()
            return true
        }
        image.isTemplate = false
        return image
    }

    /// Knopf „Eigene Farbe“: gewählte Farbe in der Mitte, bunter Ring außen (wie ein Farbkreis).
    static func customSwatch(_ color: NSColor) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            let center = CGPoint(x: rect.midX, y: rect.midY)
            let steps = 12
            for i in 0..<steps {
                let path = NSBezierPath()
                path.move(to: center)
                path.appendArc(withCenter: center, radius: 8.5, startAngle: CGFloat(i) * 360 / CGFloat(steps), endAngle: CGFloat(i + 1) * 360 / CGFloat(steps))
                path.close()
                NSColor(hue: CGFloat(i) / CGFloat(steps), saturation: 0.85, brightness: 0.95, alpha: 1).setFill()
                path.fill()
            }
            let inner = NSBezierPath(ovalIn: rect.insetBy(dx: 4.5, dy: 4.5))
            color.setFill(); inner.fill()
            NSColor.white.setStroke(); inner.lineWidth = 1.2; inner.stroke()
            return true
        }
        image.isTemplate = false
        return image
    }

    static func widthImage(_ width: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            let d = width + 3
            NSColor.black.setFill()
            NSBezierPath(ovalIn: CGRect(x: rect.midX - d / 2, y: rect.midY - d / 2, width: d, height: d)).fill()
            return true
        }
        image.isTemplate = true
        return image
    }
}
