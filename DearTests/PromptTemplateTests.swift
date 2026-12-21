import XCTest

final class PromptTemplateTests: XCTestCase {
    private struct Fixtures: Decodable {
        struct Variables: Decodable { var template: String; var names: [String] }
        struct Fill: Decodable { var template: String; var values: [String: String]; var text: String }
        struct Body: Decodable { var title: String; var template: String; var body: String }
        struct Prompt: Decodable { var title: String; var template: String }
        struct Read: Decodable { var title: String; var body: String; var prompt: Prompt }
        var variables: [Variables]
        var fills: [Fill]
        var bodies: [Body]
        var reads: [Read]
    }

    private func fixtures() throws -> Fixtures {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "prompt-fixtures", withExtension: "json"))
        return try JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: url))
    }

    func testVariablesMatchTheWeb() throws {
        for row in try fixtures().variables {
            XCTAssertEqual(PromptTemplate.variables(row.template), row.names, row.template)
        }
    }

    func testFillMatchesTheWeb() throws {
        for row in try fixtures().fills {
            XCTAssertEqual(PromptTemplate.fill(row.template, values: row.values), row.text, row.template)
        }
    }

    func testNoteBodyMatchesTheWeb() throws {
        let f = try fixtures()
        for row in f.bodies {
            XCTAssertEqual(PromptTemplate.body(title: row.title, template: row.template), row.body, row.title)
        }
        for row in f.reads {
            XCTAssertEqual(PromptTemplate.read(title: row.title, body: row.body), PromptTemplate.Prompt(title: row.prompt.title, template: row.prompt.template), row.body)
        }
    }

    func testPromptsFolders() {
        XCTAssertTrue(PromptTemplate.isRoot("Prompts"))
        XCTAssertTrue(PromptTemplate.isRoot("Prompts 2"))
        XCTAssertFalse(PromptTemplate.isRoot("My Prompts"))
        XCTAssertTrue(PromptTemplate.isTree("Prompts/Work"))
        XCTAssertFalse(PromptTemplate.isTree("Work/Prompts"))
    }
}
