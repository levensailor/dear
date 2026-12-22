import XCTest

final class PromptTemplateTests: XCTestCase {
    private struct Fixtures: Decodable {
        struct Variables: Decodable { var template: String; var names: [String] }
        struct Fill: Decodable { var template: String; var values: [String: String]; var text: String }
        struct Body: Decodable { var title: String; var template: String; var body: String }
        struct Prompt: Decodable { var title: String; var template: String }
        struct Read: Decodable { var title: String; var body: String; var prompt: Prompt }
        struct Results: Decodable { var body: String; var results: String }
        struct ResultBody: Decodable { var title: String; var template: String; var results: String; var body: String }
        struct ResultEntry: Decodable { var previous: String; var stamp: String; var values: [[String]]; var text: String; var results: String }
        struct Clip: Decodable { var text: String; var at: Double }
        struct Candidate: Decodable { var copied: String; var at: Double; var clips: [Clip]; var text: String? }
        struct ClipMatch: Decodable { var name: String; var clips: [String]; var text: String? }
        var variables: [Variables]
        var fills: [Fill]
        var bodies: [Body]
        var reads: [Read]
        var results: [Results]
        var resultBodies: [ResultBody]
        var resultEntries: [ResultEntry]
        var resultCandidates: [Candidate]
        var clipMatches: [ClipMatch]
    }

    private func date(_ ms: Double) -> Date { Date(timeIntervalSince1970: ms / 1000) }

    func testResultsMatchTheWeb() throws {
        let f = try fixtures()
        for row in f.results {
            XCTAssertEqual(PromptTemplate.results(row.body), row.results, row.body)
        }
        for row in f.resultBodies {
            XCTAssertEqual(PromptTemplate.body(title: row.title, template: row.template, results: row.results), row.body, row.results)
        }
        for row in f.resultEntries {
            let values = row.values.map { ($0[0], $0[1]) }
            XCTAssertEqual(PromptTemplate.addResult(row.previous, stamp: row.stamp, values: values, text: row.text), row.results, row.stamp)
        }
    }

    func testResultCandidateMatchesTheWeb() throws {
        for row in try fixtures().resultCandidates {
            let clips = row.clips.map { (text: $0.text, date: date($0.at)) }
            XCTAssertEqual(PromptTemplate.resultCandidate(copied: row.copied, at: date(row.at), clips: clips), row.text, row.copied)
        }
    }

    func testClipMatchesTheWeb() throws {
        for row in try fixtures().clipMatches {
            XCTAssertEqual(PromptTemplate.clip(for: row.name, in: row.clips), row.text, row.name)
        }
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
