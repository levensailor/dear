import XCTest

final class PromptAITests: XCTestCase {
    func testSplitKeepsKnownRoutesAndTreatsABareIDAsCursor() {
        XCTAssertEqual(PromptAI.split("claude:sonnet").route, "claude")
        XCTAssertEqual(PromptAI.split("claude:sonnet").model, "sonnet")
        XCTAssertEqual(PromptAI.split("openai:gpt-5.5").route, "openai")
        XCTAssertEqual(PromptAI.split("gpt-5.5").route, "cursor")
        XCTAssertEqual(PromptAI.split("gpt-5.5").model, "gpt-5.5")
    }

    func testDropdownListsInstalledCLIsAndSavedKeys() {
        let options = PromptAI.options(
            installed: ["claude", "codex"],
            keys: ["openai": "sk-test", "anthropic": ""],
            models: ["openai": ["gpt-5.5"]]
        )
        XCTAssertTrue(options.contains { $0.id == "claude:sonnet" && $0.label == "Claude Code · Sonnet" })
        XCTAssertTrue(options.contains { $0.id == "codex:default" })
        XCTAssertTrue(options.contains { $0.id == "openai:gpt-5.5" && $0.label == "OpenAI · gpt-5.5" })
        XCTAssertFalse(options.contains { $0.id.hasPrefix("gemini:") })
        XCTAssertFalse(options.contains { $0.id.hasPrefix("anthropic:") })
    }

    func testCursorDropdownKeepsEveryReturnedModel() {
        let models = (1...15).map { "model-\($0)" }
        let options = PromptAI.options(installed: [], keys: ["cursor": "crsr-test"], models: ["cursor": models])
        XCTAssertEqual(options.map(\.id), models.map { "cursor:\($0)" })
    }
}
