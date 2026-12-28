import Foundation

enum ChromeStyle: String, Codable, CaseIterable, Identifiable {
    case liquid, blood, te, cisco, duolingo, playstation, brutalism, bento, huggingface, miro, nike
    var id: String { rawValue }
    var title: String {
        switch self {
        case .liquid: "Liquid Glass"
        case .blood: "Blood"
        case .te: "Teenage Engineering"
        case .cisco: "Cisco"
        case .duolingo: "Duolingo"
        case .playstation: "PlayStation"
        case .brutalism: "Brutalism"
        case .bento: "Bento"
        case .huggingface: "Hugging Face"
        case .miro: "Miro"
        case .nike: "Nike"
        }
    }
    /// Every design system except Liquid Glass uses the flat window.
    var flat: Bool { self != .liquid }

    /// Font, size, and spacing written into Settings when this design system is chosen.
    var editorPreset: (fontName: String, fontSize: Double, lineSpacing: Double) {
        switch self {
        case .liquid:
            #if os(macOS)
            ("System", 16, 5)
            #else
            ("System", 17, 5)
            #endif
        case .blood: ("System", 16, 5)
        case .te: ("Helvetica Neue", 16, 3)
        case .cisco: ("Helvetica Neue", 16, 9)
        case .duolingo: ("Helvetica Neue", 15, 8)
        case .playstation: ("Helvetica Neue", 18, 9)
        case .brutalism, .bento: ("System", 16, 5)
        case .huggingface: ("Menlo", 15, 8)
        case .miro: ("System", 16, 8)
        case .nike: ("Helvetica Neue", 16, 12)
        }
    }

    /// Liquid Glass owns its material and uses the Dear color pair.
    func systemPalette(dark: Bool) -> BloodPalette? {
        switch self {
        case .te: dark ? BloodTheme.teDark : BloodTheme.teLight
        case .cisco: dark ? DesignSystemTheme.ciscoDark : DesignSystemTheme.ciscoLight
        case .duolingo: dark ? DesignSystemTheme.duolingoDark : DesignSystemTheme.duolingoLight
        case .playstation: dark ? DesignSystemTheme.playstationDark : DesignSystemTheme.playstationLight
        case .brutalism: dark ? DesignSystemTheme.brutalismDark : DesignSystemTheme.brutalismLight
        case .bento: dark ? DesignSystemTheme.bentoDark : DesignSystemTheme.bentoLight
        case .huggingface: dark ? DesignSystemTheme.huggingfaceDark : DesignSystemTheme.huggingfaceLight
        case .miro: dark ? DesignSystemTheme.miroDark : DesignSystemTheme.miroLight
        case .nike: dark ? DesignSystemTheme.nikeDark : DesignSystemTheme.nikeLight
        case .blood: BloodTheme.palette(dark: dark)
        case .liquid: nil
        }
    }

    static func parse(_ raw: String?) -> ChromeStyle {
        ChromeStyle(rawValue: raw ?? "") ?? .liquid
    }
}

struct BloodPalette: Codable, Hashable {
    var id: String
    var name: String
    var isDark: Bool
    var bar: String
    var panel: String
    var editor: String
    var paper: String
    var ink: String
    var muted: String
    var line: String
    var hover: String
    var selected: String
    var accent: String
    var button: String
    var buttonText: String
    var violet: String
    var blue: String
    var green: String
    var gold: String
    var code: String
    var background: String
    var sidebar: String
    var text: String
    var secondary: String
    var heading: String
    var codeBackground: String
    var quote: String
    var link: String
    var tag: String

    func resolved(for style: ChromeStyle, accent override: String?) -> BloodPalette {
        var next = self
        if style == .cisco { next.button = "#005073" }
        if style == .nike { next.link = "#1151FF" }
        let document = next.theme.readable(accent: override)
        next.accent = document.accent
        next.button = override ?? next.button
        next.buttonText = CodeThemePalette.luminance(next.button) > 0.179 ? "#000000" : "#FFFFFF"
        next.muted = document.secondary
        next.secondary = document.secondary
        next.violet = document.code
        next.quote = document.quote
        next.link = document.link
        next.tag = document.tag
        next.hover = Self.blend(ink, into: panel, amount: 0.08)
        if style == .brutalism || style == .nike {
            next.selected = ink
        } else if style != .blood || override != nil {
            next.selected = Self.blend(next.accent, into: panel, amount: isDark ? 0.24 : 0.16)
        }
        return next
    }

    private static func blend(_ color: String, into base: String, amount: Double) -> String {
        let (r, g, b) = CodeThemePalette.hexToRGB(color)
        let (x, y, z) = CodeThemePalette.hexToRGB(base)
        func channel(_ fg: Double, _ bg: Double) -> Int { Int((bg + (fg - bg) * amount).rounded()) }
        return String(format: "#%02X%02X%02X", channel(r, x), channel(g, y), channel(b, z))
    }

    var theme: Theme {
        Theme(id: id, name: name, isDark: isDark, background: background, sidebar: sidebar, text: text,
              secondary: secondary, accent: accent, heading: heading, code: violet, codeBackground: codeBackground,
              quote: quote, link: link, tag: tag)
    }
}

enum BloodTheme {
    private struct Shared: Decodable {
        var light: BloodPalette
        var dark: BloodPalette
    }

    private static let shared: Shared = {
        let bundles = [Bundle.main, Bundle(for: BundleToken.self)]
        let url = bundles.lazy.compactMap {
            $0.url(forResource: "blood-themes", withExtension: "json")
                ?? $0.url(forResource: "blood-themes", withExtension: "json", subdirectory: "shared")
        }.first
        if let url, let data = try? Data(contentsOf: url), let decoded = try? JSONDecoder().decode(Shared.self, from: data) {
            return decoded
        }
        return Shared(light: fallbackLight, dark: fallbackDark)
    }()

    static var light: BloodPalette { shared.light }
    static var dark: BloodPalette { shared.dark }

    static func palette(dark: Bool) -> BloodPalette { dark ? darkPalette : light }
    private static var darkPalette: BloodPalette { dark }

    static func theme(dark: Bool) -> Theme { palette(dark: dark).theme }

    private final class BundleToken {}

    /// Used only if the shared palette file is missing from the bundle.
    private static let fallbackLight = BloodPalette(
        id: "blood-light", name: "Blood Light", isDark: false,
        bar: "#fbfafb", panel: "#f5f4f6", editor: "#fcfbfc", paper: "#ffffff", ink: "#26232d", muted: "#696673",
        line: "#e4e1e7", hover: "#eae7ed", selected: "#fce2e6", accent: "#c22546", button: "#d42e4e", buttonText: "#ffffff",
        violet: "#8050b5", blue: "#2366aa", green: "#147662", gold: "#ad5716", code: "#f5f4f7",
        background: "#ffffff", sidebar: "#f5f4f6", text: "#26232d", secondary: "#696673", heading: "#26232d",
        codeBackground: "#f5f4f7", quote: "#696673", link: "#2366aa", tag: "#8050b5")
    /// Teenage Engineering: warm white, true black, and the orange accent. Light and dark follow the system.
    static let teLight = BloodPalette(
        id: "te-light", name: "Teenage Engineering Light", isDark: false,
        bar: "#f5f5f5", panel: "#f5f5f5", editor: "#f5f5f5", paper: "#f5f5f5", ink: "#0f0e12", muted: "#7f7f7f",
        line: "#cccccc", hover: "#e5e5e5", selected: "#e5e5e5", accent: "#f05a24", button: "#0f0e12", buttonText: "#f5f5f5",
        violet: "#4d4d4d", blue: "#0071bb", green: "#006837", gold: "#f05a24", code: "#e5e5e5",
        background: "#f5f5f5", sidebar: "#f5f5f5", text: "#0f0e12", secondary: "#7f7f7f", heading: "#0f0e12",
        codeBackground: "#e5e5e5", quote: "#7f7f7f", link: "#0f0e12", tag: "#f05a24")
    static let teDark = BloodPalette(
        id: "te-dark", name: "Teenage Engineering Dark", isDark: true,
        bar: "#000000", panel: "#0f0e12", editor: "#000000", paper: "#0f0e12", ink: "#f5f5f5", muted: "#b2b2b2",
        line: "#272727", hover: "#272727", selected: "#272727", accent: "#f05a24", button: "#f5f5f5", buttonText: "#0f0e12",
        violet: "#b2b2b2", blue: "#0071bb", green: "#006837", gold: "#f05a24", code: "#0f0e12",
        background: "#000000", sidebar: "#0f0e12", text: "#f5f5f5", secondary: "#b2b2b2", heading: "#f5f5f5",
        codeBackground: "#0f0e12", quote: "#b2b2b2", link: "#f5f5f5", tag: "#f05a24")

    private static let fallbackDark = BloodPalette(
        id: "blood-dark", name: "Blood Dark", isDark: true,
        bar: "#1c1b21", panel: "#19181e", editor: "#1e1d24", paper: "#222128", ink: "#eeeaf1", muted: "#aaa6b5",
        line: "#35333e", hover: "#34323d", selected: "#462732", accent: "#ff718b", button: "#cc3452", buttonText: "#ffffff",
        violet: "#c6a0ff", blue: "#88bcff", green: "#7ddac0", gold: "#ffbe85", code: "#19181f",
        background: "#222128", sidebar: "#19181e", text: "#eeeaf1", secondary: "#aaa6b5", heading: "#eeeaf1",
        codeBackground: "#19181f", quote: "#aaa6b5", link: "#88bcff", tag: "#c6a0ff")
}

/// Light and dark foundations from the Design-Systems specs.
enum DesignSystemTheme {
    static let ciscoLight = make("cisco-light", "Cisco Light", false, canvas: "#e8ebf1", panel: "#ffffff", text: "#0f1720", muted: "#58585b", accent: "#049fd9", line: "#9e9ea2")
    static let ciscoDark = make("cisco-dark", "Cisco Dark", true, canvas: "#0f1720", panel: "#1b2530", text: "#e8ebf1", muted: "#9e9ea2", accent: "#049fd9", line: "#58585b")
    static let duolingoLight = make("duolingo-light", "Duolingo Light", false, canvas: "#ffffff", panel: "#f7f7f7", text: "#3c3c3c", muted: "#777777", accent: "#58cc02", line: "#e5e5e5")
    static let duolingoDark = make("duolingo-dark", "Duolingo Dark", true, canvas: "#1b1b1b", panel: "#262626", text: "#f7f7f7", muted: "#afafaf", accent: "#58cc02", line: "#3c3c3c")
    static let playstationLight = make("playstation-light", "PlayStation Light", false, canvas: "#ffffff", panel: "#f5f7fa", text: "#1f1f1f", muted: "#6b6b6b", accent: "#0070cc", line: "#f3f3f3")
    static let playstationDark = make("playstation-dark", "PlayStation Dark", true, canvas: "#000000", panel: "#121314", text: "#ffffff", muted: "#cccccc", accent: "#0070cc", line: "#1f1f1f")
    static let brutalismLight = make("brutalism-light", "Brutalism Light", false, canvas: "#ffffff", panel: "#ffffff", text: "#111827", muted: "#111827", accent: "#dd614c", line: "#111827")
    static let brutalismDark = make("brutalism-dark", "Brutalism Dark", true, canvas: "#111827", panel: "#111827", text: "#ffffff", muted: "#daa144", accent: "#dd614c", line: "#ffffff")
    static let bentoLight = make("bento-light", "Bento Light", false, canvas: "#fff5e6", panel: "#fad4c0", text: "#111827", muted: "#80a1c1", accent: "#80a1c1", line: "#fad4c0")
    static let bentoDark = make("bento-dark", "Bento Dark", true, canvas: "#1c1917", panel: "#292524", text: "#fff5e6", muted: "#80a1c1", accent: "#fad4c0", line: "#44403c")
    static let huggingfaceLight = make("huggingface-light", "Hugging Face Light", false, canvas: "#fafafa", panel: "#ffffff", text: "#0d1117", muted: "#6b7280", accent: "#ffd21e", line: "#e5e7eb")
    static let huggingfaceDark = make("huggingface-dark", "Hugging Face Dark", true, canvas: "#0d1117", panel: "#161b22", text: "#f9fafb", muted: "#6b7280", accent: "#ffd21e", line: "#30363d")
    static let miroLight = make("miro-light", "Miro Light", false, canvas: "#ffffff", panel: "#ffffff", text: "#1c1c1e", muted: "#555a6a", accent: "#5b76fe", line: "#c7cad5")
    static let miroDark = make("miro-dark", "Miro Dark", true, canvas: "#1c1c1e", panel: "#2a2a2e", text: "#ffffff", muted: "#a5a8b5", accent: "#5b76fe", line: "#555a6a")
    static let nikeLight = make("nike-light", "Nike Light", false, canvas: "#ffffff", panel: "#f5f5f5", text: "#111111", muted: "#707072", accent: "#111111", line: "#cacacb")
    static let nikeDark = make("nike-dark", "Nike Dark", true, canvas: "#111111", panel: "#1f1f21", text: "#ffffff", muted: "#9e9ea0", accent: "#ffffff", line: "#39393b")

    private static func make(_ id: String, _ name: String, _ dark: Bool, canvas: String, panel: String, text: String, muted: String, accent: String, line: String) -> BloodPalette {
        BloodPalette(
            id: id, name: name, isDark: dark,
            bar: canvas, panel: panel, editor: canvas, paper: canvas, ink: text, muted: muted,
            line: line, hover: panel, selected: accent, accent: accent, button: accent, buttonText: dark ? canvas : "#ffffff",
            violet: accent, blue: accent, green: "#16a34a", gold: "#d97706", code: panel,
            background: canvas, sidebar: panel, text: text, secondary: muted, heading: text,
            codeBackground: panel, quote: muted, link: accent, tag: accent)
    }
}

