import XCTest

final class BloodThemeTests: XCTestCase {
    private struct Palettes: Decodable {
        struct Side: Decodable {
            var id: String
            var accent: String
            var paper: String
            var panel: String
            var background: String
            var sidebar: String
            var text: String
            var ink: String
        }
        var light: Side
        var dark: Side
    }

    func testSharedBloodPalettesMapOntoDearThemeKeys() throws {
        let bundle = Bundle(for: Self.self)
        let url = try XCTUnwrap(bundle.url(forResource: "blood-themes", withExtension: "json") ?? bundle.url(forResource: "blood-themes", withExtension: "json", subdirectory: "shared"))
        let palettes = try JSONDecoder().decode(Palettes.self, from: Data(contentsOf: url))
        XCTAssertEqual(palettes.light.id, "blood-light")
        XCTAssertEqual(palettes.dark.id, "blood-dark")
        XCTAssertEqual(palettes.light.accent, "#c22546")
        XCTAssertEqual(palettes.dark.accent, "#ff718b")
        XCTAssertEqual(palettes.light.background, palettes.light.paper)
        XCTAssertEqual(palettes.light.sidebar, palettes.light.panel)
        XCTAssertEqual(palettes.light.text, palettes.light.ink)
        XCTAssertEqual(palettes.dark.background, palettes.dark.paper)
    }
}
