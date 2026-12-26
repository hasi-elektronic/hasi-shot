import XCTest
@testable import HasiShotCore

final class AnnotationRendererTests: XCTestCase {
    func testRectStrokesBorderAndLeavesInsideUntouched() {
        let base = TestImages.make(100, 100) { _, _ in (255, 255, 255) }
        let style = AnnotationStyle(color: NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1), lineWidth: 4)
        let image = AnnotationRenderer.render(base: base, annotations: [.rect(CGRect(x: 20, y: 20, width: 40, height: 40), style: style)], scale: 1)
        let rep = TestImages.rep(image)
        let border = TestImages.rgb(rep, 20, 40)
        XCTAssertGreaterThan(border.0, 0.8); XCTAssertLessThan(border.1, 0.2)
        let inside = TestImages.rgb(rep, 40, 40)
        XCTAssertGreaterThan(inside.1, 0.95)
    }

    func testBlurPixelatesRegionOnly() {
        let base = TestImages.make(100, 100) { x, y in (UInt8(x * 2), UInt8(y * 2), 0) }
        let image = AnnotationRenderer.render(base: base, annotations: [.blur(CGRect(x: 0, y: 0, width: 48, height: 48))], scale: 1)
        let rep = TestImages.rep(image)
        let a = TestImages.rgb(rep, 1, 1), b = TestImages.rgb(rep, 10, 10)
        XCTAssertEqual(a.0, b.0, accuracy: 0.03, "Block muss einheitlich sein")
        XCTAssertEqual(a.1, b.1, accuracy: 0.03)
        let outside = TestImages.rgb(rep, 75, 75)
        XCTAssertEqual(outside.0, 150.0 / 255.0, accuracy: 0.03)
        XCTAssertEqual(outside.1, 150.0 / 255.0, accuracy: 0.03)
    }

    func testRetinaKeepsPixelSizeAndHalvesPointSize() {
        let base = TestImages.make(200, 120) { _, _ in (0, 0, 255) }
        let image = AnnotationRenderer.render(base: base, annotations: [], scale: 2)
        let rep = TestImages.rep(image)
        XCTAssertEqual(rep.pixelsWide, 200); XCTAssertEqual(rep.pixelsHigh, 120)
        XCTAssertEqual(image.size.width, 100); XCTAssertEqual(image.size.height, 60)
    }

    func testCounterAndTextDrawSomething() {
        let base = TestImages.make(100, 100) { _, _ in (255, 255, 255) }
        let red = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
        let image = AnnotationRenderer.render(base: base, annotations: [
            .counter(center: CGPoint(x: 50, y: 50), number: 3, color: red),
            .text(origin: CGPoint(x: 5, y: 70), string: "Hallo", color: red, fontSize: 18),
        ], scale: 1)
        let rep = TestImages.rep(image)
        let edge = TestImages.rgb(rep, 41, 50)
        XCTAssertLessThan(edge.1, 0.5, "Kreisrand muss rot sein")
        var touched = false
        for x in 5..<60 { for y in 70..<95 where !touched { let p = TestImages.rgb(rep, x, y); if p.1 < 0.5 { touched = true } } }
        XCTAssertTrue(touched, "Text muss Pixel färben")
    }

    func testStampDrawsFrameAroundCenter() {
        let base = TestImages.make(300, 200) { _, _ in (255, 255, 255) }
        let green = NSColor(srgbRed: 0, green: 0.6, blue: 0, alpha: 1)
        let image = AnnotationRenderer.render(base: base, annotations: [
            .stamp(center: CGPoint(x: 150, y: 100), text: "ERLEDIGT", color: green),
        ], scale: 1)
        let rep = TestImages.rep(image)
        let size = NSAttributedString(string: "ERLEDIGT", attributes: [.font: AnnotationDrawing.stampFont(), .kern: 1.5]).size()
        let box = StampMetrics.boundingBox(center: CGPoint(x: 150, y: 100), textSize: size)
        // Innerhalb der Box muss etwas Grünes stehen (Rahmen oder Schrift), außerhalb bleibt es weiß.
        var inside = false
        for x in Int(box.minX)..<Int(box.maxX) { for y in Int(box.minY)..<Int(box.maxY) where !inside { let p = TestImages.rgb(rep, x, y); if p.0 < 0.7 && p.1 > p.0 { inside = true } } }
        XCTAssertTrue(inside, "Stempel muss innerhalb seiner Box zeichnen")
        let far = TestImages.rgb(rep, 5, 5)
        XCTAssertGreaterThan(far.0, 0.95); XCTAssertGreaterThan(far.2, 0.95)
    }
}
