import XCTest

final class SkillCheckTests: XCTestCase {
    private struct Fixtures: Decodable {
        struct Expected: Decodable, Equatable { var line: Int; var rule: String }
        struct Case: Decodable { var name: String; var text: String; var findings: [Expected] }
        var rules: [SkillCheck.Rule]
        var cases: [Case]
    }

    private func fixtures() throws -> Fixtures {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "skill-checks", withExtension: "json"))
        return try JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: url))
    }

    func testEveryPatternCompiles() throws {
        for rule in try fixtures().rules {
            for pattern in rule.patterns {
                XCTAssertNoThrow(try NSRegularExpression(pattern: pattern, options: [.caseInsensitive]), rule.id)
            }
        }
    }

    func testFindingsMatchTheWeb() throws {
        let f = try fixtures()
        for row in f.cases {
            let found = SkillCheck.findings(in: row.text, rules: f.rules).map { Fixtures.Expected(line: $0.line, rule: $0.rule) }
            XCTAssertEqual(found, row.findings, row.name)
        }
    }

    func testEveryRuleHasACaseAndBenignCasesExist() throws {
        let f = try fixtures()
        for rule in f.rules {
            XCTAssertTrue(f.cases.contains { $0.findings.contains { $0.rule == rule.id } }, rule.id)
        }
        XCTAssertGreaterThanOrEqual(f.cases.filter(\.findings.isEmpty).count, 10)
    }

    func testWording() {
        XCTAssertEqual(SkillCheck.linesToReview(1), "1 line to review")
        XCTAssertEqual(SkillCheck.linesToReview(2), "2 lines to review")
    }
}
