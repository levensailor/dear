import Foundation
import CryptoKit

/// Earlier versions of each note, so any of them can be restored.
///
/// Snapshots are plain text files in Application Support/Dear/history/<note id>/<unix ms>.md. They stay on this
/// device: syncing them would need a CloudKit schema change and multiply iCloud storage, and every device already
/// snapshots a note before a sync, an integration or another app overwrites it.
@MainActor
final class NoteHistory {
    struct Version: Identifiable, Hashable {
        let url: URL
        let date: Date
        var id: URL { url }
    }

    /// While typing, at most one snapshot per this interval (leaving the note, quitting and outside changes force one).
    static let interval: TimeInterval = 5 * 60
    static let perNoteCap = 300
    static let totalCap: Int64 = 200 * 1024 * 1024
    /// History of notes deleted for good is kept this long.
    static let orphanAge: TimeInterval = 30 * 86400

    private let dir: URL
    /// Newest snapshot per note: when it was taken and a hash of its text.
    private var newest: [UUID: (date: Date, hash: String)] = [:]
    private var writesSinceSizeCheck = 0
    private static let io = DispatchQueue(label: "com.levensailor.dear.history", qos: .utility)

    init(dir: URL = NoteStore.supportDir.appendingPathComponent("history", isDirectory: true)) {
        self.dir = dir
    }

    private func folder(_ id: UUID) -> URL { dir.appendingPathComponent(id.uuidString, isDirectory: true) }

    /// Saves `body` as a version, unless it matches the newest version or (when not forced) that one is recent.
    func record(_ id: UUID, body: String, force: Bool = false, at date: Date = Date()) {
        guard !body.isEmpty else { return }
        let hash = Self.hash(body)
        let last = newestSnapshot(id)
        if last?.hash == hash { return }
        if !force, let last, date.timeIntervalSince(last.date) < Self.interval { return }
        newest[id] = (date, hash)
        let folder = folder(id)
        let url = folder.appendingPathComponent("\(Int64(date.timeIntervalSince1970 * 1000)).md")
        writesSinceSizeCheck += 1
        let checkSize = writesSinceSizeCheck >= 50
        if checkSize { writesSinceSizeCheck = 0 }
        let root = dir
        Self.io.async {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            NoteStore.protect(folder)
            try? Data(body.utf8).write(to: url, options: .atomic)
            NoteStore.protect(url)
            Self.prune(folder, now: date)
            if checkSize { Self.enforceTotalCap(root) }
        }
    }

    /// Versions of a note, newest first.
    func versions(_ id: UUID) -> [Version] {
        Self.io.sync {}   // let pending writes land
        return Self.list(folder(id)).sorted { $0.date > $1.date }
    }

    func text(_ v: Version) -> String { (try? String(contentsOf: v.url, encoding: .utf8)) ?? "" }

    /// Deletes history of notes that no longer exist once it is older than `orphanAge`.
    func pruneOrphans(keeping ids: Set<UUID>) {
        let root = dir
        Self.io.async {
            let fm = FileManager.default
            guard let folders = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles) else { return }
            for f in folders {
                guard let id = UUID(uuidString: f.lastPathComponent), !ids.contains(id) else { continue }
                let latest = Self.list(f).map(\.date).max() ?? .distantPast
                if Date().timeIntervalSince(latest) > Self.orphanAge { try? fm.removeItem(at: f) }
            }
            Self.enforceTotalCap(root)
        }
    }

    private func newestSnapshot(_ id: UUID) -> (date: Date, hash: String)? {
        if let n = newest[id] { return n }
        Self.io.sync {}
        guard let v = Self.list(folder(id)).max(by: { $0.date < $1.date }),
              let text = try? String(contentsOf: v.url, encoding: .utf8) else { return nil }
        let n = (v.date, Self.hash(text))
        newest[id] = n
        return n
    }

    // MARK: Retention (pure, nonisolated)

    /// Which snapshots to keep: everything from the last 24 hours, the newest per hour for 7 days, the newest per
    /// day for 90 days, always the newest one, and at most `perNoteCap`.
    nonisolated static func keep(_ dates: [Date], now: Date) -> Set<Date> {
        let sorted = dates.sorted(by: >)
        var kept: Set<Date> = []
        var hours: Set<Int> = [], days: Set<Int> = []
        for d in sorted {
            let age = now.timeIntervalSince(d)
            if age < 86400 {
                kept.insert(d)
            } else if age < 7 * 86400 {
                if hours.insert(Int(d.timeIntervalSince1970 / 3600)).inserted { kept.insert(d) }
            } else if age < 90 * 86400 {
                if days.insert(Int(d.timeIntervalSince1970 / 86400)).inserted { kept.insert(d) }
            }
        }
        if let first = sorted.first { kept.insert(first) }
        if kept.count > perNoteCap { kept = Set(kept.sorted(by: >).prefix(perNoteCap)) }
        return kept
    }

    nonisolated private static func list(_ folder: URL) -> [Version] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        return files.compactMap { u in
            guard u.pathExtension == "md", let ms = Int64(u.deletingPathExtension().lastPathComponent) else { return nil }
            return Version(url: u, date: Date(timeIntervalSince1970: Double(ms) / 1000))
        }
    }

    nonisolated private static func prune(_ folder: URL, now: Date) {
        let all = list(folder)
        let kept = keep(all.map(\.date), now: now)
        for v in all where !kept.contains(v.date) { try? FileManager.default.removeItem(at: v.url) }
    }

    /// Over the size cap: delete the oldest snapshots across all notes, never a note's newest.
    nonisolated private static func enforceTotalCap(_ root: URL) {
        let fm = FileManager.default
        guard let folders = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles) else { return }
        var candidates: [(url: URL, date: Date, size: Int64)] = []
        var total: Int64 = 0
        for f in folders {
            let vs = list(f).sorted { $0.date > $1.date }
            for (i, v) in vs.enumerated() {
                let size = Int64((try? v.url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
                total += size
                if i > 0 { candidates.append((v.url, v.date, size)) }
            }
        }
        guard total > totalCap else { return }
        for c in candidates.sorted(by: { $0.date < $1.date }) {
            try? fm.removeItem(at: c.url)
            total -= c.size
            if total <= totalCap { break }
        }
    }

    nonisolated static func hash(_ s: String) -> String {
        SHA256.hash(data: Data(s.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }
}
