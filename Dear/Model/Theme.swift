import SwiftUI
#if canImport(AppKit)
import AppKit
typealias PlatformColor = NSColor
typealias PlatformFont = NSFont
#else
import UIKit
typealias PlatformColor = UIColor
typealias PlatformFont = UIFont
#endif

extension PlatformColor {
    convenience init(hex: String) {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        self.init(red: CGFloat((v >> 16) & 255) / 255,
                  green: CGFloat((v >> 8) & 255) / 255,
                  blue: CGFloat(v & 255) / 255, alpha: 1)
    }
}

extension Color {
    init(hex: String) { self.init(PlatformColor(hex: hex)) }

    var hexString: String {
        let (r, g, b, _) = rgba
        return String(format: "#%02X%02X%02X", Int(r * 255 + 0.5), Int(g * 255 + 0.5), Int(b * 255 + 0.5))
    }

    /// Near-black on a light color, near-white on a dark one.
    var contrastingInk: Color {
        let (r, g, b, _) = rgba
        let luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b
        return luminance > 0.62 ? Color(hex: "111111") : Color(hex: "F4F4F0")
    }

    private var rgba: (CGFloat, CGFloat, CGFloat, CGFloat) {
        #if canImport(AppKit)
        let c = NSColor(self).usingColorSpace(.sRGB) ?? .black
        #else
        let c = UIColor(self)
        #endif
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getRed(&r, green: &g, blue: &b, alpha: &a)
        return (r, g, b, a)
    }
}

struct Theme: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var isDark: Bool
    var background: String
    var sidebar: String
    var text: String
    var secondary: String
    var accent: String
    var heading: String
    var code: String
    var codeBackground: String
    var quote: String
    var link: String
    var tag: String
    var isCustom: Bool = false

    var backgroundColor: Color { Color(hex: background) }
    var sidebarColor: Color { Color(hex: sidebar) }
    var textColor: Color { Color(hex: text) }
    var secondaryColor: Color { Color(hex: secondary) }
    var accentColor: Color { Color(hex: accent) }
}

extension Theme {
    static let dearLight = Theme(id: "dear-light", name: "Dear Light", isDark: false,
        background: "#FBFAF7", sidebar: "#F4F1EB", text: "#2A2826", secondary: "#7A746C", accent: "#5B6CFF",
        heading: "#2A2826", code: "#7C4DFF", codeBackground: "#F3EEF8", quote: "#6E675F", link: "#3D5BD9", tag: "#7A5EA7")
    static let dearDark = Theme(id: "dear-dark", name: "Dear Dark", isDark: true,
        background: "#1C1A24", sidebar: "#16141E", text: "#F4F0EA", secondary: "#A39C94", accent: "#9AA6FF",
        heading: "#F4F0EA", code: "#D4B4FF", codeBackground: "#2A2636", quote: "#C8C0B6", link: "#A8B6FF", tag: "#E2B6F0")
    static let paper = Theme(id: "paper", name: "Paper", isDark: false,
        background: "#FFFFFF", sidebar: "#F4F4F5", text: "#1C1C1E", secondary: "#8E8E93", accent: "#007AFF",
        heading: "#000000", code: "#C7254E", codeBackground: "#F2F2F4", quote: "#6C6C70", link: "#007AFF", tag: "#AF52DE")
    static let solarizedLight = Theme(id: "solarized-light", name: "Solarized Light", isDark: false,
        background: "#FDF6E3", sidebar: "#EEE8D5", text: "#586E75", secondary: "#93A1A1", accent: "#CB4B16",
        heading: "#B58900", code: "#2AA198", codeBackground: "#EEE8D5", quote: "#839496", link: "#268BD2", tag: "#6C71C4")
    static let solarizedDark = Theme(id: "solarized-dark", name: "Solarized Dark", isDark: true,
        background: "#002B36", sidebar: "#00212B", text: "#93A1A1", secondary: "#586E75", accent: "#CB4B16",
        heading: "#B58900", code: "#2AA198", codeBackground: "#073642", quote: "#839496", link: "#268BD2", tag: "#6C71C4")
    static let dracula = Theme(id: "dracula", name: "Dracula", isDark: true,
        background: "#282A36", sidebar: "#21222C", text: "#F8F8F2", secondary: "#6272A4", accent: "#FF79C6",
        heading: "#BD93F9", code: "#50FA7B", codeBackground: "#343746", quote: "#8B9BC9", link: "#8BE9FD", tag: "#FFB86C")
    static let nord = Theme(id: "nord", name: "Nord", isDark: true,
        background: "#2E3440", sidebar: "#272C36", text: "#D8DEE9", secondary: "#7B88A1", accent: "#88C0D0",
        heading: "#81A1C1", code: "#A3BE8C", codeBackground: "#3B4252", quote: "#9AA5BB", link: "#88C0D0", tag: "#B48EAD")
    static let forest = Theme(id: "forest", name: "Forest", isDark: true,
        background: "#1B241E", sidebar: "#151C17", text: "#DCE5DA", secondary: "#7F917F", accent: "#8FBF6A",
        heading: "#B5D98F", code: "#E0C27A", codeBackground: "#243028", quote: "#9BAE9A", link: "#7FC4B0", tag: "#D49A6A")
    static let midnight = Theme(id: "midnight", name: "Midnight", isDark: true,
        background: "#0D1117", sidebar: "#090C10", text: "#C9D1D9", secondary: "#6E7681", accent: "#58A6FF",
        heading: "#79C0FF", code: "#FFA657", codeBackground: "#161B22", quote: "#8B949E", link: "#58A6FF", tag: "#D2A8FF")

    static let builtIn: [Theme] = [dearLight, dearDark, paper, solarizedLight, solarizedDark, dracula, nord, forest, midnight]
}

private struct ThemeKey: EnvironmentKey { static let defaultValue = Theme.dearLight }
private struct ChromeStyleKey: EnvironmentKey { static let defaultValue = ChromeStyle.liquid }
private struct BloodPaletteKey: EnvironmentKey { static let defaultValue = BloodTheme.light }
extension EnvironmentValues {
    var dearTheme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
    var dearChrome: ChromeStyle {
        get { self[ChromeStyleKey.self] }
        set { self[ChromeStyleKey.self] = newValue }
    }
    var bloodPalette: BloodPalette {
        get { self[BloodPaletteKey.self] }
        set { self[BloodPaletteKey.self] = newValue }
    }
}

/// Order of dated note lists.
enum SortDirection: String, CaseIterable, Identifiable {
    case newestFirst, oldestFirst
    var id: String { rawValue }
    var title: String { self == .newestFirst ? "Newest first" : "Oldest first" }
}

/// User-facing editor and appearance settings. Synced across devices with iCloud key-value storage when available.
@MainActor @Observable
final class AppSettings {
    static let systemThemeID = "system"
    nonisolated static let fontChoices = ["System", "Serif", "Mono", "Avenir Next", "Helvetica Neue", "Georgia", "Palatino", "Menlo"]

    var themeID: String { didSet { persist() } }
    var chromeStyle: ChromeStyle {
        didSet {
            if !applyingRemote, chromeStyle != oldValue { applyEditorPreset() }
            persist()
        }
    }
    var sectionOpacity: Double { didSet { persist() } }
    var opacityScope: OpacityScope { didSet { persist() } }
    var customThemes: [Theme] { didSet { persist() } }
    var fontName: String { didSet { persist() } }
    var fontSize: Double { didSet { persist() } }
    var lineSpacing: Double { didSet { persist() } }
    /// Canonical Lucide icon IDs keyed by folder path (synced across macOS, iOS, and Web via `DearAppearance`).
    var folderIcons: [String: String] { didSet { persist() } }
    /// Folders the user created, including ones that do not hold a note yet.
    var userFolders: [String] { didSet { persist() } }
    var localIntegrationFolders: [String] = []
    var syncedIntegrationFolders: [String] = []
    var retiredIntegrationFolders: Set<String> = UserDefaults.standard.stringArray(forKey: "retiredIntegrationFolders").map(Set.init) ?? [] {
        didSet { UserDefaults.standard.set(Array(retiredIntegrationFolders), forKey: "retiredIntegrationFolders") }
    }

    // Note lists and organization (this device only).
    var sortDirection: SortDirection { didSet { UserDefaults.standard.set(sortDirection.rawValue, forKey: "sortDirection") } }
    var cleanEmptyNotes: Bool { didSet { UserDefaults.standard.set(cleanEmptyNotes, forKey: "cleanEmptyNotes") } }
    var autoArchive: Bool { didSet { UserDefaults.standard.set(autoArchive, forKey: "autoArchive") } }
    var archiveAfterMonths: Int { didSet { UserDefaults.standard.set(archiveAfterMonths, forKey: "archiveAfterMonths") } }
    var organizeOnStartup: Bool { didSet { UserDefaults.standard.set(organizeOnStartup, forKey: "organizeOnStartup") } }
    static let archiveChoices = [3, 6, 12, 24, 36, 60]

    @ObservationIgnored private let kv = NSUbiquitousKeyValueStore.default
    @ObservationIgnored private var applyingRemote = false
    @ObservationIgnored var useCloudAppearance = false

    init() {
        let d = UserDefaults.standard
        let kv = NSUbiquitousKeyValueStore.default
        let migrated = d.string(forKey: "dear.cloudAppearanceOwner") != nil
        func string(_ k: String) -> String? { migrated ? d.string(forKey: k) : kv.string(forKey: k) ?? d.string(forKey: k) }
        func double(_ k: String) -> Double? { (migrated ? d.object(forKey: k) : kv.object(forKey: k) ?? d.object(forKey: k)) as? Double }
        themeID = string("themeID") ?? Self.systemThemeID
        chromeStyle = ChromeStyle.parse(string("chromeStyle"))
        let storedOpacity = double("sectionOpacity") ?? SectionOpacity.defaultPercent
        sectionOpacity = SectionOpacity.isValid(storedOpacity) ? storedOpacity : SectionOpacity.defaultPercent
        opacityScope = OpacityScope.parse(string("opacityScope"))
        fontName = string("fontName") ?? "System"
        #if os(macOS)
        let defaultSize = 16.0
        #else
        let defaultSize = 17.0
        #endif
        fontSize = double("fontSize") ?? defaultSize
        lineSpacing = double("lineSpacing") ?? 5
        sortDirection = d.string(forKey: "sortDirection").flatMap(SortDirection.init) ?? .newestFirst
        cleanEmptyNotes = d.object(forKey: "cleanEmptyNotes") as? Bool ?? true
        // Off until turned on: until Dear has seen which notes you open, "unread" can only mean "not edited".
        autoArchive = d.object(forKey: "autoArchive") as? Bool ?? false
        archiveAfterMonths = d.object(forKey: "archiveAfterMonths") as? Int ?? 24
        organizeOnStartup = d.object(forKey: "organizeOnStartup") as? Bool ?? true
        if let data = (migrated ? d.data(forKey: "customThemes") : kv.data(forKey: "customThemes") ?? d.data(forKey: "customThemes")),
           let t = try? JSONDecoder().decode([Theme].self, from: data) { customThemes = t } else { customThemes = [] }
        if let data = (migrated ? d.data(forKey: "folderIcons") : kv.data(forKey: "folderIcons") ?? d.data(forKey: "folderIcons")),
           let map = try? JSONDecoder().decode([String: String].self, from: data) { folderIcons = map } else { folderIcons = [:] }
        if let data = (migrated ? d.data(forKey: "userFolders") : kv.data(forKey: "userFolders") ?? d.data(forKey: "userFolders")),
           let names = try? JSONDecoder().decode([String].self, from: data) { userFolders = names } else { userFolders = [] }
        useCloudAppearance = migrated
        kv.synchronize()
        NotificationCenter.default.addObserver(forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
                                               object: kv, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.pullRemote() } }
    }

    private func persist() {
        guard !applyingRemote else { return }
        let d = UserDefaults.standard
        let themes = try? JSONEncoder().encode(customThemes)
        let icons = try? JSONEncoder().encode(folderIcons)
        let namedFolders = try? JSONEncoder().encode(userFolders)
        for store in useCloudAppearance ? [d as AnyObject] : [d as AnyObject, kv] {
            if let s = store as? UserDefaults {
                s.set(themeID, forKey: "themeID"); s.set(chromeStyle.rawValue, forKey: "chromeStyle"); s.set(fontName, forKey: "fontName")
                s.set(fontSize, forKey: "fontSize"); s.set(lineSpacing, forKey: "lineSpacing")
                s.set(sectionOpacity, forKey: "sectionOpacity"); s.set(opacityScope.rawValue, forKey: "opacityScope")
                s.set(themes, forKey: "customThemes"); s.set(icons, forKey: "folderIcons")
                s.set(namedFolders, forKey: "userFolders")
            } else if let s = store as? NSUbiquitousKeyValueStore {
                s.set(themeID, forKey: "themeID"); s.set(chromeStyle.rawValue, forKey: "chromeStyle"); s.set(fontName, forKey: "fontName")
                s.set(fontSize, forKey: "fontSize"); s.set(lineSpacing, forKey: "lineSpacing")
                s.set(sectionOpacity, forKey: "sectionOpacity"); s.set(opacityScope.rawValue, forKey: "opacityScope")
                s.set(themes, forKey: "customThemes"); s.set(icons, forKey: "folderIcons")
                s.set(namedFolders, forKey: "userFolders")
            }
        }
    }

    private func pullRemote() {
        guard !useCloudAppearance else { return }
        applyingRemote = true
        defer { applyingRemote = false }
        if let v = kv.string(forKey: "themeID") { themeID = v }
        if kv.object(forKey: "chromeStyle") != nil { chromeStyle = ChromeStyle.parse(kv.string(forKey: "chromeStyle")) }
        if let v = kv.object(forKey: "sectionOpacity") as? Double, SectionOpacity.isValid(v) { sectionOpacity = v }
        if kv.object(forKey: "opacityScope") != nil { opacityScope = OpacityScope.parse(kv.string(forKey: "opacityScope")) }
        if let v = kv.string(forKey: "fontName") { fontName = v }
        if let v = kv.object(forKey: "fontSize") as? Double { fontSize = v }
        if let v = kv.object(forKey: "lineSpacing") as? Double { lineSpacing = v }
        if let data = kv.data(forKey: "customThemes"), let t = try? JSONDecoder().decode([Theme].self, from: data) { customThemes = t }
        if let data = kv.data(forKey: "folderIcons"), let map = try? JSONDecoder().decode([String: String].self, from: data) { folderIcons = map }
        if let data = kv.data(forKey: "userFolders"), let names = try? JSONDecoder().decode([String].self, from: data) { userFolders = names }
    }

    var editorAppearance: EditorAppearance {
        EditorAppearance(themeID: themeID, customThemes: customThemes, fontName: fontName, fontSize: fontSize, lineSpacing: lineSpacing, folderIcons: folderIcons, integrationFolders: publishedIntegrationFolders, userFolders: userFolders.filter { !NoteStore.isReservedFolder($0) }, chromeStyle: chromeStyle.rawValue, sectionOpacity: sectionOpacity, opacityScope: opacityScope.rawValue)
    }

    func applyEditorAppearance(_ value: EditorAppearance) {
        let wasMigrated = useCloudAppearance
        useCloudAppearance = true
        if editorAppearance == value {
            if !wasMigrated { persist() }
            return
        }
        applyingRemote = true
        themeID = value.themeID
        chromeStyle = ChromeStyle.parse(value.chromeStyle)
        sectionOpacity = SectionOpacity.isValid(value.sectionOpacity) ? value.sectionOpacity : SectionOpacity.defaultPercent
        opacityScope = OpacityScope.parse(value.opacityScope)
        customThemes = value.customThemes
        fontName = value.fontName
        fontSize = value.fontSize
        lineSpacing = value.lineSpacing
        folderIcons = value.folderIcons
        userFolders = value.userFolders
        syncedIntegrationFolders = value.integrationFolders
        applyingRemote = false
        persist()
    }

    var publishedIntegrationFolders: [String] {
        Array(Set(syncedIntegrationFolders).union(localIntegrationFolders).subtracting(retiredIntegrationFolders)).sorted()
    }

    var excludedIntegrationFolders: Set<String> { Set(publishedIntegrationFolders) }

    func setLocalIntegrationFolders(_ folders: [String]) {
        let next = folders.filter { !$0.isEmpty }.sorted()
        if next != localIntegrationFolders { localIntegrationFolders = next }
    }

    func retireIntegrationFolder(_ folder: String) {
        guard !folder.isEmpty else { return }
        retiredIntegrationFolders.insert(folder)
        localIntegrationFolders.removeAll { $0 == folder }
    }

    func icon(for folder: String) -> String {
        FolderIcons.resolve(folder: folder, overrides: folderIcons)
    }

    func addUserFolder(_ name: String) {
        guard let clean = NoteStore.folderName(name) else { return }
        if userFolders.contains(where: { $0.caseInsensitiveCompare(clean) == .orderedSame }) { return }
        userFolders.append(clean)
        userFolders.sort { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    func setFolderIcon(_ iconID: String?, for folder: String) {
        let trimmed = folder.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let iconID, FolderIcons.isValidID(iconID) {
            if folderIcons[trimmed] != iconID { folderIcons[trimmed] = iconID }
        } else {
            folderIcons.removeValue(forKey: trimmed)
        }
    }

    var allThemes: [Theme] { Theme.builtIn + customThemes }

    func resolved(_ scheme: ColorScheme) -> Theme {
        if themeID == Self.systemThemeID {
            if chromeStyle == .te { return (scheme == .dark ? BloodTheme.teDark : BloodTheme.teLight).theme }
            return scheme == .dark ? .dearDark : .dearLight
        }
        return allThemes.first { $0.id == themeID } ?? .dearLight
    }

    private func applyEditorPreset() {
        let preset = chromeStyle.editorPreset
        fontName = preset.fontName
        fontSize = preset.fontSize
        lineSpacing = preset.lineSpacing
    }

    func bloodDark(_ scheme: ColorScheme) -> Bool {
        if themeID == Self.systemThemeID { return scheme == .dark }
        return (allThemes.first { $0.id == themeID } ?? .dearLight).isDark
    }

    func bloodPalette(_ scheme: ColorScheme) -> BloodPalette {
        let theme = resolved(scheme)
        if chromeStyle == .te, themeID == Self.systemThemeID {
            return theme.isDark ? BloodTheme.teDark : BloodTheme.teLight
        }
        let base = chromeStyle == .te
            ? (theme.isDark ? BloodTheme.teDark : BloodTheme.teLight)
            : BloodTheme.palette(dark: theme.isDark)
        return chromeStyle.flat ? base.following(theme) : base
    }

    func duplicate(_ theme: Theme) {
        var t = theme
        t.id = "custom-" + UUID().uuidString.prefix(8)
        t.name = theme.name + " Copy"
        t.isCustom = true
        customThemes.append(t)
        themeID = t.id
    }

    func update(_ theme: Theme) {
        if let i = customThemes.firstIndex(where: { $0.id == theme.id }) { customThemes[i] = theme }
    }

    func deleteCustom(_ theme: Theme) {
        customThemes.removeAll { $0.id == theme.id }
        if themeID == theme.id { themeID = Self.systemThemeID }
    }
}
