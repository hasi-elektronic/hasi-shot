import XCTest
import PDFKit
@testable import HasiShotCore

final class GuideTests: XCTestCase {
    private func jpeg(_ w: Int, _ h: Int) -> PdfWriter.Image {
        let base = TestImages.make(w, h) { x, y in (UInt8(x * 255 / w), UInt8(y * 255 / h), 128) }
        let rep = NSBitmapImageRep(cgImage: base)
        let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.8])!
        return PdfWriter.Image(jpeg: data, width: w, height: h)
    }

    func testPdfHasPagesTextAndImages() throws {
        let steps = (1...6).map { PdfWriter.Step(caption: "Schritt \($0): Öffne die Einstellungen – ÄÖÜ äöü ß €", image: jpeg(800, 500)) }
        let doc = PdfWriter.Document(title: "Outlook einrichten", subtitle: "Kunde Müller · 12.09.2026", footer: "Hasi Elektronic · 07042/16391", logo: jpeg(64, 64), steps: steps)
        let data = PdfWriter.render(doc)
        XCTAssertTrue(String(decoding: data.prefix(5), as: UTF8.self) == "%PDF-")
        let pdf = try XCTUnwrap(PDFDocument(data: data))
        XCTAssertGreaterThanOrEqual(pdf.pageCount, 2, "6 Schritte mit Bild brauchen mehrere Seiten")
        let firstText = try XCTUnwrap(pdf.page(at: 0)?.string)
        XCTAssertTrue(firstText.contains("Outlook einrichten"))
        XCTAssertTrue(firstText.contains("Schritt 1"))
        XCTAssertTrue(firstText.contains("äöü"), "WinAnsi-Umlaute müssen lesbar sein")
        XCTAssertTrue(firstText.contains("Seite 1/\(pdf.pageCount)"))
        let lastText = try XCTUnwrap(pdf.page(at: pdf.pageCount - 1)?.string)
        XCTAssertTrue(lastText.contains("Schritt 6"))
    }

    func testWrapAndEscape() {
        let lines = PdfWriter.wrap("Dies ist ein ziemlich langer Satz der sicher umgebrochen werden muss weil er nicht passt", size: 11, width: 200)
        XCTAssertGreaterThan(lines.count, 1)
        XCTAssertEqual(PdfWriter.escape("a(b)c\\"), "a\\(b\\)c\\\\")
        XCTAssertEqual(PdfWriter.escape("ä"), "\\344")
    }

    func testGuideStorageRoundTrip() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hasishot-guide-\(UUID().uuidString)")
        let storage = GuideStorage(baseDirectory: dir)
        XCTAssertEqual(storage.load(), Guide())
        let png = Exporter.pngData(AnnotationRenderer.render(base: TestImages.make(20, 10) { _, _ in (0, 0, 255) }, annotations: [], scale: 1))!
        let step = try storage.addImage(pngData: png, caption: "Erster Schritt")
        var guide = Guide(title: "Test", customer: "Kunde", steps: [step])
        try storage.save(guide)
        XCTAssertEqual(storage.load(), guide)
        // Bild löschen → Schritt wird beim Laden verworfen
        try FileManager.default.removeItem(at: storage.imageURL(for: step))
        XCTAssertEqual(storage.load().steps, [])
        guide.steps = []
        storage.removeOrphans(keeping: guide)
        try? FileManager.default.removeItem(at: dir)
    }
}
