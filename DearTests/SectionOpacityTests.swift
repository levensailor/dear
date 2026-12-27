import XCTest

final class SectionOpacityTests: XCTestCase {
    func testMissingFieldsLoadAsSolidFullApp() throws {
        let fields = try JSONDecoder().decode(AppearanceOpacityFields.self, from: Data(#"{"themeID":"nord"}"#.utf8))
        XCTAssertEqual(fields.sectionOpacity, 100)
        XCTAssertEqual(fields.opacityScope, OpacityScope.full.rawValue)
        XCTAssertTrue(fields.isValid)
    }

    func testRangeAndStep() {
        XCTAssertTrue(SectionOpacity.isValid(20))
        XCTAssertTrue(SectionOpacity.isValid(55))
        XCTAssertTrue(SectionOpacity.isValid(100))
        XCTAssertFalse(SectionOpacity.isValid(15))
        XCTAssertFalse(SectionOpacity.isValid(19))
        XCTAssertFalse(SectionOpacity.isValid(22))
        XCTAssertFalse(SectionOpacity.isValid(101))
        XCTAssertFalse(SectionOpacity.isValid(.nan))
    }

    func testUnknownScopeIsRejected() throws {
        let fields = try JSONDecoder().decode(AppearanceOpacityFields.self, from: Data(#"{"sectionOpacity":80,"opacityScope":"windows"}"#.utf8))
        XCTAssertEqual(fields.sectionOpacity, 80)
        XCTAssertFalse(fields.isValid)
        XCTAssertFalse(OpacityScope.isKnown("windows"))
        XCTAssertTrue(OpacityScope.isKnown("menus"))
    }

    func testMenuOnlyKeepsTheEditorSolidAndReduceTransparencyForcesSolid() {
        XCTAssertEqual(SectionOpacity.factor(percent: 40, scope: .full, pane: .editor, reduceTransparency: false), 0.4)
        XCTAssertEqual(SectionOpacity.factor(percent: 40, scope: .full, pane: .sidebar, reduceTransparency: false), 0.4)
        XCTAssertEqual(SectionOpacity.factor(percent: 40, scope: .menus, pane: .sidebar, reduceTransparency: false), 0.4)
        XCTAssertEqual(SectionOpacity.factor(percent: 40, scope: .menus, pane: .list, reduceTransparency: false), 0.4)
        XCTAssertEqual(SectionOpacity.factor(percent: 40, scope: .menus, pane: .editor, reduceTransparency: false), 1)
        XCTAssertEqual(SectionOpacity.factor(percent: 20, scope: .full, pane: .sidebar, reduceTransparency: true), 1)
    }

    func testOutOfRangeStoredValueStaysInvalid() throws {
        let fields = try JSONDecoder().decode(AppearanceOpacityFields.self, from: Data(#"{"sectionOpacity":15,"opacityScope":"full"}"#.utf8))
        XCTAssertEqual(fields.sectionOpacity, 15)
        XCTAssertFalse(fields.isValid)
    }
}
