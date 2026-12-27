import XCTest
@testable import HasiShotCore

final class WatermarkDefaultsTests: XCTestCase {
    func testFreshInstallDefaultsOffAndEmpty() {
        let state = WatermarkDefaults.migrate(enabled: nil, text: nil, migrated: false)
        XCTAssertFalse(state.enabled)
        XCTAssertEqual(state.text, "")
        XCTAssertTrue(state.migrated)
        XCTAssertFalse(WatermarkDefaults.placeholder.contains("Hasi"))
        XCTAssertFalse(WatermarkDefaults.placeholder.contains("07042"))
    }

    func testLegacyHasiDefaultIsTreatedAsUnsetOnce() {
        let state = WatermarkDefaults.migrate(
            enabled: true,
            text: "Hasi Elektronic · 07042/16391",
            migrated: false
        )
        XCTAssertFalse(state.enabled)
        XCTAssertEqual(state.text, "")
        XCTAssertTrue(state.migrated)
    }

    func testCustomUserTextAndSettingArePreserved() {
        let state = WatermarkDefaults.migrate(
            enabled: true,
            text: "Musterbetrieb GmbH · 01234/56789",
            migrated: false
        )
        XCTAssertTrue(state.enabled)
        XCTAssertEqual(state.text, "Musterbetrieb GmbH · 01234/56789")
        XCTAssertTrue(state.migrated)
    }

    func testDeliberateReEntryAfterMigrationIsNeverCleared() {
        let state = WatermarkDefaults.migrate(
            enabled: true,
            text: "Hasi Elektronic · 07042/16391",
            migrated: true
        )
        XCTAssertTrue(state.enabled)
        XCTAssertEqual(state.text, "Hasi Elektronic · 07042/16391")
        XCTAssertTrue(state.migrated)
    }

    func testGuidePdfWithEmptyFooterAndNoLogoContainsNoHasiBranding() {
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xD9])
        let step = PdfWriter.Step(caption: "Schritt im Musterprogramm", image: PdfWriter.Image(jpeg: jpeg, width: 64, height: 64))
        let footer = WatermarkDefaults.guideFooter(watermarkText: "")
        XCTAssertEqual(footer, "")
        let pdf = PdfWriter.render(PdfWriter.Document(title: "Musteranleitung", subtitle: "27.12.2026", footer: footer, logo: nil, steps: [step]))
        let text = String(decoding: pdf, as: UTF8.self)
        XCTAssertTrue(text.hasPrefix("%PDF-1.4"))
        XCTAssertTrue(text.contains("Seite 1/1"))
        XCTAssertFalse(text.contains("Hasi Elektronic"))
        XCTAssertFalse(text.contains("07042"))
        XCTAssertFalse(text.contains("() Tj"))
    }

    func testGuidePdfUsesCustomFooterFromUserSettings() {
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xD9])
        let step = PdfWriter.Step(caption: "Schritt 1", image: PdfWriter.Image(jpeg: jpeg, width: 64, height: 64))
        let footer = WatermarkDefaults.guideFooter(watermarkText: "  Musterbetrieb GmbH  ")
        let pdf = PdfWriter.render(PdfWriter.Document(title: "Anleitung", subtitle: "27.12.2026", footer: footer, logo: nil, steps: [step]))
        let text = String(decoding: pdf, as: UTF8.self)
        XCTAssertTrue(text.contains("(Musterbetrieb GmbH) Tj"))
        XCTAssertFalse(text.contains("Hasi Elektronic"))
    }
}
