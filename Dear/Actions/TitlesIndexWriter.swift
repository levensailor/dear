#if os(macOS)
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
        URL(fileURLWithPath: BookmarksBridge.realHome + "/Library/Application Support/Dear", isDirectory: true)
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
#endif
