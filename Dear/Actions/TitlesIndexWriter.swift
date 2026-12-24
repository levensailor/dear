#if os(macOS)
import AppKit
import Foundation
import Observation
import os

/// Rewrites the titles index a moment after notes change, off the main thread, and only when the titles differ.
@MainActor
@Observable
final class TitlesIndexWriter {
    nonisolated private static let log = Logger(subsystem: "com.levensailor.dear", category: "titles-index")
    private static let delay: Duration = .seconds(1)

    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var lastWritten: Data?
    /// A short message for Settings while the index can't be written, or an empty string.
    private(set) var problem = ""

    /// The real Application Support folder. The sandbox reaches it through the entitlement's home-relative exception,
    /// so the app's container stays private and launchers never have to read inside it.
    nonisolated static var folder: URL {
        URL(fileURLWithPath: BookmarksAccess.realHome + "/Library/Application Support/Dear", isDirectory: true)
    }

    nonisolated static var fileURL: URL { folder.appendingPathComponent(TitlesIndex.fileName) }

    func schedule(_ sources: @escaping @Sendable () -> [TitlesIndex.Source]) {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: Self.delay)
            guard !Task.isCancelled else { return }
            let data = await Task.detached(priority: .utility) { TitlesIndex.encode(TitlesIndex.entries(sources())) }.value
            guard let self, let data, data != self.lastWritten else { return }
            let result = await Task.detached(priority: .utility) { Self.write(data) }.value
            if result.isEmpty { self.lastWritten = data }
            if self.problem != result { self.problem = result }
        }
    }

    /// Writes again even when the titles have not changed, after the person grants the folder.
    func rewrite(_ sources: @escaping @Sendable () -> [TitlesIndex.Source]) {
        lastWritten = nil
        schedule(sources)
    }

    /// An empty string on success, otherwise a message for Settings.
    nonisolated private static func write(_ data: Data) -> String {
        do {
            try BookmarksAccess.withGrant {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try data.write(to: fileURL, options: .atomic)
            }
            return ""
        } catch {
            log.error("Could not write the titles index: \(error.localizedDescription, privacy: .public)")
            return "Dear can't write the launcher index in Application Support yet."
        }
    }
}

/// Permission for the real Application Support folder, used by the launcher titles index.
enum BookmarksAccess {
    static let defaultsKey = "dear.bookmarks.applicationSupport"

    nonisolated static var realHome: String {
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir { return String(cString: dir) }
        return NSHomeDirectory()
    }

    nonisolated static var supportURL: URL {
        URL(fileURLWithPath: realHome + "/Library/Application Support", isDirectory: true)
    }

    @discardableResult
    static func save(_ url: URL) -> Bool {
        guard let data = try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil) else { return false }
        UserDefaults.standard.set(data, forKey: defaultsKey)
        return true
    }

    static func usable() -> Bool {
        guard let url = resolved(), grantsSupportAccess(url) else { return false }
        let started = url.startAccessingSecurityScopedResource()
        if started { url.stopAccessingSecurityScopedResource() }
        return started
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: defaultsKey)
    }

    @MainActor
    static func request() -> Bool {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.showsHiddenFiles = true
        panel.prompt = "Open"
        panel.title = "Open Application Support"
        panel.message = "macOS is asking which folder Dear may use. Select Application Support, then click Open."
        panel.directoryURL = supportURL.deletingLastPathComponent()
        let delegate = AppSupportPanelDelegate()
        panel.delegate = delegate
        NSApp.activate(ignoringOtherApps: true)
        let response = panel.runModal()
        guard response == .OK, let url = panel.url, grantsSupportAccess(url) else { return false }
        guard url.startAccessingSecurityScopedResource() else { return false }
        defer { url.stopAccessingSecurityScopedResource() }
        guard save(url), usable() else { clear(); return false }
        return true
    }

    nonisolated static func withGrant<T>(_ body: () throws -> T) throws -> T {
        let url = resolved()
        let started = url?.startAccessingSecurityScopedResource() ?? false
        defer { if started, let url { url.stopAccessingSecurityScopedResource() } }
        return try body()
    }

    nonisolated static func grantsSupportAccess(_ url: URL) -> Bool {
        let chosen = url.resolvingSymlinksInPath().standardizedFileURL.path
        let support = supportURL.resolvingSymlinksInPath().standardizedFileURL.path
        return chosen.caseInsensitiveCompare(support) == .orderedSame
    }

    nonisolated static func accepts(_ url: URL) -> Bool {
        let chosen = url.resolvingSymlinksInPath().standardizedFileURL.path
        let support = supportURL.resolvingSymlinksInPath().standardizedFileURL.path
        if chosen.caseInsensitiveCompare(support) == .orderedSame { return true }
        let parent = chosen.hasSuffix("/") ? chosen : chosen + "/"
        return support.range(of: parent, options: [.anchored, .caseInsensitive]) != nil
    }

    nonisolated private static func resolved() -> URL? {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey) else { return nil }
        var stale = false
        return try? URL(resolvingBookmarkData: data, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &stale)
    }
}

private final class AppSupportPanelDelegate: NSObject, NSOpenSavePanelDelegate {
    func panel(_ sender: Any, shouldEnable url: URL) -> Bool {
        BookmarksAccess.accepts(url)
    }

    func panel(_ sender: Any, validate url: URL) throws {
        if BookmarksAccess.grantsSupportAccess(url) { return }
        throw NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError, userInfo: [
            NSLocalizedDescriptionKey: "Choose the Application Support folder.",
        ])
    }
}
#endif
