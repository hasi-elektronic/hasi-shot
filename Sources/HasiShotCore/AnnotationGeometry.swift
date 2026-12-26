import Foundation

/// Bounding-Box, Treffertest und Verschieben – ohne UI-Abhängigkeit. Textmaße liefert die UI-Schicht.
public enum AnnotationGeometry {
    public typealias TextMeasurer = (_ string: String, _ fontSize: CGFloat) -> CGSize

    /// Abstand des Drehgriffs über der Oberkante (Punkte).
    public static let rotateHandleDistance: CGFloat = 24

    public static func boundingBox(of annotation: Annotation, counterRadius: CGFloat, textSize: TextMeasurer) -> CGRect {
        switch annotation {
        case .arrow(let from, let to, _), .line(let from, let to, _):
            return rect(from: from, to: to)
        case .rect(let r, _), .blur(let r), .filledRect(let r, _), .highlight(let r, _), .spotlight(let r):
            return r.standardized
        case .freehand(let points, _):
            guard let first = points.first else { return .zero }
            var minX = first.x, minY = first.y, maxX = first.x, maxY = first.y
            for p in points { minX = min(minX, p.x); minY = min(minY, p.y); maxX = max(maxX, p.x); maxY = max(maxY, p.y) }
            return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        case .text, .stamp:
            guard let corners = outline(of: annotation, textSize: textSize) else { return .zero }
            return box(around: corners)
        case .counter(let center, _, _):
            return CGRect(x: center.x - counterRadius, y: center.y - counterRadius, width: counterRadius * 2, height: counterRadius * 2)
        }
    }

    /// Index der obersten Annotation unter `point`, sonst nil.
    public static func hitTest(_ point: CGPoint, in annotations: [Annotation], counterRadius: CGFloat, textSize: TextMeasurer) -> Int? {
        for (index, annotation) in annotations.enumerated().reversed() where hits(point, annotation, counterRadius: counterRadius, textSize: textSize) {
            return index
        }
        return nil
    }

    static func hits(_ p: CGPoint, _ annotation: Annotation, counterRadius: CGFloat, textSize: TextMeasurer) -> Bool {
        switch annotation {
        case .arrow(let a, let b, let style), .line(let a, let b, let style):
            return distance(from: p, toSegment: a, b) <= max(8, style.lineWidth + 4)
        case .freehand(let points, let style):
            guard points.count > 1 else { return false }
            let tolerance = max(8, style.lineWidth + 4)
            for i in 1..<points.count where distance(from: p, toSegment: points[i - 1], points[i]) <= tolerance { return true }
            return false
        case .spotlight(let r):
            // Nur der Rand: Klicks ins Innere sollen die Markierungen darin treffen.
            let s = r.standardized
            return s.insetBy(dx: -6, dy: -6).contains(p) && !s.insetBy(dx: 6, dy: 6).contains(p)
        case .text, .stamp:
            guard let frame = localFrame(of: annotation, textSize: textSize) else { return false }
            let local = rotate(p, around: frame.center, by: -(rotation(of: annotation) ?? 0))
            return frame.rect.insetBy(dx: -6, dy: -6).contains(local)
        case .rect, .blur, .filledRect, .highlight:
            return boundingBox(of: annotation, counterRadius: counterRadius, textSize: textSize).insetBy(dx: -6, dy: -6).contains(p)
        case .counter(let center, _, _):
            return hypot(p.x - center.x, p.y - center.y) <= counterRadius + 4
        }
    }

    public static func translate(_ annotation: Annotation, by d: CGSize) -> Annotation {
        func mv(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x + d.width, y: p.y + d.height) }
        switch annotation {
        case .arrow(let a, let b, let s): return .arrow(from: mv(a), to: mv(b), style: s)
        case .line(let a, let b, let s): return .line(from: mv(a), to: mv(b), style: s)
        case .rect(let r, let s): return .rect(r.offsetBy(dx: d.width, dy: d.height), style: s)
        case .blur(let r): return .blur(r.offsetBy(dx: d.width, dy: d.height))
        case .freehand(let pts, let s): return .freehand(points: pts.map(mv), style: s)
        case .text(let o, let str, let c, let f, let rot): return .text(origin: mv(o), string: str, color: c, fontSize: f, rotation: rot)
        case .counter(let c, let n, let col): return .counter(center: mv(c), number: n, color: col)
        case .filledRect(let r, let col): return .filledRect(r.offsetBy(dx: d.width, dy: d.height), color: col)
        case .highlight(let r, let col): return .highlight(r.offsetBy(dx: d.width, dy: d.height), color: col)
        case .stamp(let c, let t, let col, let rot): return .stamp(center: mv(c), text: t, color: col, rotation: rot)
        case .spotlight(let r): return .spotlight(r.offsetBy(dx: d.width, dy: d.height))
        }
    }

    // MARK: Drehen (Text und Stempel)

    /// Drehwinkel in Grad, nil für Typen ohne Drehung.
    public static func rotation(of annotation: Annotation) -> CGFloat? {
        switch annotation {
        case .text(_, _, _, _, let r), .stamp(_, _, _, let r): return r
        default: return nil
        }
    }

    public static func isRotatable(_ annotation: Annotation) -> Bool { rotation(of: annotation) != nil }

    /// Gleiche Annotation mit neuem Winkel (normalisiert auf −180…180).
    public static func withRotation(_ annotation: Annotation, _ degrees: CGFloat) -> Annotation {
        let r = normalized(degrees)
        switch annotation {
        case .text(let o, let s, let c, let f, _): return .text(origin: o, string: s, color: c, fontSize: f, rotation: r)
        case .stamp(let c, let t, let col, _): return .stamp(center: c, text: t, color: col, rotation: r)
        default: return annotation
        }
    }

    /// Ungedrehter Rahmen und Drehmittelpunkt.
    public static func localFrame(of annotation: Annotation, textSize: TextMeasurer) -> (rect: CGRect, center: CGPoint)? {
        switch annotation {
        case .text(let origin, let string, _, let fontSize, _):
            let r = CGRect(origin: origin, size: textSize(string, fontSize))
            return (r, CGPoint(x: r.midX, y: r.midY))
        case .stamp(let center, let text, _, _):
            return (StampMetrics.frame(center: center, textSize: textSize(text, StampMetrics.fontSize)), center)
        default:
            return nil
        }
    }

    /// Die vier Ecken des gedrehten Rahmens (oben links, oben rechts, unten rechts, unten links).
    public static func outline(of annotation: Annotation, textSize: TextMeasurer) -> [CGPoint]? {
        guard let frame = localFrame(of: annotation, textSize: textSize), let angle = rotation(of: annotation) else { return nil }
        let r = frame.rect
        return [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)]
            .map { rotate($0, around: frame.center, by: angle) }
    }

    /// Winkel, unter dem der Drehgriff zum Punkt `p` zeigt. 0° = Griff genau über der Mitte.
    /// `step`: auf Vielfache einrasten (z. B. 15 mit Shift). Ohne `step` rastet der Winkel nur nahe 0/90/180/270 ein.
    public static func angle(from center: CGPoint, to p: CGPoint, step: CGFloat? = nil) -> CGFloat {
        let dx = p.x - center.x, dy = p.y - center.y
        guard hypot(dx, dy) > 0.5 else { return 0 }
        var degrees = atan2(dx, -dy) * 180 / .pi
        if let step, step > 0 {
            degrees = (degrees / step).rounded() * step
        } else {
            let nearest = (degrees / 90).rounded() * 90
            if abs(degrees - nearest) <= 4 { degrees = nearest }
        }
        return normalized(degrees)
    }

    public static func normalized(_ degrees: CGFloat) -> CGFloat {
        var d = degrees.truncatingRemainder(dividingBy: 360)
        if d > 180 { d -= 360 }
        if d <= -180 { d += 360 }
        return abs(d) < 1e-9 ? 0 : d
    }

    public static func rotate(_ p: CGPoint, around c: CGPoint, by degrees: CGFloat) -> CGPoint {
        let a = degrees * .pi / 180
        let x = p.x - c.x, y = p.y - c.y
        return CGPoint(x: c.x + x * cos(a) - y * sin(a), y: c.y + x * sin(a) + y * cos(a))
    }

    // MARK: Griffe

    public enum Handle: CaseIterable, Equatable {
        case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left, start, end, rotate
    }

    /// Griffpositionen: 8 für Rechteck-Typen, 2 für Pfeil/Linie, der Drehgriff für Text und Stempel
    /// (nur mit `textSize`, weil seine Lage von der Textgröße abhängt), sonst keine.
    public static func handles(for annotation: Annotation, textSize: TextMeasurer? = nil) -> [(handle: Handle, point: CGPoint)] {
        switch annotation {
        case .rect(let r, _), .blur(let r), .filledRect(let r, _), .highlight(let r, _), .spotlight(let r):
            let s = r.standardized
            return [(.topLeft, CGPoint(x: s.minX, y: s.minY)), (.top, CGPoint(x: s.midX, y: s.minY)), (.topRight, CGPoint(x: s.maxX, y: s.minY)),
                    (.right, CGPoint(x: s.maxX, y: s.midY)), (.bottomRight, CGPoint(x: s.maxX, y: s.maxY)), (.bottom, CGPoint(x: s.midX, y: s.maxY)),
                    (.bottomLeft, CGPoint(x: s.minX, y: s.maxY)), (.left, CGPoint(x: s.minX, y: s.midY))]
        case .arrow(let a, let b, _), .line(let a, let b, _):
            return [(.start, a), (.end, b)]
        case .text, .stamp:
            guard let textSize, let frame = localFrame(of: annotation, textSize: textSize), let angle = rotation(of: annotation) else { return [] }
            let top = CGPoint(x: frame.center.x, y: frame.rect.minY - rotateHandleDistance)
            return [(.rotate, rotate(top, around: frame.center, by: angle))]
        default:
            return []
        }
    }

    /// Griff unter dem Punkt (Toleranz in Punkten), sonst nil.
    public static func handleHit(_ p: CGPoint, for annotation: Annotation, tolerance: CGFloat, textSize: TextMeasurer? = nil) -> Handle? {
        handles(for: annotation, textSize: textSize).first { hypot(p.x - $0.point.x, p.y - $0.point.y) <= tolerance }?.handle
    }

    /// Griff ziehen. Für `.rotate` wird der Winkel aus der Lage des Punkts zur Mitte bestimmt (`step` siehe `angle`).
    public static func resize(_ annotation: Annotation, handle: Handle, to p: CGPoint, textSize: TextMeasurer? = nil, step: CGFloat? = nil) -> Annotation {
        if handle == .rotate {
            guard let textSize, let frame = localFrame(of: annotation, textSize: textSize) else { return annotation }
            return withRotation(annotation, angle(from: frame.center, to: p, step: step))
        }
        func newRect(_ r: CGRect) -> CGRect {
            let s = r.standardized
            var minX = s.minX, minY = s.minY, maxX = s.maxX, maxY = s.maxY
            switch handle {
            case .topLeft: minX = p.x; minY = p.y
            case .top: minY = p.y
            case .topRight: maxX = p.x; minY = p.y
            case .right: maxX = p.x
            case .bottomRight: maxX = p.x; maxY = p.y
            case .bottom: maxY = p.y
            case .bottomLeft: minX = p.x; maxY = p.y
            case .left: minX = p.x
            case .start, .end, .rotate: break
            }
            return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY).standardized
        }
        switch annotation {
        case .rect(let r, let s): return .rect(newRect(r), style: s)
        case .blur(let r): return .blur(newRect(r))
        case .filledRect(let r, let c): return .filledRect(newRect(r), color: c)
        case .highlight(let r, let c): return .highlight(newRect(r), color: c)
        case .spotlight(let r): return .spotlight(newRect(r))
        case .arrow(let a, let b, let s): return handle == .start ? .arrow(from: p, to: b, style: s) : (handle == .end ? .arrow(from: a, to: p, style: s) : annotation)
        case .line(let a, let b, let s): return handle == .start ? .line(from: p, to: b, style: s) : (handle == .end ? .line(from: a, to: p, style: s) : annotation)
        default: return annotation
        }
    }


    public static func distance(from p: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        if lengthSquared == 0 { return hypot(p.x - a.x, p.y - a.y) }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared))
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }

    private static func rect(from a: CGPoint, to b: CGPoint) -> CGRect {
        CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
    }

    private static func box(around points: [CGPoint]) -> CGRect {
        let xs = points.map(\.x), ys = points.map(\.y)
        guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { return .zero }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}
