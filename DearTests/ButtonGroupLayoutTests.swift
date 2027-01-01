import XCTest

final class ButtonGroupLayoutTests: XCTestCase {
    // web/test/buttonGroup.test.ts checks the same numbers.
    func testOneRowWhileEveryLabelFits() {
        XCTAssertEqual(columns([50, 50, 50], 200), 3)
        XCTAssertEqual(columns([50, 50, 50], 162), 3)
        XCTAssertEqual(columns([150, 40, 40], 242), 3)
        XCTAssertEqual(columns([80], 40), 1)
        XCTAssertEqual(columns([], 300), 1)
    }

    func testLongerListsWrapIntoEvenColumns() {
        XCTAssertEqual(columns(Array(repeating: 120, count: 9), 640), 5)
        XCTAssertEqual(columns(Array(repeating: 180, count: 9), 760), 3)
        XCTAssertEqual(columns(Array(repeating: 140, count: 8), 760), 4)
        XCTAssertEqual(columns([50, 50, 50], 161), 2)
        XCTAssertEqual(columns([190, 90, 90, 190, 80], 300), 1)
        XCTAssertEqual(columns([50, 50, 50], 0), 1)
    }

    func testARowFillsItsWidthAndNeverCutsALabel() {
        XCTAssertEqual(ButtonGroupLayout.rowWidths([50, 50, 50], available: 312, spacing: 6), [100, 100, 100])
        XCTAssertEqual(ButtonGroupLayout.rowWidths([150, 40, 40], available: 312, spacing: 6), [150, 75, 75])
        XCTAssertEqual(ButtonGroupLayout.rowWidths([120, 101, 20], available: 312, spacing: 6), [120, 101, 79])
    }

    private func columns(_ widths: [CGFloat], _ available: CGFloat) -> Int {
        ButtonGroupLayout.columns(widths, available: available, spacing: 6)
    }
}
