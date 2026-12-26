import AppKit

public struct AnnotationStyle: Equatable {
    public var color: NSColor
    public var lineWidth: CGFloat
    public init(color: NSColor, lineWidth: CGFloat) {
        self.color = color
        self.lineWidth = lineWidth
    }
}

/// Alle Koordinaten in Punkten, Ursprung oben links (geflippt).
public enum Annotation: Equatable {
    case arrow(from: CGPoint, to: CGPoint, style: AnnotationStyle)
    case rect(CGRect, style: AnnotationStyle)
    case line(from: CGPoint, to: CGPoint, style: AnnotationStyle)
    case freehand(points: [CGPoint], style: AnnotationStyle)
    /// `rotation` in Grad um die Mitte des Textes (positiv = im Uhrzeigersinn auf dem Bildschirm).
    case text(origin: CGPoint, string: String, color: NSColor, fontSize: CGFloat, rotation: CGFloat = 0)
    case blur(CGRect)
    case counter(center: CGPoint, number: Int, color: NSColor)
    case filledRect(CGRect, color: NSColor)
    /// Marker: halbtransparentes Rechteck mit runden Ecken — wie mit dem Textmarker gezogen, nur gerade.
    case highlight(CGRect, color: NSColor)
    /// Stempel: Text in Rahmen, leicht gedreht — wie ein Gummistempel. `text` ist fertig (ggf. mit Datum).
    /// `rotation` in Grad, neu gesetzte Stempel starten schief (`StampMetrics.angleDegrees`).
    case stamp(center: CGPoint, text: String, color: NSColor, rotation: CGFloat = StampMetrics.angleDegrees)
    /// Fokus: alles außerhalb aller Fokus-Rechtecke wird abgedunkelt — für Anleitungen.
    case spotlight(CGRect)

    public var isBlur: Bool { if case .blur = self { return true }; return false }
    public var isCounter: Bool { if case .counter = self { return true }; return false }
    public var isSpotlight: Bool { if case .spotlight = self { return true }; return false }
}

/// Maße des Stempels — gemeinsam für Zeichnen und Treffertest.
public enum StampMetrics {
    public static let fontSize: CGFloat = 20
    public static let paddingX: CGFloat = 14
    public static let paddingY: CGFloat = 6
    public static let lineWidth: CGFloat = 3
    public static let cornerRadius: CGFloat = 6
    /// Leicht schief, wie von Hand gestempelt.
    public static let angleDegrees: CGFloat = -8

    /// Rahmen um den Text (ungedreht, um `center`).
    public static func frame(center: CGPoint, textSize: CGSize) -> CGRect {
        let w = textSize.width + paddingX * 2, h = textSize.height + paddingY * 2
        return CGRect(x: center.x - w / 2, y: center.y - h / 2, width: w, height: h)
    }

    /// Achsenparalleles Rechteck um den gedrehten Rahmen.
    public static func boundingBox(center: CGPoint, textSize: CGSize, angle: CGFloat = angleDegrees) -> CGRect {
        let f = frame(center: center, textSize: textSize)
        let a = angle * .pi / 180
        let w = abs(f.width * cos(a)) + abs(f.height * sin(a))
        let h = abs(f.width * sin(a)) + abs(f.height * cos(a))
        return CGRect(x: center.x - w / 2, y: center.y - h / 2, width: w, height: h)
    }
}
