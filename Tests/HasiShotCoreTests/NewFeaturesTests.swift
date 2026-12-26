import XCTest
@testable import HasiShotCore

/// Drehen von Text/Stempel, Fokus, Sammel-Undo, Text scannen (Auswahl, Schwärzen), Verlauf.
final class NewFeaturesTests: XCTestCase {
    /// Feste Textmaße: 10 pt je Zeichen, Höhe = Schriftgröße.
    private let measure: AnnotationGeometry.TextMeasurer = { s, f in CGSize(width: CGFloat(s.count) * 10, height: f) }

    // MARK: Drehen

    func testAngleFromHandleDirection() {
        let c = CGPoint(x: 100, y: 100)
        XCTAssertEqual(AnnotationGeometry.angle(from: c, to: CGPoint(x: 100, y: 50)), 0, accuracy: 1e-9)
        XCTAssertEqual(AnnotationGeometry.angle(from: c, to: CGPoint(x: 150, y: 100)), 90, accuracy: 1e-9)
        XCTAssertEqual(AnnotationGeometry.angle(from: c, to: CGPoint(x: 100, y: 150)), 180, accuracy: 1e-9)
        XCTAssertEqual(AnnotationGeometry.angle(from: c, to: CGPoint(x: 50, y: 100)), -90, accuracy: 1e-9)
    }

    func testAngleSnapsNearRightAnglesAndToSteps() {
        let c = CGPoint.zero
        // 3° neben senkrecht rastet ein, 10° nicht.
        let p3 = CGPoint(x: sin(3 * .pi / 180) * 50, y: -cos(3 * .pi / 180) * 50)
        XCTAssertEqual(AnnotationGeometry.angle(from: c, to: p3), 0, accuracy: 1e-9)
        let p10 = CGPoint(x: sin(10 * .pi / 180) * 50, y: -cos(10 * .pi / 180) * 50)
        XCTAssertEqual(AnnotationGeometry.angle(from: c, to: p10), 10, accuracy: 1e-6)
        let p37 = CGPoint(x: sin(37 * .pi / 180) * 50, y: -cos(37 * .pi / 180) * 50)
        XCTAssertEqual(AnnotationGeometry.angle(from: c, to: p37, step: 15), 30, accuracy: 1e-9)
    }

    func testNormalizedAngles() {
        XCTAssertEqual(AnnotationGeometry.normalized(370), 10, accuracy: 1e-9)
        XCTAssertEqual(AnnotationGeometry.normalized(-190), 170, accuracy: 1e-9)
        XCTAssertEqual(AnnotationGeometry.normalized(180), 180, accuracy: 1e-9)
        XCTAssertEqual(AnnotationGeometry.normalized(-180), 180, accuracy: 1e-9)
    }

    func testRotatedTextHitTestUsesRotatedFrame() {
        // Text 100×20 bei (0,0), Mitte (50,10). 90° gedreht steht er senkrecht: x 40…60, y −40…60.
        let text = Annotation.text(origin: .zero, string: String(repeating: "x", count: 10), color: .red, fontSize: 20, rotation: 90)
        XCTAssertTrue(AnnotationGeometry.hits(CGPoint(x: 50, y: 55), text, counterRadius: 12, textSize: measure))
        XCTAssertFalse(AnnotationGeometry.hits(CGPoint(x: 95, y: 10), text, counterRadius: 12, textSize: measure))
        let box = AnnotationGeometry.boundingBox(of: text, counterRadius: 12, textSize: measure)
        XCTAssertEqual(box.width, 20, accuracy: 1e-6)
        XCTAssertEqual(box.height, 100, accuracy: 1e-6)
        XCTAssertEqual(box.midX, 50, accuracy: 1e-6)
        XCTAssertEqual(box.midY, 10, accuracy: 1e-6)
    }

    func testRotateHandleSitsAboveAndRotatesWithAnnotation() {
        let text = Annotation.text(origin: .zero, string: "xxxxxxxxxx", color: .red, fontSize: 20)
        XCTAssertTrue(AnnotationGeometry.handles(for: text).isEmpty, "ohne Textmaß kein Drehgriff")
        let h = AnnotationGeometry.handles(for: text, textSize: measure)
        XCTAssertEqual(h.count, 1)
        XCTAssertEqual(h[0].handle, .rotate)
        XCTAssertEqual(h[0].point.x, 50, accuracy: 1e-6)
        XCTAssertEqual(h[0].point.y, -AnnotationGeometry.rotateHandleDistance, accuracy: 1e-6)

        // Griff nach rechts ziehen → 90°.
        let rotated = AnnotationGeometry.resize(text, handle: .rotate, to: CGPoint(x: 200, y: 10), textSize: measure)
        XCTAssertEqual(AnnotationGeometry.rotation(of: rotated)!, 90, accuracy: 1e-9)
        let moved = AnnotationGeometry.handles(for: rotated, textSize: measure)[0].point
        XCTAssertEqual(moved.x, 50 + 10 + AnnotationGeometry.rotateHandleDistance, accuracy: 1e-6)
        XCTAssertEqual(moved.y, 10, accuracy: 1e-6)
        XCTAssertEqual(AnnotationGeometry.handleHit(moved, for: rotated, tolerance: 4, textSize: measure), .rotate)
    }

    func testStampKeepsRotationWhenMoved() {
        let stamp = Annotation.stamp(center: CGPoint(x: 10, y: 10), text: "OK", color: .red, rotation: 30)
        let moved = AnnotationGeometry.translate(stamp, by: CGSize(width: 5, height: 5))
        XCTAssertEqual(moved, .stamp(center: CGPoint(x: 15, y: 15), text: "OK", color: .red, rotation: 30))
        XCTAssertEqual(AnnotationGeometry.rotation(of: Annotation.stamp(center: .zero, text: "A", color: .red))!, StampMetrics.angleDegrees)
        XCTAssertNil(AnnotationGeometry.rotation(of: .blur(.zero)))
    }

    // MARK: Fokus

    func testSpotlightHitsOnlyNearBorderAndResizes() {
        let s = Annotation.spotlight(CGRect(x: 0, y: 0, width: 100, height: 100))
        XCTAssertTrue(AnnotationGeometry.hits(CGPoint(x: 2, y: 50), s, counterRadius: 12, textSize: measure))
        XCTAssertFalse(AnnotationGeometry.hits(CGPoint(x: 50, y: 50), s, counterRadius: 12, textSize: measure))
        XCTAssertEqual(AnnotationGeometry.handles(for: s).count, 8)
        XCTAssertEqual(AnnotationGeometry.resize(s, handle: .right, to: CGPoint(x: 150, y: 0)), .spotlight(CGRect(x: 0, y: 0, width: 150, height: 100)))
    }

    // MARK: Sammel-Undo

    func testAddAllIsOneUndoStep() {
        let store = AnnotationStore()
        store.add(.blur(.zero))
        store.addAll([.filledRect(CGRect(x: 1, y: 1, width: 2, height: 2), color: .black), .filledRect(CGRect(x: 5, y: 5, width: 2, height: 2), color: .black)])
        XCTAssertEqual(store.annotations.count, 3)
        store.undo()
        XCTAssertEqual(store.annotations, [.blur(.zero)])
        store.redo()
        XCTAssertEqual(store.annotations.count, 3)
        store.addAll([])
        store.undo()
        XCTAssertEqual(store.annotations, [.blur(.zero)], "leere Liste legt keinen Undo-Schritt an")
    }

    // MARK: Text scannen

    private func sample() -> OcrResult {
        func words(_ y: CGFloat, _ texts: [String]) -> OcrLine {
            var x: CGFloat = 10
            return OcrLine(words: texts.map { t in
                defer { x += CGFloat(t.count) * 8 + 6 }
                return OcrWord(text: t, box: CGRect(x: x, y: y, width: CGFloat(t.count) * 8, height: 14))
            })
        }
        // Absichtlich ungeordnet: die zweite Zeile kommt zuerst.
        return OcrResult(lines: [
            words(40, ["Tel.", "07042/16391", "oder", "0171", "3920000"]),
            words(10, ["Kontakt:", "info@hasi-elektronic.de"]),
            words(70, ["IBAN", "DE89", "3704", "0044", "0532", "0130", "00"]),
            words(100, ["Termin", "24.11.2026", "Rechnung", "12345678"]),
        ])
    }

    func testLinesAreInReadingOrder() {
        let r = sample()
        XCTAssertEqual(r.lines.first?.text, "Kontakt: info@hasi-elektronic.de")
        XCTAssertTrue(r.allText.hasPrefix("Kontakt: info@hasi-elektronic.de\nTel. 07042/16391"))
    }

    func testSelectionByRectangleAndText() {
        let r = sample()
        // Rechteck über die ersten beiden Wörter der Telefonzeile (y 40…54).
        let sel = r.words(in: CGRect(x: 0, y: 42, width: 60, height: 4))
        XCTAssertEqual(r.text(of: sel), "Tel. 07042/16391")
        let two = r.words(in: CGRect(x: 0, y: 12, width: 30, height: 34))
        XCTAssertEqual(r.text(of: two), "Kontakt:\nTel.")
        XCTAssertEqual(r.word(at: CGPoint(x: 12, y: 45)), WordRef(line: 1, word: 0))
        XCTAssertNil(r.word(at: CGPoint(x: 900, y: 45)))
        XCTAssertEqual(r.text(of: r.line(of: WordRef(line: 0, word: 1))), "Kontakt: info@hasi-elektronic.de")
    }

    func testRedactionFindsEmailPhoneIbanButNotDatesOrPlainNumbers() {
        let r = sample()
        XCTAssertEqual(r.text(of: r.sensitiveWords([.email])), "info@hasi-elektronic.de")
        XCTAssertEqual(r.text(of: r.sensitiveWords([.phone])), "07042/16391 0171 3920000")
        XCTAssertEqual(r.text(of: r.sensitiveWords([.iban])), "DE89 3704 0044 0532 0130 00")
        let all = r.text(of: r.sensitiveWords(Set(RedactionKind.allCases)))
        XCTAssertFalse(all.contains("24.11.2026"), "Datum ist keine Telefonnummer")
        XCTAssertFalse(all.contains("12345678"), "Zahl ohne 0/+ vorn ist keine Telefonnummer")
    }

    func testPhoneFormats() {
        for ok in ["+49 7042 16391", "0049 7042 16391", "(07042) 16391", "0171-3920000", "07042/16391"] {
            XCTAssertFalse(OcrResult.matches(in: "Ruf an: \(ok) bitte", kinds: [.phone]).isEmpty, ok)
        }
        for no in ["12.03.2026", "Preis 0,99", "PLZ 71665", "v1.10.1"] {
            XCTAssertTrue(OcrResult.matches(in: no, kinds: [.phone]).isEmpty, no)
        }
    }

    func testRedactionBoxesMergeNeighbours() {
        let r = sample()
        let boxes = r.redactionBoxes(for: r.sensitiveWords([.phone]), padding: 0)
        XCTAssertEqual(boxes.count, 2, "07042/16391 | oder | 0171 3920000 → zwei Balken")
        let second = boxes[1]
        let wMobilePrefix = r.word(WordRef(line: 1, word: 3))!.box, wMobileNumber = r.word(WordRef(line: 1, word: 4))!.box
        XCTAssertEqual(second, wMobilePrefix.union(wMobileNumber))
    }

    // MARK: Verlauf

    func testHistoryKeepsNewestFirstWithLimitAndReplacesSame() {
        var h = CaptureHistory<(id: Int, note: String)>(limit: 3)
        for i in 1...4 { h.push((i, "v1")) }
        XCTAssertEqual(h.items.map(\.id), [4, 3, 2])
        h.push((3, "v2"), sameAs: { $0.id == 3 })
        XCTAssertEqual(h.items.map(\.id), [3, 4, 2])
        XCTAssertEqual(h.latest?.note, "v2")
    }
}
