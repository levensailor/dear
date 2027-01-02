import Foundation
import Security

/// The `dear://v1` contract. Launchers (Raycast, Alfred), App Intents, and the web's `?open=` link use the same
/// routes, so this file has no app state and the unit tests cover it directly.
///
/// Every parameter is a percent-encoded query item. `+` is a literal plus (RFC 3986), not a space, so encode a
/// space as `%20`. A raw `#` starts a URL fragment and would cut the text short, so a link with a fragment is refused.
enum DearLink {
    static let scheme = "dear"
    static let version = "v1"

    /// Hosted Plaid Link returns to `dear://plaid/done`. That is not a note link.
    static func isPlaidCallback(_ url: URL) -> Bool {
        url.scheme?.lowercased() == scheme && url.host?.lowercased() == "plaid"
    }
    /// Largest `text` a link may carry. A note record must stay well under CloudKit's 1 MB limit.
    static let maxTextBytes = 256 * 1024
    static let maxTitleLength = 500
    static let maxFolderComponentLength = 60

    enum Route: Equatable, Sendable {
        case open(id: UUID)
        case search(query: String)
        case create(title: String, text: String, folder: String)
        case append(id: UUID, text: String)
        case card(board: String, lane: String, title: String)

        var name: String {
            switch self {
            case .open: "open"
            case .search: "search"
            case .create: "create"
            case .append: "append"
            case .card: "card"
            }
        }

        /// Routes that change notes need the per-device write token.
        var writes: Bool {
            switch self {
            case .open, .search: false
            case .create, .append, .card: true
            }
        }
    }

    struct Request: Equatable, Sendable {
        var route: Route
        var token: String?
    }

    enum Failure: Error, Equatable, Sendable {
        case notDearLink
        case unsupportedVersion(String)
        case unknownRoute(String)
        case missing(String)
        case invalid(String)
        case duplicate(String)
        case tooLong(String)
        case unencodedFragment
        case tokenMissing
        case tokenMismatch
        case notReady
        case noteNotFound
        case noteTrashed
        case notAppendable
        case folderNotAllowed
        case boardNotFound
        case boardAmbiguous
        case laneNotFound

        /// What the person sees. It never repeats the link, which can hold the token.
        var message: String {
            switch self {
            case .notDearLink: "This is not a Dear link."
            case .unsupportedVersion(let v): "This Dear link uses version “\(v)”. This version of Dear understands \(DearLink.version)."
            case .unknownRoute(let r): "Dear doesn't know the link action “\(r)”."
            case .missing(let p): "The Dear link is missing “\(p)”."
            case .invalid(let p): "The Dear link has an invalid “\(p)”."
            case .duplicate(let p): "The Dear link gives “\(p)” more than once."
            case .tooLong(let p): "The “\(p)” in the Dear link is too long."
            case .unencodedFragment: "The Dear link contains an unencoded #. Encode it as %23 so no text is lost."
            case .tokenMissing: "This Dear link changes notes, so it needs this device's write token. Copy it from Dear Settings › Links."
            case .tokenMismatch: "The write token in this Dear link doesn't match this device. Copy the current token from Dear Settings › Links."
            case .notReady: "Dear is still loading your notes. Try the link again in a moment."
            case .noteNotFound: "Dear couldn't find that note on this device."
            case .noteTrashed: "That note is in the Trash."
            case .notAppendable: "Text can't be added to that note from a link."
            case .folderNotAllowed: "Notes can't be created in that folder from a link."
            case .boardNotFound: "Dear couldn't find that Kanban board."
            case .boardAmbiguous: "More than one Kanban board has that name. Use the board's id instead."
            case .laneNotFound: "That board has no lane with that name."
            }
        }

        /// A short label for the log, with no user text in it.
        var kind: String {
            switch self {
            case .notDearLink: "notDearLink"
            case .unsupportedVersion: "unsupportedVersion"
            case .unknownRoute: "unknownRoute"
            case .missing(let p): "missing:\(p)"
            case .invalid(let p): "invalid:\(p)"
            case .duplicate(let p): "duplicate:\(p)"
            case .tooLong(let p): "tooLong:\(p)"
            case .unencodedFragment: "unencodedFragment"
            case .tokenMissing: "tokenMissing"
            case .tokenMismatch: "tokenMismatch"
            case .notReady: "notReady"
            case .noteNotFound: "noteNotFound"
            case .noteTrashed: "noteTrashed"
            case .notAppendable: "notAppendable"
            case .folderNotAllowed: "folderNotAllowed"
            case .boardNotFound: "boardNotFound"
            case .boardAmbiguous: "boardAmbiguous"
            case .laneNotFound: "laneNotFound"
            }
        }
    }

    // MARK: Parsing

    static func parse(_ url: URL) -> Result<Request, Failure> {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == scheme else { return .failure(.notDearLink) }
        guard parts.fragment == nil else { return .failure(.unencodedFragment) }
        let host = parts.host?.lowercased() ?? ""
        guard host == version else { return .failure(.unsupportedVersion(host)) }
        let action = parts.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()

        var params: [String: String] = [:]
        for item in parts.percentEncodedQueryItems ?? [] {
            guard let name = item.name.removingPercentEncoding, !name.isEmpty else { continue }
            guard params[name] == nil else { return .failure(.duplicate(name)) }
            guard let value = (item.value ?? "").removingPercentEncoding else { return .failure(.invalid(name)) }
            params[name] = value
        }
        let token = params["token"].flatMap { $0.isEmpty ? nil : $0 }

        func id() -> Result<UUID, Failure> {
            guard let raw = params["id"], !raw.isEmpty else { return .failure(.missing("id")) }
            guard let uuid = UUID(uuidString: raw.trimmingCharacters(in: .whitespaces)) else { return .failure(.invalid("id")) }
            return .success(uuid)
        }

        let route: Route
        switch action {
        case "open":
            switch id() {
            case .success(let uuid): route = .open(id: uuid)
            case .failure(let f): return .failure(f)
            }
        case "search":
            let query = singleLine(params["q"] ?? "")
            guard query.count <= maxTitleLength else { return .failure(.tooLong("q")) }
            route = .search(query: query)
        case "create":
            let title = singleLine(params["title"] ?? "")
            let text = params["text"] ?? ""
            guard title.count <= maxTitleLength else { return .failure(.tooLong("title")) }
            guard text.utf8.count <= maxTextBytes else { return .failure(.tooLong("text")) }
            guard !title.isEmpty || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .failure(.missing("title")) }
            guard let folder = folderPath(params["folder"] ?? "") else { return .failure(.invalid("folder")) }
            route = .create(title: title, text: text, folder: folder)
        case "append":
            let uuid: UUID
            switch id() {
            case .success(let value): uuid = value
            case .failure(let f): return .failure(f)
            }
            let text = params["text"] ?? ""
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .failure(.missing("text")) }
            guard text.utf8.count <= maxTextBytes else { return .failure(.tooLong("text")) }
            route = .append(id: uuid, text: text)
        case "card":
            let board = singleLine(params["board"] ?? "")
            let lane = singleLine(params["lane"] ?? "")
            let title = singleLine(params["title"] ?? "")
            guard !board.isEmpty else { return .failure(.missing("board")) }
            guard !title.isEmpty else { return .failure(.missing("title")) }
            guard title.count <= maxTitleLength else { return .failure(.tooLong("title")) }
            guard board.count <= maxTitleLength, lane.count <= maxTitleLength else { return .failure(.tooLong("board")) }
            route = .card(board: board, lane: lane, title: title)
        default:
            return .failure(.unknownRoute(action))
        }
        return .success(Request(route: route, token: token))
    }

    /// Write routes need the token saved on this device. A device without a token refuses every write.
    static func authorize(_ request: Request, expected: String?) -> Failure? {
        guard request.route.writes else { return nil }
        guard let given = request.token, !given.isEmpty else { return .tokenMissing }
        guard let expected, !expected.isEmpty, WriteToken.matches(given, expected) else { return .tokenMismatch }
        return nil
    }

    /// Titles, queries, and names are one line: each run of line breaks becomes a space.
    static func singleLine(_ value: String) -> String {
        value.replacingOccurrences(of: "[\r\n]+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A folder path such as `Work/Inbox`, or nil when a part is hidden, internal, or not a valid name.
    /// An empty string is the top of the library.
    static func folderPath(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: CharacterSet(charactersIn: "/").union(.whitespacesAndNewlines))
        guard !trimmed.isEmpty else { return "" }
        var out: [String] = []
        for part in trimmed.split(separator: "/", omittingEmptySubsequences: false) {
            let name = part.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, name.count <= maxFolderComponentLength,
                  !name.hasPrefix("."), !name.hasPrefix("_"),
                  name.rangeOfCharacter(from: CharacterSet(charactersIn: ":\\?*\"<>|").union(.newlines).union(.controlCharacters)) == nil
            else { return nil }
            out.append(name)
        }
        return out.joined(separator: "/")
    }

    // MARK: Building

    /// RFC 3986 unreserved characters. Everything else, including `+`, `&`, `#`, and spaces, is percent-encoded.
    static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    static func encode(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
    }

    /// The link for a route. Launchers and tests build links the same way Dear reads them.
    static func url(_ route: Route, token: String? = nil) -> URL {
        var items: [(String, String)]
        switch route {
        case .open(let id): items = [("id", id.uuidString)]
        case .search(let q): items = [("q", q)]
        case .create(let title, let text, let folder): items = [("title", title), ("text", text), ("folder", folder)]
        case .append(let id, let text): items = [("id", id.uuidString), ("text", text)]
        case .card(let board, let lane, let title): items = [("board", board), ("lane", lane), ("title", title)]
        }
        if route.writes, let token { items.append(("token", token)) }
        let query = items.map { "\($0.0)=\(encode($0.1))" }.joined(separator: "&")
        return URL(string: "\(scheme)://\(version)/\(route.name)?\(query)")!
    }

    // MARK: Note text

    /// A new note's markdown: the title as a heading, then the text.
    static func body(title: String, text: String) -> String {
        let rest = text.isEmpty || text.hasSuffix("\n") ? text : text + "\n"
        guard !title.isEmpty else { return rest }
        return "# \(title)\n\n" + rest
    }

    /// The note with `text` added on its own line at the end.
    static func appending(_ text: String, to body: String) -> String {
        let addition = text.hasSuffix("\n") ? text : text + "\n"
        if body.isEmpty { return addition }
        return body.hasSuffix("\n") ? body + addition : body + "\n" + addition
    }

    // MARK: Kanban

    /// Compares names the way people type them: case and accents ignored, outer spaces trimmed.
    static func sameName(_ a: String, _ b: String) -> Bool {
        let fold = { (s: String) in s.trimmingCharacters(in: .whitespacesAndNewlines).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        return fold(a) == fold(b)
    }

    /// The lane a card goes in: the lane with that id or name, or the first lane when `name` is empty.
    static func lane(in doc: Kanban.Doc, named name: String) -> Kanban.Lane? {
        let lanes = Kanban.sortedLanes(doc)
        guard !name.isEmpty else { return lanes.first }
        return lanes.first { $0.id == name } ?? lanes.first { sameName($0.name, name) }
    }

    /// Whether a link's `board` names this board: its note id, its name, or its folder.
    static func boardMatches(_ query: String, id: UUID, name: String, folder: String) -> Bool {
        if let uuid = UUID(uuidString: query.trimmingCharacters(in: .whitespaces)) { return uuid == id }
        return sameName(name, query) || sameName(folder, query)
    }

    // MARK: Write token

    /// The per-device secret that write links carry. It stays on this device and is never logged.
    enum WriteToken {
        static let byteCount = 32

        /// 32 random bytes as base64url without padding (43 characters, safe in a URL).
        static func generate() -> String {
            var bytes = [UInt8](repeating: 0, count: byteCount)
            if SecRandomCopyBytes(kSecRandomDefault, byteCount, &bytes) != errSecSuccess {
                var rng = SystemRandomNumberGenerator()
                for i in bytes.indices { bytes[i] = UInt8.random(in: .min ... .max, using: &rng) }
            }
            return Data(bytes).base64EncodedString()
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
        }

        /// Compares every byte, so how long the check takes doesn't reveal how much of a guess was right.
        static func matches(_ given: String, _ expected: String) -> Bool {
            let a = Array(given.utf8), b = Array(expected.utf8)
            var diff = UInt8(a.count == b.count ? 0 : 1)
            for i in 0..<max(a.count, b.count) {
                diff |= (i < a.count ? a[i] : 0) ^ (i < b.count ? b[i] : 0)
            }
            return diff == 0
        }
    }
}
