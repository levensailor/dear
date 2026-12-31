import XCTest

final class SkillFilesTests: XCTestCase {
    func testRootAndCompanionPaths() {
        let skill = Note(id: UUID(), path: "Skills/field-guide.md", body: "---\nname: field-guide\n---\n\n# Field Guide\n", modified: Date())
        let script = Note(id: UUID(), path: "Skills/field-guide/scripts/validate.py.md", body: "print(\"ok\")\n", modified: Date())
        XCTAssertTrue(SkillFiles.isRootNote(skill))
        XCTAssertTrue(SkillFiles.isFileNote(script))
        XCTAssertEqual(SkillFiles.relativePath(skill), "SKILL.md")
        XCTAssertEqual(SkillFiles.relativePath(script), "scripts/validate.py")
        XCTAssertEqual(SkillFiles.notePath(root: "Skills", skill: "field-guide", relative: "scripts/validate.py").folder, "Skills/field-guide/scripts")
        XCTAssertEqual(SkillFiles.companions(of: skill, body: skill.body, in: [skill, script]).map(\.id), [script.id])
        XCTAssertEqual(SkillFiles.entries(files: ["SKILL.md", "scripts/validate.py"], folder: "").map(\.name), ["scripts", "SKILL.md"])
    }

    func testSkillURLParsing() throws {
        XCTAssertEqual(try SkillInstall.parse("https://github.com/anthropics/skills/tree/main/skills/pdf"), .github(owner: "anthropics", repo: "skills", ref: "main", path: "skills/pdf"))
        XCTAssertEqual(try SkillInstall.parse("https://github.com/anthropics/skills/blob/main/skills/pdf/SKILL.md"), .github(owner: "anthropics", repo: "skills", ref: "main", path: "skills/pdf"))
        XCTAssertEqual(try SkillInstall.parse("https://gitlab.com/group/skills/-/tree/main/pdf"), .gitlab(origin: "https://gitlab.com", project: "group/skills", ref: "main", path: "pdf"))
        guard case .raw = try SkillInstall.parse("https://example.com/team/SKILL.md") else {
            return XCTFail("A SKILL.md address should install as a single file.")
        }
    }
}
