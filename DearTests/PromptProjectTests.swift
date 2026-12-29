import XCTest

final class PromptProjectTests: XCTestCase {
    func testCompiledPromptsMatchTheOracle() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "prompt-compile-fixtures", withExtension: "json"))
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let cases = try XCTUnwrap(root["cases"] as? [[String: Any]])
        for row in cases {
            let name = row["name"] as? String ?? ""
            let config = PromptCatalog.merge(row["config"])
            let identities = PromptCatalog.Identities(row["identities"] as? [String: Any] ?? [:])
            let context = (row["context"] as? [[String: Any]] ?? []).map {
                PromptProject.ContextItem(kind: $0["kind"] as? String ?? "link", value: $0["value"] as? String ?? "")
            }
            let prompt = PromptProject.compile(
                config: config,
                title: row["title"] as? String ?? "",
                body: row["body"] as? String ?? "",
                context: context,
                identities: identities
            )
            XCTAssertEqual(prompt, row["prompt"] as? String, name)
            XCTAssertEqual(PromptCatalog.summaries(config), row["summaries"] as? [String: String], name)
            XCTAssertEqual(PromptCatalog.missingRequired(config, hasSecret: [:], catalog: PromptCatalog.catalog(for: identities)), row["missingRequired"] as? [String], name)
        }
    }
}
