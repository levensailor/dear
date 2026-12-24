import Foundation

/// Native messaging contract and Inbox note formatter for web clips from the Dear Chrome extension.
enum WebClip {
    static let inboxFolder = "Inbox"

    struct Request: Equatable, Sendable {
        let id: String
        let title: String
        let url: String
        let markdown: String
        let selection: Bool

        static func parse(_ object: [String: Any]) -> Request? {
            guard (object["type"] as? String) == "clip" else { return nil }
            guard let id = (object["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !id.isEmpty else {
                return nil
            }
            let markdown = (object["markdown"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !markdown.isEmpty else { return nil }
            let title = (object["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let url = (object["url"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let selection = object["selection"] as? Bool ?? false
            return Request(id: id, title: title, url: url, markdown: markdown, selection: selection)
        }
    }

    struct Response: Equatable, Sendable {
        let id: String
        let ok: Bool
        let noteId: String?
        let title: String?
        let error: String?

        static func success(id: String, noteId: String, title: String) -> Response {
            Response(id: id, ok: true, noteId: noteId, title: title, error: nil)
        }

        static func failure(id: String, error: String) -> Response {
            Response(id: id, ok: false, noteId: nil, title: nil, error: error)
        }

        var jsonObject: [String: Any] {
            var dict: [String: Any] = [
                "type": "clipResult",
                "id": id,
                "ok": ok,
            ]
            if let noteId { dict["noteId"] = noteId }
            if let title { dict["title"] = title }
            if let error { dict["error"] = error }
            return dict
        }
    }

    static func formatNote(title: String, url: String, markdown: String) -> (title: String, body: String) {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedMarkdown = markdown.trimmingCharacters(in: .whitespacesAndNewlines)

        let resolvedTitle: String
        if !trimmedTitle.isEmpty {
            resolvedTitle = trimmedTitle
        } else if let host = URL(string: trimmedURL)?.host, !host.isEmpty {
            resolvedTitle = host
        } else {
            resolvedTitle = "Clipped Page"
        }

        var parts = ["# \(resolvedTitle)"]
        if !trimmedURL.isEmpty {
            parts.append("Source: \(trimmedURL)")
        }
        if !trimmedMarkdown.isEmpty {
            parts.append(trimmedMarkdown)
        }
        return (title: resolvedTitle, body: parts.joined(separator: "\n\n") + "\n")
    }

    @MainActor
    static func save(_ request: Request, to notes: NoteStore) -> Response {
        guard notes.isLoaded else {
            return .failure(id: request.id, error: "Dear is still loading your library.")
        }
        let formatted = formatNote(title: request.title, url: request.url, markdown: request.markdown)
        guard let id = notes.createNamed(in: inboxFolder, body: formatted.body, name: formatted.title) else {
            return .failure(id: request.id, error: "Dear could not save the clipped note.")
        }
        return .success(id: request.id, noteId: id.uuidString, title: formatted.title)
    }
}
