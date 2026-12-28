import XCTest

final class EditorTypographyTests: XCTestCase {
    func testSwitchingPreservesActiveAndInactiveOverrides() throws {
        let existing = EditorTypography(fontName: "Georgia", fontSize: 17, lineSpacing: 6)
        let preset = EditorTypography(fontName: "System", fontSize: 16, lineSpacing: 5)
        var saved: [String: EditorTypography] = [:]
        XCTAssertEqual(existing.switching(from: "liquid", to: "blood", saved: &saved, preset: preset), preset)
        XCTAssertEqual(saved, ["liquid": existing])
        let encoded = try JSONEncoder().encode(saved)
        saved = try JSONDecoder().decode([String: EditorTypography].self, from: encoded)
        let manual = EditorTypography(fontName: "Menlo", fontSize: 20, lineSpacing: 0)
        XCTAssertEqual(manual.switching(from: "blood", to: "liquid", saved: &saved, preset: preset), existing)
        XCTAssertEqual(saved, ["blood": manual])
        XCTAssertEqual(existing.switching(from: "liquid", to: "liquid", saved: &saved, preset: preset), existing)
        XCTAssertEqual(saved, ["blood": manual])
    }

    func testWebPayloadAndValidation() throws {
        let json = #"{"te":{"fontName":"Helvetica Neue","fontSize":16,"lineSpacing":3}}"#
        let map = try JSONDecoder().decode([String: EditorTypography].self, from: Data(json.utf8))
        XCTAssertEqual(map["te"]?.isValid, true)
        XCTAssertFalse(EditorTypography(fontName: "System", fontSize: 29, lineSpacing: 5).isValid)
        XCTAssertFalse(EditorTypography(fontName: "Other", fontSize: 16, lineSpacing: 5).isValid)
        XCTAssertTrue(EditorTypography.validAccent("#f05A24"))
        for invalid in ["", "#abc", "#ffffff00", "#abcdef\n", "#zzzzzz"] {
            XCTAssertFalse(EditorTypography.validAccent(invalid))
        }
    }
}
