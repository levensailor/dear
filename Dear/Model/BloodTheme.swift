import Foundation

enum ChromeStyle: String, Codable, CaseIterable, Identifiable {
    case liquid, blood
    var id: String { rawValue }
    var title: String { self == .blood ? "Blood" : "Liquid Glass" }

    static func parse(_ raw: String?) -> ChromeStyle {
        raw == ChromeStyle.blood.rawValue ? .blood : .liquid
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
    private static let fallbackDark = BloodPalette(
        id: "blood-dark", name: "Blood Dark", isDark: true,
        bar: "#1c1b21", panel: "#19181e", editor: "#1e1d24", paper: "#222128", ink: "#eeeaf1", muted: "#aaa6b5",
        line: "#35333e", hover: "#34323d", selected: "#462732", accent: "#ff718b", button: "#cc3452", buttonText: "#ffffff",
        violet: "#c6a0ff", blue: "#88bcff", green: "#7ddac0", gold: "#ffbe85", code: "#19181f",
        background: "#222128", sidebar: "#19181e", text: "#eeeaf1", secondary: "#aaa6b5", heading: "#eeeaf1",
        codeBackground: "#19181f", quote: "#aaa6b5", link: "#88bcff", tag: "#c6a0ff")
}

