import CloudKit
import Foundation

struct EditorAppearance: Codable, Equatable {
    // Keep the legacy fields readable by older clients without activating their palettes.
    var themeID = "system"
    var customThemes: [Theme]
    var accentColor: String?
    var typographyBySystem: [String: EditorTypography]
    var fontName: String
    var fontSize: Double
    var lineSpacing: Double
    var folderIcons: [String: String] = [:]
    var integrationFolders: [String] = []
    var userFolders: [String] = []
    var chromeStyle: String = ChromeStyle.liquid.rawValue
    var sectionOpacity: Double = SectionOpacity.defaultPercent
    var opacityScope: String = OpacityScope.full.rawValue

    enum CodingKeys: String, CodingKey {
        case themeID, customThemes, accentColor, typographyBySystem, fontName, fontSize, lineSpacing, folderIcons, integrationFolders, userFolders, chromeStyle, sectionOpacity, opacityScope
    }

    init(customThemes: [Theme], accentColor: String?, typographyBySystem: [String: EditorTypography], fontName: String, fontSize: Double, lineSpacing: Double, folderIcons: [String: String] = [:], integrationFolders: [String] = [], userFolders: [String] = [], chromeStyle: String = ChromeStyle.liquid.rawValue, sectionOpacity: Double = SectionOpacity.defaultPercent, opacityScope: String = OpacityScope.full.rawValue) {
        self.customThemes = customThemes
        self.accentColor = accentColor
        self.typographyBySystem = typographyBySystem
        self.fontName = fontName
        self.fontSize = fontSize
        self.lineSpacing = lineSpacing
        self.folderIcons = folderIcons
        self.integrationFolders = integrationFolders
        self.userFolders = userFolders
        self.chromeStyle = ChromeStyle.parse(chromeStyle).rawValue
        self.sectionOpacity = sectionOpacity
        self.opacityScope = opacityScope
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        customThemes = try c.decodeIfPresent([Theme].self, forKey: .customThemes) ?? []
        accentColor = try c.decodeIfPresent(String.self, forKey: .accentColor)
        typographyBySystem = try c.decodeIfPresent([String: EditorTypography].self, forKey: .typographyBySystem) ?? [:]
        fontName = try c.decode(String.self, forKey: .fontName)
        fontSize = try c.decode(Double.self, forKey: .fontSize)
        lineSpacing = try c.decode(Double.self, forKey: .lineSpacing)
        folderIcons = try c.decodeIfPresent([String: String].self, forKey: .folderIcons) ?? [:]
        integrationFolders = try c.decodeIfPresent([String].self, forKey: .integrationFolders) ?? []
        userFolders = (try c.decodeIfPresent([String].self, forKey: .userFolders) ?? []).filter { !NoteStore.isReservedFolder($0) }
        chromeStyle = ChromeStyle.parse(try c.decodeIfPresent(String.self, forKey: .chromeStyle)).rawValue
        sectionOpacity = SectionOpacity.stored(try c.decodeIfPresent(Double.self, forKey: .sectionOpacity))
        opacityScope = try c.decodeIfPresent(String.self, forKey: .opacityScope) ?? OpacityScope.full.rawValue
    }

    var isValid: Bool {
        guard EditorTypography(fontName: fontName, fontSize: fontSize, lineSpacing: lineSpacing).isValid,
              accentColor.map(EditorTypography.validAccent) ?? true,
              typographyBySystem.allSatisfy({ ChromeStyle(rawValue: $0.key) != nil && $0.value.isValid }),
              customThemes.count <= 100, folderIcons.count <= 500, integrationFolders.count <= 100, userFolders.count <= 200,
              integrationFolders.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.utf16.count <= 200 }),
              Set(userFolders.map { $0.lowercased() }).count == userFolders.count,
              userFolders.allSatisfy({ NoteStore.folderName($0) == $0 }),
              SectionOpacity.isValid(sectionOpacity), OpacityScope.isKnown(opacityScope) else { return false }
        for (folder, icon) in folderIcons {
            guard !folder.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, folder.utf16.count <= 200,
                  FolderIcons.isValidID(icon) else { return false }
        }
        var ids = Set<String>()
        for theme in customThemes {
            guard theme.isCustom, theme.id.range(of: #"^custom-[A-Za-z0-9_-]{1,64}$"#, options: .regularExpression) != nil,
                  ids.insert(theme.id).inserted, !theme.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  theme.name.utf16.count <= 100 else { return false }
            let colors = [theme.background, theme.sidebar, theme.text, theme.secondary, theme.accent, theme.heading,
                          theme.code, theme.codeBackground, theme.quote, theme.link, theme.tag]
            guard colors.allSatisfy({ $0.range(of: #"^#[A-Fa-f0-9]{6}$"#, options: .regularExpression) != nil }) else { return false }
        }
        return true
    }

    /// Theme, type, and folder icons. Integration folders are republished by each Mac and are not a theme edit.
    var preferences: EditorPreferences {
        EditorPreferences(accentColor: accentColor, typographyBySystem: typographyBySystem, fontName: fontName, fontSize: fontSize, lineSpacing: lineSpacing, folderIcons: folderIcons, userFolders: userFolders, chromeStyle: chromeStyle, sectionOpacity: sectionOpacity, opacityScope: opacityScope)
    }
}

struct EditorPreferences: Equatable {
    var accentColor: String?
    var typographyBySystem: [String: EditorTypography]
    var fontName: String
    var fontSize: Double
    var lineSpacing: Double
    var folderIcons: [String: String]
    var userFolders: [String]
    var chromeStyle: String
    var sectionOpacity: Double
    var opacityScope: String
}

/// A separate default-zone record keeps settings out of the note cursor and away from filesystem writes.
@MainActor
final class AppearanceSync {
    private let id = CKRecord.ID(recordName: "Dear-Appearance-v1")
    private var lastSynced: EditorAppearance?
    /// The settings last saved as separate fields. A refresh runs every few seconds, so they are saved again only after a change.
    private var mirrored: EditorAppearance?
    private var running = false

    private func mirror(_ value: EditorAppearance, to database: CKDatabase) async {
        guard value != mirrored, await CloudSchema.mirrorAppearance(database, value) else { return }
        mirrored = value
    }

    func refresh(_ settings: AppSettings) async {
        guard CloudSync.isEntitled, !running else { return }
        running = true
        defer { running = false }
        let container = CKContainer(identifier: CloudSync.containerID)
        let database = container.privateCloudDatabase
        do {
            let account = try await container.userRecordID()
            let ownerKey = "dear.cloudAppearanceOwner"
            let baselineKey = "dear.cloudAppearanceBaseline"
            let previousOwner = UserDefaults.standard.string(forKey: ownerKey)
            let accountChanged = previousOwner != nil && previousOwner != account.recordName
            if accountChanged { lastSynced = nil; mirrored = nil }
            else if lastSynced == nil, let data = UserDefaults.standard.data(forKey: baselineKey) {
                lastSynced = try? JSONDecoder().decode(EditorAppearance.self, from: data)
            }
            let before = settings.editorAppearance.preferences
            let record: CKRecord
            let remote: EditorAppearance?
            do {
                record = try await database.record(for: id)
                guard let json = record["payload"] as? String, json.utf16.count <= 64_000,
                      let value = try? JSONDecoder().decode(EditorAppearance.self, from: Data(json.utf8)), value.isValid else { return }
                remote = value
            } catch let error as CKError where error.code == .unknownItem {
                // Never seed a newly switched account with the previous account's settings.
                guard !accountChanged else { return }
                record = CKRecord(recordType: "DearAppearance", recordID: id)
                remote = nil
            }
            try Task.checkCancellation()
            guard try await container.userRecordID() == account else { return }
            try Task.checkCancellation()
            let local = settings.editorAppearance
            // A web theme change must win unless this Mac edited the theme, type, or icons since the last sync.
            // Integration folders change on their own and used to make every poll push the old Mac theme back.
            let editedHere = local.preferences != before || (lastSynced != nil && lastSynced?.preferences != local.preferences)
            if let remote, accountChanged || !editedHere {
                settings.applyEditorAppearance(remote)
                let merged = settings.editorAppearance
                lastSynced = merged
                UserDefaults.standard.set(account.recordName, forKey: ownerKey)
                UserDefaults.standard.set(try JSONEncoder().encode(merged), forKey: baselineKey)
                if merged != remote {
                    guard merged.isValid, let json = String(data: try JSONEncoder().encode(merged), encoding: .utf8), json.utf16.count <= 64_000 else { return }
                    record["payload"] = json
                    let result = try await database.modifyRecords(saving: [record], deleting: [], savePolicy: .ifServerRecordUnchanged)
                    guard let saved = result.saveResults[id] else { return }
                    _ = try saved.get()
                }
                await mirror(settings.editorAppearance, to: database)
                return
            }
            guard local.isValid, let json = String(data: try JSONEncoder().encode(local), encoding: .utf8), json.utf16.count <= 64_000 else { return }
            if remote != local {
                record["payload"] = json
                let result = try await database.modifyRecords(saving: [record], deleting: [], savePolicy: .ifServerRecordUnchanged)
                guard let saved = result.saveResults[id] else { return }
                _ = try saved.get()
            }
            await mirror(local, to: database)
            lastSynced = local
            if local == settings.editorAppearance { settings.applyEditorAppearance(local) }
            UserDefaults.standard.set(account.recordName, forKey: ownerKey)
            UserDefaults.standard.set(try JSONEncoder().encode(local), forKey: baselineKey)
        } catch {
            // A missing production schema, unavailability, or cancellation must not disrupt local editing.
        }
    }
}
