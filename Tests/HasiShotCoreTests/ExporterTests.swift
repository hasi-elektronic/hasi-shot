import XCTest
import PDFKit
@testable import HasiShotCore

final class ExporterTests: XCTestCase {
    private func sample() -> NSImage {
        AnnotationRenderer.render(base: TestImages.make(200, 100) { _, _ in (0, 128, 0) }, annotations: [], scale: 2)
    }

    func testPngDataKeepsPixelSize() {
        let data = Exporter.pngData(sample())
        XCTAssertNotNil(data)
        let rep = NSBitmapImageRep(data: data!)
        XCTAssertEqual(rep?.pixelsWide, 200); XCTAssertEqual(rep?.pixelsHigh, 100)
    }

    func testCopyPutsPngOnPasteboard() {
        let pb = NSPasteboard.withUniqueName()
        XCTAssertTrue(Exporter.copy(sample(), to: pb))
        XCTAssertNotNil(pb.data(forType: .png))
        XCTAssertNotNil(pb.data(forType: .tiff))
    }

    func testDefaultFileName() {
        let date = Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 7, hour: 14, minute: 32, second: 5))!
        XCTAssertEqual(Exporter.defaultFileName(date: date), "HasiShot 2026-09-07 14-32-05.png")
    }

    func testPdfIsSingleA4PageWithLosslessImage() {
        let pdf = Exporter.pdfData(sample())
        XCTAssertNotNil(pdf)
        let text = String(decoding: pdf!, as: UTF8.self)
        XCTAssertTrue(text.hasPrefix("%PDF-1.4"))
        XCTAssertTrue(text.contains("/Count 1"))
        XCTAssertTrue(text.contains("/Width 200 /Height 100"))
        XCTAssertTrue(text.contains("/FlateDecode"))
        XCTAssertTrue(text.contains("/MediaBox [0 0 842.00 595.00]"), "breites Bild → A4 quer")
        XCTAssertTrue(text.hasSuffix("%%EOF\n"))
        XCTAssertEqual(PDFDocumentProbe.pageCount(pdf!), 1)
    }

    func testA4LayoutShrinksButNeverEnlarges() {
        let small = PdfWriter.a4Layout(pointWidth: 300, pointHeight: 400)
        XCTAssertFalse(small.landscape)
        XCTAssertEqual(small.width, 300); XCTAssertEqual(small.height, 400)
        XCTAssertEqual(small.x, (595 - 300) / 2)
        XCTAssertEqual(small.y + small.height, 842 - PdfWriter.singlePageMargin, accuracy: 0.001, "oben bündig")

        let big = PdfWriter.a4Layout(pointWidth: 2560, pointHeight: 1440)
        XCTAssertTrue(big.landscape)
        XCTAssertEqual(big.width, 842 - 2 * PdfWriter.singlePageMargin, accuracy: 0.001)
        XCTAssertEqual(big.width / big.height, 2560.0 / 1440.0, accuracy: 0.001)
    }

    func testZlibStreamRoundTrips() {
        let input = Data((0..<20_000).map { UInt8($0 % 251) })
        let z = PdfWriter.zlib(input)
        XCTAssertEqual(z.prefix(2), Data([0x78, 0x9C]))
        let raw = z.dropFirst(2).dropLast(4)
        let back = try? (Data(raw) as NSData).decompressed(using: .zlib) as Data
        XCTAssertEqual(back, input)
    }
}

private enum PDFDocumentProbe {
    static func pageCount(_ data: Data) -> Int? { PDFDocument(data: data)?.pageCount }
}
