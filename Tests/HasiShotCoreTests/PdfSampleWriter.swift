import XCTest
@testable import HasiShotCore

/// Schreibt ein Beispiel-PDF, wenn HASISHOT_PDF_SAMPLE gesetzt ist (nur zur Sichtkontrolle).
final class PdfSampleWriter: XCTestCase {
    func testWriteSample() throws {
        guard let path = ProcessInfo.processInfo.environment["HASISHOT_PDF_SAMPLE"] else { return }
        func jpeg(_ w: Int, _ h: Int) -> PdfWriter.Image {
            let base = TestImages.make(w, h) { x, y in (UInt8(60 + x * 150 / w), UInt8(120 + y * 100 / h), 200) }
            let rep = NSBitmapImageRep(cgImage: base)
            return PdfWriter.Image(jpeg: rep.representation(using: .jpeg, properties: [.compressionFactor: 0.8])!, width: w, height: h)
        }
        let steps = [
            PdfWriter.Step(caption: "Outlook öffnen und oben links auf „Datei“ klicken.", image: jpeg(1200, 700)),
            PdfWriter.Step(caption: "Unter Optionen → E-Mail → Signaturen die neue Signatur anlegen. Der Name ist frei wählbar, z. B. „Hasi Elektronic“.", image: jpeg(900, 900)),
            PdfWriter.Step(caption: "Mit OK bestätigen.", image: jpeg(1400, 500)),
        ]
        let doc = PdfWriter.Document(title: "Outlook-Signatur einrichten", subtitle: "Kunde: Müller GmbH · 12.09.2026", footer: "Hasi Elektronic · 07042/16391 · hasi-elektronic.de", logo: jpeg(64, 64), steps: steps)
        try PdfWriter.render(doc).write(to: URL(fileURLWithPath: path))
    }
}
