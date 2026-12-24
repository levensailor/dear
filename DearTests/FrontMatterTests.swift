import XCTest

final class FrontMatterTests: XCTestCase {
    private struct Fixtures: Decodable {
        struct Property: Decodable {
            var key: String
            var value: FrontMatter.Value

            enum CodingKeys: String, CodingKey { case key, value }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                key = try c.decode(String.self, forKey: .key)
                if let list = try? c.decode([String].self, forKey: .value) { value = .list(list) } else { value = .text(try c.decode(String.self, forKey: .value)) }
            }
        }
        struct Renamed: Decodable { var to: String; var body: String }
        struct Note: Decodable {
            var name: String
            var body: String
            var head: String
            var properties: [Property]
            var title: String
            var tags: [String]
            var heading: String
            var renamed: Renamed
            var conflictCopy: String
        }
        struct Scalar: Decodable {
            var name: String
            var text: String
            var yaml: String
            var decoded: String?
        }
        var notes: [Note]
        var scalars: [Scalar]
    }

    private func load() throws -> Fixtures {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "frontmatter-fixtures", withExtension: "json"))
        return try JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: url))
    }

    private func fixtures() throws -> [Fixtures.Note] { try load().notes }

    func testWrittenValueStaysOnOneLineAndCannotAddAKey() throws {
        for scalar in try load().scalars {
            let yaml = FrontMatter.yamlString(scalar.text)
            XCTAssertEqual(yaml, scalar.yaml, scalar.name)
            XCTAssertFalse(yaml.contains("\n") || yaml.contains("\r"), scalar.name)
            let head = FrontMatter.split("---\nvalue: \(yaml)\nafter: kept\n---\n").head
            let properties = FrontMatter.properties(head)
            XCTAssertEqual(properties.map(\.key), ["value", "after"], scalar.name)
            XCTAssertEqual(properties.map(\.value), [.text(scalar.decoded ?? scalar.text), .text("kept")], scalar.name)
        }
    }

    func testParsesLikeTheWeb() throws {
        for note in try fixtures() {
            let split = FrontMatter.split(note.body)
            XCTAssertEqual(split.head, note.head, note.name)
            XCTAssertEqual(split.head + split.rest, note.body, note.name)
            let properties = FrontMatter.properties(split.head)
            XCTAssertEqual(properties.map(\.key), note.properties.map(\.key), note.name)
            XCTAssertEqual(properties.map(\.value), note.properties.map(\.value), note.name)
            XCTAssertEqual(FrontMatter.tags(properties), note.tags, note.name)
            XCTAssertEqual(FrontMatter.noteTitle(note.body), note.title, note.name)
        }
    }

    func testRenamesAndConflictCopiesKeepTheFence() throws {
        for note in try fixtures() {
            XCTAssertEqual(FrontMatter.retitled(note.body, note.renamed.to), note.renamed.body, note.name)
            XCTAssertEqual(FrontMatter.noteTitle(note.renamed.body), note.renamed.to, note.name)
            XCTAssertEqual(FrontMatter.conflictCopyBody(note.body), note.conflictCopy, note.name)
        }
    }

    func testTitleHeadingHidesOnceAndSourceRoundTrips() throws {
        for note in try fixtures() {
            let parts = FrontMatter.titleParts(note.body)
            XCTAssertEqual(parts.front, note.head, note.name)
            XCTAssertEqual(parts.heading, note.heading, note.name)
            XCTAssertEqual(parts.front + parts.heading + parts.rest, note.body, note.name)
            let source = FrontMatter.sourceText(note.body)
            XCTAssertTrue(source.hasPrefix(note.head), note.name)
            XCTAssertEqual(FrontMatter.fromSourceText(note.body, source), note.body, note.name)
        }
        let body = "---\ntags: [a]\n---\n# Title\n\nText\n"
        XCTAssertEqual(FrontMatter.sourceText(body), "---\ntags: [a]\n---\n\nText\n")
        XCTAssertEqual(FrontMatter.fromSourceText(body, "---\ntags: [a, b]\n---\n\nText!\n"), "---\ntags: [a, b]\n---\n# Title\n\nText!\n")
        XCTAssertEqual(FrontMatter.fromSourceText(body, "No fence\n"), "# Title\nNo fence\n")
    }

    func testStripNeverRepeatsTheTitle() {
        let head = FrontMatter.split("---\ntitle: Trip\ntags: [travel]\nplace: Kyoto\n---\nWe landed early.\n").head
        let strip = FrontMatter.strip(FrontMatter.properties(head))
        XCTAssertEqual(strip.tags, ["travel"])
        XCTAssertEqual(strip.rows.map(\.key), ["place"])
        XCTAssertEqual(strip.rows.map(\.text), ["Kyoto"])
    }
}
