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
        func byte(_ component: CGFloat) -> Int { Int((min(1, max(0, component)) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(r), byte(g), byte(b))
    }

    /// Choose the higher contrast polarity, including for mid-tone custom accents.
    var contrastingInk: Color {
        CodeThemePalette.luminance(hexString) > 0.179 ? .black : .white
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
    var accentInk: Color {
        Color(hex: CodeThemePalette.adjustForContrast(fg: accent, bg: background, isDark: isDark))
    }

    func readable(accent override: String?) -> Self {
        var next = self
        next.accent = override ?? accent
        func ink(_ value: String, on fill: String) -> String {
            CodeThemePalette.adjustForContrast(fg: value, bg: fill, isDark: isDark)
        }
        next.secondary = ink(ink(secondary, on: background), on: sidebar)
        next.code = ink(code, on: codeBackground)
        next.quote = ink(quote, on: background)
        next.link = ink(override ?? link, on: background)
        next.tag = ink(override ?? tag, on: background)
        return next
    }
}

extension Theme {
    static let dearLight = Theme(id: "dear-light", name: "Dear Light", isDark: false,
        background: "#FBFAF7", sidebar: "#F4F1EB", text: "#2A2826", secondary: "#7A746C", accent: "#5B6CFF",
        heading: "#2A2826", code: "#7C4DFF", codeBackground: "#F3EEF8", quote: "#6E675F", link: "#3D5BD9", tag: "#7A5EA7")
    static let dearDark = Theme(id: "dear-dark", name: "Dear Dark", isDark: true,
        background: "#1C1A24", sidebar: "#16141E", text: "#F4F0EA", secondary: "#A39C94", accent: "#9AA6FF",
        heading: "#F4F0EA", code: "#D4B4FF", codeBackground: "#2A2636", quote: "#C8C0B6", link: "#A8B6FF", tag: "#E2B6F0")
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
    nonisolated static let fontChoices = EditorTypography.fonts

    var accentColor: String? { didSet { persist() } }
    private var typographyBySystem: [String: EditorTypography] = [:]
    var chromeStyle: ChromeStyle {
        didSet {
            guard !applyingRemote, chromeStyle != oldValue else { return }
            let preset = chromeStyle.editorPreset
            let current = EditorTypography(fontName: fontName, fontSize: fontSize, lineSpacing: lineSpacing)
            let next = current.switching(from: oldValue.rawValue, to: chromeStyle.rawValue, saved: &typographyBySystem,
                                         preset: EditorTypography(fontName: preset.fontName, fontSize: preset.fontSize, lineSpacing: preset.lineSpacing))
            applyingRemote = true
            fontName = next.fontName
            fontSize = next.fontSize
            lineSpacing = next.lineSpacing
            applyingRemote = false
            persist()
        }
    }
    var sectionOpacity: Double { didSet { persist() } }
    var opacityScope: OpacityScope { didSet { persist() } }
    private var customThemes: [Theme] // Inert legacy data, preserved for older clients.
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
        accentColor = string("accentColor").flatMap { EditorTypography.validAccent($0) ? $0 : nil }
        if let data = migrated ? d.data(forKey: "typographyBySystem") : kv.data(forKey: "typographyBySystem") ?? d.data(forKey: "typographyBySystem") {
            typographyBySystem = Self.decodeTypography(data)
        }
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
        let saved = try? JSONEncoder().encode(typographyBySystem)
        let themes = try? JSONEncoder().encode(customThemes)
        let icons = try? JSONEncoder().encode(folderIcons)
        let namedFolders = try? JSONEncoder().encode(userFolders)
        for store in useCloudAppearance ? [d as AnyObject] : [d as AnyObject, kv] {
            if let s = store as? UserDefaults {
                s.set(accentColor ?? "", forKey: "accentColor"); s.set(saved, forKey: "typographyBySystem")
                s.set(chromeStyle.rawValue, forKey: "chromeStyle"); s.set(fontName, forKey: "fontName")
                s.set(fontSize, forKey: "fontSize"); s.set(lineSpacing, forKey: "lineSpacing")
                s.set(sectionOpacity, forKey: "sectionOpacity"); s.set(opacityScope.rawValue, forKey: "opacityScope")
                s.set(themes, forKey: "customThemes"); s.set(icons, forKey: "folderIcons")
                s.set(namedFolders, forKey: "userFolders")
            } else if let s = store as? NSUbiquitousKeyValueStore {
                s.set(accentColor ?? "", forKey: "accentColor"); s.set(saved, forKey: "typographyBySystem")
                s.set(chromeStyle.rawValue, forKey: "chromeStyle"); s.set(fontName, forKey: "fontName")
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
        if let v = kv.string(forKey: "accentColor") { accentColor = EditorTypography.validAccent(v) ? v : nil }
        if let data = kv.data(forKey: "typographyBySystem") { typographyBySystem = Self.decodeTypography(data) }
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
        EditorAppearance(customThemes: customThemes, accentColor: accentColor, typographyBySystem: typographyBySystem, fontName: fontName, fontSize: fontSize, lineSpacing: lineSpacing, folderIcons: folderIcons, integrationFolders: publishedIntegrationFolders, userFolders: userFolders.filter { !NoteStore.isReservedFolder($0) }, chromeStyle: chromeStyle.rawValue, sectionOpacity: sectionOpacity, opacityScope: opacityScope.rawValue)
    }

    func applyEditorAppearance(_ value: EditorAppearance) {
        let wasMigrated = useCloudAppearance
        useCloudAppearance = true
        if editorAppearance == value {
            if !wasMigrated { persist() }
            return
        }
        applyingRemote = true
        accentColor = value.accentColor
        typographyBySystem = value.typographyBySystem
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

    private static func decodeTypography(_ data: Data) -> [String: EditorTypography] {
        let saved = try? JSONDecoder().decode([String: EditorTypography].self, from: data)
        return saved?.filter { ChromeStyle(rawValue: $0.key) != nil && $0.value.isValid } ?? [:]
    }

    func resolved(_ scheme: ColorScheme) -> Theme {
        if chromeStyle.flat { return bloodPalette(scheme).theme }
        return (scheme == .dark ? Theme.dearDark : Theme.dearLight).readable(accent: accentColor)
    }

    func resetTypography() {
        let preset = chromeStyle.editorPreset
        applyingRemote = true
        fontName = preset.fontName
        fontSize = preset.fontSize
        lineSpacing = preset.lineSpacing
        applyingRemote = false
        persist()
    }

    func bloodPalette(_ scheme: ColorScheme) -> BloodPalette {
        guard let base = chromeStyle.systemPalette(dark: scheme == .dark) else { return BloodTheme.palette(dark: scheme == .dark) }
        return base.resolved(for: chromeStyle, accent: accentColor)
    }
}
