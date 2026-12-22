import XCTest

final class ImportFormatsTests: XCTestCase {
    private struct Fixtures: Decodable {
        struct Name: Decodable { var file: String; var name: String }
        struct Folder: Decodable { var path: String; var folder: String }
        struct Skip: Decodable { var path: String; var skip: Bool }
        struct Title: Decodable { var name: String; var text: String; var body: String }
        struct Embed: Decodable { var body: String; var dir: String; var out: String }
        struct Link: Decodable { var body: String; var out: String }
        struct Tags: Decodable { var tags: [String]; var line: String }
        struct Day: Decodable { var value: String; var ms: Double? }
        struct Enml: Decodable { var enml: String; var markdown: String }
        struct Resource: Decodable { var mime: String; var name: String; var data: String }
        struct EnexNote: Decodable { var title: String; var created: Double?; var updated: Double?; var tags: [String]; var content: String; var resources: [Resource] }
        struct Enex: Decodable { var xml: String; var notes: [EnexNote] }
        var names: [Name]
        var folders: [Folder]
        var skips: [Skip]
        var titles: [Title]
        var embeds: [Embed]
        var embedFiles: [String]
        var links: [Link]
        var tags: [Tags]
        var dates: [Day]
        var enml: [Enml]
        var enex: Enex
    }

    private func fixtures() throws -> Fixtures {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "import-fixtures", withExtension: "json"))
        return try JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: url))
    }

    func testNamesAndFoldersMatchTheWeb() throws {
        let f = try fixtures()
        for row in f.names { XCTAssertEqual(ImportFormats.cleanName(row.file), row.name, row.file) }
        for row in f.folders { XCTAssertEqual(ImportFormats.importFolder(row.path), row.folder, row.path) }
        for row in f.skips { XCTAssertEqual(ImportFormats.skipPath(row.path), row.skip, row.path) }
    }

    func testTitlesMatchTheWeb() throws {
        for row in try fixtures().titles { XCTAssertEqual(ImportFormats.titled(row.name, row.text), row.body, row.text) }
    }

    func testEmbedsAndLinksMatchTheWeb() throws {
        let f = try fixtures()
        for row in f.embeds {
            let out = ImportFormats.rewriteEmbeds(row.body) { alt, target in
                ImportFormats.resolveAttachment(target, dir: row.dir, files: f.embedFiles).map { "![\(alt)](\($0))" }
            }
            XCTAssertEqual(out, row.out, row.body)
        }
        for row in f.links { XCTAssertEqual(ImportFormats.noteLinks(row.body), row.out, row.body) }
    }

    func testEvernoteMatchesTheWeb() throws {
        let f = try fixtures()
        for row in f.tags { XCTAssertEqual(ImportFormats.tagLine(row.tags), row.line) }
        for row in f.dates { XCTAssertEqual(ImportFormats.enexDate(row.value).map { $0.timeIntervalSince1970 * 1000 }, row.ms, row.value) }
        for row in f.enml { XCTAssertEqual(ImportFormats.enmlToMarkdown(row.enml) { hash, _ in "![](\(hash))" }, row.markdown, row.enml) }
        let notes = ImportFormats.parseEnex(f.enex.xml)
        XCTAssertEqual(notes.count, f.enex.notes.count)
        for (note, want) in zip(notes, f.enex.notes) {
            XCTAssertEqual(note.title, want.title)
            XCTAssertEqual(note.created.map { $0.timeIntervalSince1970 * 1000 }, want.created)
            XCTAssertEqual(note.updated.map { $0.timeIntervalSince1970 * 1000 }, want.updated)
            XCTAssertEqual(note.tags, want.tags)
            XCTAssertEqual(note.content, want.content)
            XCTAssertEqual(note.resources, want.resources.map { ImportFormats.EnexResource(mime: $0.mime, name: $0.name, data: $0.data) })
        }
    }
}
