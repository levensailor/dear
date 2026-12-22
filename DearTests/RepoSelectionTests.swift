import XCTest

final class RepoSelectionTests: XCTestCase {
    private func fixtures() throws -> [String: Any] {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "repo-selection-fixtures", withExtension: "json"))
        return try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    }

    private func entry(_ value: Any?) throws -> RepoSelection.Entry? {
        guard let value, !(value is NSNull) else { return nil }
        return try RepoSelection.entry(from: value)
    }

    func testMergeMatchesTheWeb() throws {
        let rows = try XCTUnwrap(fixtures()["merges"] as? [[String: Any]])
        XCTAssertFalse(rows.isEmpty)
        for row in rows {
            let name = row["name"] as? String ?? ""
            let merged = RepoSelection.mergeEntry(try entry(row["local"]), try entry(row["remote"]))
            XCTAssertEqual(merged, try entry(row["merged"]), name)
        }
    }

    func testPayloadValidationMatchesTheWeb() throws {
        let rows = try XCTUnwrap(fixtures()["payloads"] as? [[String: Any]])
        for row in rows {
            let payload = try XCTUnwrap(row["payload"] as? String)
            if row["valid"] as? Bool == true {
                let book = try RepoSelection.parse(payload)
                XCTAssertEqual(try RepoSelection.parse(XCTUnwrap(RepoSelection.encode(book))), book, payload)
            } else {
                XCTAssertThrowsError(try RepoSelection.parse(payload), payload)
            }
        }
    }

    func testFoldersOnlyInICloudStay() throws {
        var remote = RepoSelection.Book()
        remote.folders["GitLab"] = RepoSelection.Entry(host: "gitlab", origin: "https://gitlab.com")
        var local = RepoSelection.Book()
        var github = RepoSelection.Entry(host: "github", origin: "")
        github.autoInclude = .init(value: false, modified: 0)
        local.folders["GitHub"] = github
        let merged = RepoSelection.merge(local, remote)
        XCTAssertEqual(merged.folders["GitLab"], remote.folders["GitLab"])
        XCTAssertEqual(merged.folders["GitHub"], github)
    }
}
