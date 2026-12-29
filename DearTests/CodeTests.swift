import XCTest

private struct CodeFixturesFile: Decodable {
    struct AliasCase: Decodable { let input: String; let expected: String }
    struct BlockCase: Decodable {
        let name: String
        let markdown: String
        let expectedCount: Int
        let expectedLanguage: String
        let expectedCopy: String
    }
    struct CodeSample: Decodable { let text: String; let expected: String }
    struct DetectCases: Decodable { let prose: [String]; let code: [CodeSample] }
    struct TokenizeCase: Decodable { let language: String; let code: String; let requiredRoles: [String] }

    let aliases: [AliasCase]
    let blocks: [BlockCase]
    let detect: DetectCases
    let tokenize: [TokenizeCase]
}

final class CodeTests: XCTestCase {
    private func loadFixtures() throws -> CodeFixturesFile {
        let bundle = Bundle(for: CodeTests.self)
        let url = try XCTUnwrap(bundle.url(forResource: "code-fixtures", withExtension: "json"))
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(CodeFixturesFile.self, from: data)
    }

    func testLanguageCatalogAndAliases() throws {
        let catalog = CodeCatalog(bundle: Bundle(for: CodeTests.self))
        XCTAssertEqual(catalog.languages.count, 37)
        let fixtures = try loadFixtures()
        for item in fixtures.aliases {
            XCTAssertEqual(catalog.canonicalLanguage(item.input), item.expected, "alias \(item.input)")
        }
    }

    func testFencedCodeBlocksAndCopyText() throws {
        let catalog = CodeCatalog(bundle: Bundle(for: CodeTests.self))
        let fixtures = try loadFixtures()
        for item in fixtures.blocks {
            let blocks = CodeBlocks.parse(item.markdown, catalog: catalog)
            XCTAssertEqual(blocks.count, item.expectedCount, item.name)
            XCTAssertEqual(blocks.first?.language, item.expectedLanguage, item.name)
            XCTAssertEqual(blocks.first?.copyText, item.expectedCopy, item.name)
        }
    }

    func testStructuralCodeGateAndDetection() throws {
        let catalog = CodeCatalog(bundle: Bundle(for: CodeTests.self))
        let fixtures = try loadFixtures()
        for prose in fixtures.detect.prose {
            XCTAssertFalse(CodeDetect.isLikelyCode(prose), "false positive on prose: \(prose.prefix(40))")
        }
        var detected = 0
        for sample in fixtures.detect.code {
            XCTAssertTrue(CodeDetect.isLikelyCode(sample.text), "missed code sample: \(sample.expected)")
            if CodeDetect.detectLanguage(sample.text, catalog: catalog) == sample.expected {
                detected += 1
            }
        }
        XCTAssertGreaterThanOrEqual(Double(detected) / Double(fixtures.detect.code.count), 0.9)
    }

    func testTokenizerProducesExpectedRoles() throws {
        let bundle = Bundle(for: CodeTests.self)
        let catalog = CodeCatalog(bundle: bundle)
        let tokenizer = CodeTokenizer(bundle: bundle, catalog: catalog)
        let fixtures = try loadFixtures()
        for item in fixtures.tokenize {
            let tokens = tokenizer.tokenize(code: item.code, language: item.language)
            let roles = Set(tokens.map { $0.role.rawValue })
            for required in item.requiredRoles {
                XCTAssertTrue(roles.contains(required), "\(item.language) missing role \(required), got \(roles)")
            }
        }
    }

    func testBuiltInThemeSyntaxContrastMeetsWCAG() {
        let catalog = CodeCatalog(bundle: Bundle(for: CodeTests.self))
        let themes: [(String, CodeThemePalette.ThemeColors)] = [
            ("dear-light", .init(isDark: false, text: "#2A2826", secondary: "#7A746C", accent: "#5B6CFF", heading: "#2A2826", code: "#7C4DFF", codeBackground: "#F3EEF8", quote: "#6E675F", link: "#3D5BD9", tag: "#7A5EA7")),
            ("dear-dark", .init(isDark: true, text: "#F4F0EA", secondary: "#A39C94", accent: "#9AA6FF", heading: "#F4F0EA", code: "#D4B4FF", codeBackground: "#2A2636", quote: "#C8C0B6", link: "#A8B6FF", tag: "#E2B6F0")),
            ("paper", .init(isDark: false, text: "#1C1C1E", secondary: "#8E8E93", accent: "#007AFF", heading: "#000000", code: "#C7254E", codeBackground: "#F2F2F4", quote: "#6C6C70", link: "#007AFF", tag: "#AF52DE")),
            ("solarized-light", .init(isDark: false, text: "#586E75", secondary: "#93A1A1", accent: "#CB4B16", heading: "#B58900", code: "#2AA198", codeBackground: "#EEE8D5", quote: "#839496", link: "#268BD2", tag: "#6C71C4")),
            ("solarized-dark", .init(isDark: true, text: "#93A1A1", secondary: "#586E75", accent: "#CB4B16", heading: "#B58900", code: "#2AA198", codeBackground: "#073642", quote: "#839496", link: "#268BD2", tag: "#6C71C4")),
            ("dracula", .init(isDark: true, text: "#F8F8F2", secondary: "#6272A4", accent: "#FF79C6", heading: "#BD93F9", code: "#50FA7B", codeBackground: "#343746", quote: "#8B9BC9", link: "#8BE9FD", tag: "#FFB86C")),
            ("nord", .init(isDark: true, text: "#D8DEE9", secondary: "#7B88A1", accent: "#88C0D0", heading: "#81A1C1", code: "#A3BE8C", codeBackground: "#3B4252", quote: "#9AA5BB", link: "#88C0D0", tag: "#B48EAD")),
            ("forest", .init(isDark: true, text: "#DCE5DA", secondary: "#7F917F", accent: "#8FBF6A", heading: "#B5D98F", code: "#E0C27A", codeBackground: "#243028", quote: "#9BAE9A", link: "#7FC4B0", tag: "#D49A6A")),
            ("midnight", .init(isDark: true, text: "#C9D1D9", secondary: "#6E7681", accent: "#58A6FF", heading: "#79C0FF", code: "#FFA657", codeBackground: "#161B22", quote: "#8B949E", link: "#58A6FF", tag: "#D2A8FF")),
        ]
        for (name, theme) in themes {
            let palette = CodeThemePalette.roleHexColors(for: theme, catalog: catalog)
            for (role, hex) in palette {
                let ratio = CodeThemePalette.contrastRatio(fg: hex, bg: theme.codeBackground)
                XCTAssertGreaterThanOrEqual(ratio, 4.5, "\(name).\(role.rawValue) contrast \(ratio) < 4.5")
            }
        }
    }

    func testWrapInFenceUsesLongerFenceForNestedBackticks() {
        let wrapped = CodeBlocks.wrapInFence("```js\n1\n```", language: "markdown")
        XCTAssertTrue(wrapped.hasPrefix("````markdown\n"))
        XCTAssertTrue(wrapped.hasSuffix("\n````"))
    }

    func testPastedCodeUsesMarkdownFenceLanguage() {
        XCTAssertEqual(MarkdownFence.language("javascript"), "js")
        XCTAssertEqual(MarkdownFence.language("ruby"), "rb")
        XCTAssertEqual(MarkdownFence.language("html"), "html")
        let js = "const greet = (name) => {\n  console.log(name);\n};\n"
        XCTAssertEqual(LangDetector.detect(js).fence, "js")
        XCTAssertTrue(CodeDetect.isLikelyCode(js))
        XCTAssertEqual(CodeDetect.pastedMarkdown(js)?.hasPrefix("```js\n"), true)
        XCTAssertNil(CodeDetect.pastedMarkdown("Remember to call the dentist tomorrow at 2:30 PM before the flight."))
    }
}
