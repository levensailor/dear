import SwiftUI

extension NSAttributedString.Key {
    /// On a task's `[ ]` or `[x]`: clicking it toggles the task.
    static let dearTask = NSAttributedString.Key("DearTask")
    /// On a link: the target, encoded by `LinkTarget.encoded`.
    static let dearLink = NSAttributedString.Key("DearLink")
    /// On a line that is only `![](path)`: the image's file name, so the editor can draw it under the line.
    static let dearImage = NSAttributedString.Key("DearImage")
}

/// Where a link in a note goes.
enum LinkTarget: Equatable {
    case url(URL)
    /// `[[Title]]`: another note, by title.
    case wiki(String)
    /// A relative path, such as an attachment: `assets/photo.png`.
    case file(String)

    var encoded: String {
        switch self {
        case .url(let u): "url:" + u.absoluteString
        case .wiki(let t): "wiki:" + t
        case .file(let p): "file:" + p
        }
    }

    init?(encoded s: String) {
        if s.hasPrefix("wiki:") { self = .wiki(String(s.dropFirst(5))); return }
        if s.hasPrefix("file:") { self = .file(String(s.dropFirst(5))); return }
        if s.hasPrefix("url:"), let u = URL(string: String(s.dropFirst(4))) { self = .url(u); return }
        return nil
    }

    /// The target of a markdown link's destination: a web or mail URL, or a relative path.
    static func destination(_ raw: String) -> LinkTarget {
        let d = raw.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "<>"))
        if let u = URL(string: d), let scheme = u.scheme?.lowercased(), ["http", "https", "mailto"].contains(scheme) { return .url(u) }
        return .file(d.removingPercentEncoding ?? d)
    }
}

/// Opens a note in the main window: clears the search and switches lists if the note isn't in the current one.
struct OpenNoteAction {
    var open: (UUID) -> Void = { _ in }
    func callAsFunction(_ id: UUID) { open(id) }
}

private struct OpenNoteKey: EnvironmentKey {
    static let defaultValue = OpenNoteAction()
}

extension EnvironmentValues {
    var openNote: OpenNoteAction {
        get { self[OpenNoteKey.self] }
        set { self[OpenNoteKey.self] = newValue }
    }
}

/// `[[Title]]` and `[[Title|shown text]]`.
enum WikiLink {
    static let regex = try! NSRegularExpression(pattern: #"\[\[([^\]|\n]+)(?:\|((?:\\[^\n]|[^\]\\\n])*))?\]\]"#)

    /// The key a title is looked up by: case and accent insensitive, outer spaces ignored.
    static func key(_ title: String) -> String {
        title.trimmingCharacters(in: .whitespaces).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }

    /// The partial title being typed after an unclosed `[[` on the caret's line, with its range; nil otherwise.
    static func openQuery(in text: NSString, caret: Int) -> (query: String, range: NSRange)? {
        guard caret <= text.length else { return nil }
        let line = text.lineRange(for: NSRange(location: caret, length: 0))
        let before = text.substring(with: NSRange(location: line.location, length: caret - line.location))
        guard let open = before.range(of: "[[", options: .backwards) else { return nil }
        let typed = String(before[open.upperBound...])
        if typed.contains("]") || typed.contains("|") || typed.count > 80 { return nil }
        let start = line.location + (before[..<open.upperBound] as Substring).utf16.count
        return (typed, NSRange(location: start, length: caret - start))
    }
}
