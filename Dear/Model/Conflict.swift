import Foundation
import CryptoKit

/// What to do when iCloud delivers a note that may also have changed on this device.
///
/// `base` is a hash of the text this device last agreed on with the server (the last version it sent or received).
/// Comparing both sides with it tells a plain update from a real conflict, where both devices changed the note.
enum Conflict {
    enum Decision: Equatable {
        /// Take the server's version (nothing changed here, or both sides already match).
        case adoptRemote
        /// Keep this device's version and send it (the server's text hasn't changed).
        case keepLocal
        /// Both changed: keep this device's version, save the server's as a conflict copy.
        case keepLocalCopyRemote
        /// Both changed: take the server's version, save this device's as a conflict copy.
        case adoptRemoteCopyLocal
        /// No base yet (synced by an older version): fall back to the newest edit.
        case legacy
    }

    static func decide(local: String, localModified: Date, editing: Bool,
                       remote: String, remoteModified: Date, base: String?) -> Decision {
        if local == remote { return .adoptRemote }
        guard let base else { return .legacy }
        let remoteChanged = hash(remote) != base
        let localChanged = hash(local) != base
        if !remoteChanged { return .keepLocal }
        if !localChanged { return .adoptRemote }
        // Both changed. Never swap the text out from under someone typing.
        if editing { return .keepLocalCopyRemote }
        return localModified >= remoteModified ? .keepLocalCopyRemote : .adoptRemoteCopyLocal
    }

    static func hash(_ body: String) -> String {
        SHA256.hash(data: Data(body.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// The same note retitled "<title> (conflict copy)", whether the title is a heading or a plain first line.
    static func copyBody(_ body: String) -> String {
        var lines = body.components(separatedBy: "\n")
        guard let i = lines.firstIndex(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else {
            return "# Untitled (conflict copy)\n"
        }
        lines[i] = lines[i].trimmingCharacters(in: .whitespaces) + " (conflict copy)"
        return lines.joined(separator: "\n")
    }
}
