import Foundation

/// Pure-Foundation WCAG contrast math and syntax role palette derivation (shared by app and DearTests).
enum CodeThemePalette {
    struct ThemeColors: Sendable {
        let isDark: Bool
        let text: String
        let secondary: String
        let accent: String
        let heading: String
        let code: String
        let codeBackground: String
        let quote: String
        let link: String
        let tag: String

        func hex(forField field: String) -> String {
            switch field {
            case "accent": return accent
            case "tag": return tag
            case "link": return link
            case "secondary": return secondary
            case "code": return code
            case "heading": return heading
            case "quote": return quote
            default: return text
            }
        }
    }

    static func hexToRGB(_ hex: String) -> (Double, Double, Double) {
        let clean = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var value: UInt64 = 0
        Scanner(string: clean).scanHexInt64(&value)
        return (
            Double((value >> 16) & 255),
            Double((value >> 8) & 255),
            Double(value & 255)
        )
    }

    static func luminance(_ hex: String) -> Double {
        let (r, g, b) = hexToRGB(hex)
        func channel(_ v: Double) -> Double {
            let s = v / 255.0
            return s <= 0.03928 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b)
    }

    static func contrastRatio(fg: String, bg: String) -> Double {
        let l1 = luminance(fg)
        let l2 = luminance(bg)
        let hi = max(l1, l2)
        let lo = min(l1, l2)
        return (hi + 0.05) / (lo + 0.05)
    }

    static func adjustForContrast(fg: String, bg: String, isDark: Bool, minRatio: Double = 4.5) -> String {
        if contrastRatio(fg: fg, bg: bg) >= minRatio { return fg }
        let (r, g, b) = hexToRGB(fg)
        let target: Double = isDark ? 255.0 : 0.0
        for step in 1...20 {
            let t = Double(step) / 20.0
            let nr = Int((r + (target - r) * t).rounded())
            let ng = Int((g + (target - g) * t).rounded())
            let nb = Int((b + (target - b) * t).rounded())
            let candidate = String(format: "#%02X%02X%02X", nr, ng, nb)
            if contrastRatio(fg: candidate, bg: bg) >= minRatio { return candidate }
        }
        return isDark ? "#F4F4F0" : "#111111"
    }

    static func roleHexColors(for theme: ThemeColors, catalog: CodeCatalog = .shared) -> [CodeRole: String] {
        var result: [CodeRole: String] = [:]
        for role in CodeRole.allCases {
            let field = catalog.roleThemeFields[role] ?? "text"
            let raw = theme.hex(forField: field)
            result[role] = adjustForContrast(fg: raw, bg: theme.codeBackground, isDark: theme.isDark, minRatio: 4.5)
        }
        return result
    }
}
