import Foundation

/// The active system always uses the top-level fields, including on older clients.
/// Only inactive systems need an entry in typographyBySystem.
struct EditorTypography: Codable, Equatable {
    static let fonts = ["System", "Serif", "Mono", "Avenir Next", "Helvetica Neue", "Georgia", "Palatino", "Menlo"]
    let fontName: String
    let fontSize: Double
    let lineSpacing: Double

    var isValid: Bool {
        Self.fonts.contains(fontName) && (11...28).contains(fontSize) && (0...14).contains(lineSpacing)
    }

    func switching(from current: String, to next: String, saved: inout [String: Self], preset: Self) -> Self {
        guard current != next else { return self }
        saved[current] = self
        return saved.removeValue(forKey: next) ?? preset
    }

    static func validAccent(_ hex: String) -> Bool {
        hex.utf8.count == 7 && hex.first == "#" && hex.dropFirst().allSatisfy { $0.isASCII && $0.isHexDigit }
    }
}
