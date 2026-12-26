import XCTest
@testable import HasiShotCore

final class AnnotationStoreTests: XCTestCase {
    private let style = AnnotationStyle(color: .red, lineWidth: 4)

    func testAddThenUndoThenRedo() {
        let store = AnnotationStore()
        let a = Annotation.rect(CGRect(x: 0, y: 0, width: 10, height: 10), style: style)
        store.add(a)
        XCTAssertEqual(store.annotations, [a])
        XCTAssertTrue(store.canUndo)
        XCTAssertFalse(store.canRedo)
        store.undo()
        XCTAssertEqual(store.annotations, [])
        XCTAssertTrue(store.canRedo)
        store.redo()
        XCTAssertEqual(store.annotations, [a])
    }

    func testAddClearsRedoStack() {
        let store = AnnotationStore()
        store.add(.blur(.zero))
        store.undo()
        XCTAssertTrue(store.canRedo)
        store.add(.blur(CGRect(x: 1, y: 1, width: 1, height: 1)))
        XCTAssertFalse(store.canRedo)
    }

    func testCounterIncrementsAndUndoDecrements() {
        let store = AnnotationStore()
        XCTAssertEqual(store.nextCounter, 1)
        store.add(.counter(center: .zero, number: store.nextCounter, color: .red))
        XCTAssertEqual(store.nextCounter, 2)
        store.add(.rect(.zero, style: style))
        XCTAssertEqual(store.nextCounter, 2)
        store.undo()
        store.undo()
        XCTAssertEqual(store.nextCounter, 1)
        store.redo()
        XCTAssertEqual(store.nextCounter, 2)
    }

    func testUndoRedoOnEmptyIsNoop() {
        let store = AnnotationStore()
        store.undo()
        store.redo()
        XCTAssertEqual(store.annotations, [])
    }
}

final class AnnotationStoreEditingTests: XCTestCase {
    private let style = AnnotationStyle(color: .red, lineWidth: 4)
    private func rect(_ x: CGFloat) -> Annotation { .rect(CGRect(x: x, y: 0, width: 10, height: 10), style: style) }

    func testRemoveIsUndoable() {
        let store = AnnotationStore(annotations: [rect(0), rect(1), rect(2)])
        XCTAssertFalse(store.canUndo)
        store.remove(at: 1)
        XCTAssertEqual(store.annotations, [rect(0), rect(2)])
        store.undo()
        XCTAssertEqual(store.annotations, [rect(0), rect(1), rect(2)])
        store.redo()
        XCTAssertEqual(store.annotations, [rect(0), rect(2)])
    }

    func testReplaceIsUndoable() {
        let store = AnnotationStore(annotations: [rect(0)])
        store.replace(at: 0, with: rect(5))
        XCTAssertEqual(store.annotations, [rect(5)])
        store.undo()
        XCTAssertEqual(store.annotations, [rect(0)])
        store.redo()
        XCTAssertEqual(store.annotations, [rect(5)])
    }

    func testReplaceWithSameValueIsNoop() {
        let store = AnnotationStore(annotations: [rect(0)])
        store.replace(at: 0, with: rect(0))
        XCTAssertFalse(store.canUndo)
    }

    func testCounterFollowsHighestNumberAfterDelete() {
        let store = AnnotationStore()
        store.add(.counter(center: .zero, number: 1, color: .red))
        store.add(.counter(center: .zero, number: 2, color: .red))
        store.add(.counter(center: .zero, number: 3, color: .red))
        store.remove(at: 1)
        XCTAssertEqual(store.nextCounter, 4)
        store.remove(at: 1)
        XCTAssertEqual(store.nextCounter, 2)
        store.undo()
        XCTAssertEqual(store.nextCounter, 4)
    }
}

final class AnnotationGeometryTests: XCTestCase {
    private let style = AnnotationStyle(color: .red, lineWidth: 4)
    private let measure: AnnotationGeometry.TextMeasurer = { s, f in CGSize(width: CGFloat(s.count) * f * 0.6, height: f * 1.2) }

    func testHitTestPicksTopmostAndTolerance() {
        let annotations: [Annotation] = [
            .rect(CGRect(x: 0, y: 0, width: 100, height: 100), style: style),
            .line(from: CGPoint(x: 0, y: 50), to: CGPoint(x: 100, y: 50), style: style),
        ]
        XCTAssertEqual(AnnotationGeometry.hitTest(CGPoint(x: 50, y: 53), in: annotations, counterRadius: 12, textSize: measure), 1)
        XCTAssertEqual(AnnotationGeometry.hitTest(CGPoint(x: 50, y: 80), in: annotations, counterRadius: 12, textSize: measure), 0)
        XCTAssertNil(AnnotationGeometry.hitTest(CGPoint(x: 150, y: 150), in: annotations, counterRadius: 12, textSize: measure))
    }

    func testCounterAndTextHits() {
        let annotations: [Annotation] = [
            .counter(center: CGPoint(x: 20, y: 20), number: 1, color: .red),
            .text(origin: CGPoint(x: 100, y: 100), string: "Hallo", color: .red, fontSize: 18),
        ]
        XCTAssertEqual(AnnotationGeometry.hitTest(CGPoint(x: 30, y: 20), in: annotations, counterRadius: 12, textSize: measure), 0)
        XCTAssertNil(AnnotationGeometry.hitTest(CGPoint(x: 40, y: 20), in: annotations, counterRadius: 12, textSize: measure))
        XCTAssertEqual(AnnotationGeometry.hitTest(CGPoint(x: 120, y: 110), in: annotations, counterRadius: 12, textSize: measure), 1)
    }

    func testStampBoxHitAndTranslate() {
        let stamp = Annotation.stamp(center: CGPoint(x: 200, y: 100), text: "ERLEDIGT", color: .red)
        let box = AnnotationGeometry.boundingBox(of: stamp, counterRadius: 12, textSize: measure)
        // Textbreite 8·20·0.6 = 96 + 28 Rand = 124 breit, 24+12 = 36 hoch; gedreht etwas größer, um den Mittelpunkt zentriert.
        XCTAssertEqual(box.midX, 200, accuracy: 0.001); XCTAssertEqual(box.midY, 100, accuracy: 0.001)
        XCTAssertGreaterThan(box.width, 124); XCTAssertLessThan(box.width, 135)
        XCTAssertGreaterThan(box.height, 36); XCTAssertLessThan(box.height, 56)
        XCTAssertEqual(AnnotationGeometry.hitTest(CGPoint(x: 200, y: 100), in: [stamp], counterRadius: 12, textSize: measure), 0)
        XCTAssertNil(AnnotationGeometry.hitTest(CGPoint(x: 300, y: 100), in: [stamp], counterRadius: 12, textSize: measure))
        XCTAssertTrue(AnnotationGeometry.handles(for: stamp).isEmpty)
        XCTAssertEqual(AnnotationGeometry.translate(stamp, by: CGSize(width: 10, height: -5)), .stamp(center: CGPoint(x: 210, y: 95), text: "ERLEDIGT", color: .red))
    }

    func testTranslateMovesEveryPoint() {
        let moved = AnnotationGeometry.translate(.arrow(from: .zero, to: CGPoint(x: 10, y: 10), style: style), by: CGSize(width: 5, height: -5))
        XCTAssertEqual(moved, .arrow(from: CGPoint(x: 5, y: -5), to: CGPoint(x: 15, y: 5), style: style))
        let free = AnnotationGeometry.translate(.freehand(points: [.zero, CGPoint(x: 1, y: 1)], style: style), by: CGSize(width: 1, height: 1))
        XCTAssertEqual(free, .freehand(points: [CGPoint(x: 1, y: 1), CGPoint(x: 2, y: 2)], style: style))
    }

    func testSegmentDistance() {
        XCTAssertEqual(AnnotationGeometry.distance(from: CGPoint(x: 5, y: 3), toSegment: .zero, CGPoint(x: 10, y: 0)), 3, accuracy: 0.001)
        XCTAssertEqual(AnnotationGeometry.distance(from: CGPoint(x: -3, y: 4), toSegment: .zero, CGPoint(x: 10, y: 0)), 5, accuracy: 0.001)
    }
}

final class HandleAndNewTypeTests: XCTestCase {
    private let style = AnnotationStyle(color: .red, lineWidth: 4)
    private let measure: AnnotationGeometry.TextMeasurer = { s, f in CGSize(width: CGFloat(s.count) * f * 0.6, height: f * 1.2) }

    func testHandlesCount() {
        XCTAssertEqual(AnnotationGeometry.handles(for: .rect(CGRect(x: 0, y: 0, width: 10, height: 10), style: style)).count, 8)
        XCTAssertEqual(AnnotationGeometry.handles(for: .filledRect(CGRect(x: 0, y: 0, width: 10, height: 10), color: .red)).count, 8)
        XCTAssertEqual(AnnotationGeometry.handles(for: .arrow(from: .zero, to: CGPoint(x: 5, y: 5), style: style)).count, 2)
        XCTAssertEqual(AnnotationGeometry.handles(for: .counter(center: .zero, number: 1, color: .red)).count, 0)
    }

    func testResizeRectBottomRightAndTopEdge() {
        let r = Annotation.rect(CGRect(x: 10, y: 10, width: 20, height: 20), style: style)
        XCTAssertEqual(AnnotationGeometry.resize(r, handle: .bottomRight, to: CGPoint(x: 50, y: 40)), .rect(CGRect(x: 10, y: 10, width: 40, height: 30), style: style))
        XCTAssertEqual(AnnotationGeometry.resize(r, handle: .top, to: CGPoint(x: 99, y: 0)), .rect(CGRect(x: 10, y: 0, width: 20, height: 30), style: style))
        // Über die gegenüberliegende Kante hinaus → normalisiert
        XCTAssertEqual(AnnotationGeometry.resize(r, handle: .left, to: CGPoint(x: 40, y: 0)), .rect(CGRect(x: 30, y: 10, width: 10, height: 20), style: style))
    }

    func testResizeLineEnds() {
        let l = Annotation.line(from: .zero, to: CGPoint(x: 10, y: 0), style: style)
        XCTAssertEqual(AnnotationGeometry.resize(l, handle: .end, to: CGPoint(x: 20, y: 5)), .line(from: .zero, to: CGPoint(x: 20, y: 5), style: style))
        XCTAssertEqual(AnnotationGeometry.handleHit(CGPoint(x: 11, y: 1), for: l, tolerance: 6), .end)
        XCTAssertNil(AnnotationGeometry.handleHit(CGPoint(x: 5, y: 0), for: l, tolerance: 4))
    }

    func testHighlightAndFilledRectHitsAndTranslate() {
        let h = Annotation.highlight(CGRect(x: 0, y: 40, width: 100, height: 20), color: .yellow)
        let f = Annotation.filledRect(CGRect(x: 200, y: 200, width: 50, height: 50), color: .black)
        XCTAssertEqual(AnnotationGeometry.hitTest(CGPoint(x: 50, y: 58), in: [h, f], counterRadius: 12, textSize: measure), 0)
        XCTAssertNil(AnnotationGeometry.hitTest(CGPoint(x: 50, y: 70), in: [h, f], counterRadius: 12, textSize: measure))
        XCTAssertEqual(AnnotationGeometry.hitTest(CGPoint(x: 225, y: 225), in: [h, f], counterRadius: 12, textSize: measure), 1)
        XCTAssertEqual(AnnotationGeometry.translate(f, by: CGSize(width: 1, height: 2)), .filledRect(CGRect(x: 201, y: 202, width: 50, height: 50), color: .black))
        // Marker ist ein Rechteck: 8 Griffe, Größe änderbar, verschiebbar.
        XCTAssertEqual(AnnotationGeometry.handles(for: h).count, 8)
        XCTAssertEqual(AnnotationGeometry.resize(h, handle: .bottomRight, to: CGPoint(x: 150, y: 70)), .highlight(CGRect(x: 0, y: 40, width: 150, height: 30), color: .yellow))
        XCTAssertEqual(AnnotationGeometry.translate(h, by: CGSize(width: 5, height: 5)), .highlight(CGRect(x: 5, y: 45, width: 100, height: 20), color: .yellow))
    }

    func testFilledRectAndWatermarkRender() {
        let base = TestImages.make(200, 100) { _, _ in (255, 255, 255) }
        let image = AnnotationRenderer.render(base: base, annotations: [.filledRect(CGRect(x: 10, y: 10, width: 30, height: 30), color: .black)], scale: 1, watermark: "Hasi")
        let rep = TestImages.rep(image)
        let inside = TestImages.rgb(rep, 25, 25)
        XCTAssertLessThan(inside.0, 0.1)
        let corner = TestImages.rgb(rep, 155, 78) // im Wasserzeichen-Balken (Polster links)
        XCTAssertLessThan(corner.0, 0.9, "Wasserzeichen-Balken muss abdunkeln")
        let untouched = TestImages.rgb(rep, 100, 20)
        XCTAssertGreaterThan(untouched.0, 0.95)
    }
}
