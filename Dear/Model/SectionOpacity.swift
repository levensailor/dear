import Foundation

/// How much of a section's fill is drawn. Text, icons, and controls stay fully opaque.
enum SectionOpacity {
    static let minimum = 20.0
    static let maximum = 100.0
    static let step = 5.0
    static let defaultPercent = 100.0

    static func isValid(_ value: Double) -> Bool {
        guard value.isFinite, value >= minimum, value <= maximum else { return false }
        let remainder = (value - minimum).truncatingRemainder(dividingBy: step)
        return abs(remainder) < 0.001 || abs(remainder - step) < 0.001
    }

    /// Missing values load as 100%. Out-of-range values stay as written so `isValid` can reject them.
    static func stored(_ value: Double?) -> Double {
        value ?? defaultPercent
    }

    /// 0...1 fill, forced to 1 when Reduce Transparency is on.
    /// Menu only keeps the content pane solid and fades the menu, submenu, and window chrome.
    static func factor(percent: Double, scope: OpacityScope, pane: SectionPane, reduceTransparency: Bool) -> Double {
        if reduceTransparency { return 1 }
        guard isValid(percent) else { return 1 }
        if scope == .menus && pane == .editor { return 1 }
        return percent / 100
    }
}

enum OpacityScope: String, CaseIterable, Identifiable, Codable {
    case full, menus
    var id: String { rawValue }
    var title: String { self == .full ? "Full app" : "Menu only" }

    static func parse(_ raw: String?) -> OpacityScope {
        raw == OpacityScope.menus.rawValue ? .menus : .full
    }

    static func isKnown(_ raw: String) -> Bool {
        raw == OpacityScope.full.rawValue || raw == OpacityScope.menus.rawValue
    }
}

enum SectionPane {
    case sidebar, list, editor
}

/// The opacity fields of an appearance payload. Older records without them load as 100% and Full app.
struct AppearanceOpacityFields: Codable, Equatable {
    var sectionOpacity: Double
    var opacityScope: String

    enum CodingKeys: String, CodingKey {
        case sectionOpacity, opacityScope
    }

    init(sectionOpacity: Double = SectionOpacity.defaultPercent, opacityScope: String = OpacityScope.full.rawValue) {
        self.sectionOpacity = sectionOpacity
        self.opacityScope = opacityScope
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sectionOpacity = SectionOpacity.stored(try c.decodeIfPresent(Double.self, forKey: .sectionOpacity))
        opacityScope = try c.decodeIfPresent(String.self, forKey: .opacityScope) ?? OpacityScope.full.rawValue
    }

    var isValid: Bool {
        SectionOpacity.isValid(sectionOpacity) && OpacityScope.isKnown(opacityScope)
    }
}
