import Foundation

/// Pure model for Apple Calendar events and their meeting notes.
/// Kept free of EventKit and SwiftUI so `DearTests` can test it directly.
struct CalendarEventItem: Identifiable, Hashable {
    var externalID: String
    var title: String
    var startDate: Date
    var endDate: Date
    var isAllDay: Bool
    var calendarTitle: String
    var location: String?
    var attendees: [String]
    var videoURL: String?
    var notes: String?

    var id: String { CalendarModel.eventKey(externalID: externalID, startDate: startDate) }
}

enum CalendarModel {
    static let markerPrefix = "<!-- dear-calendar "
    private static let markerPattern = try! NSRegularExpression(pattern: #"<!--\s*dear-calendar\s+key="([^"]+)"\s*-->"#)
    private static let urlPattern = try! NSRegularExpression(pattern: #"https?://[^\s<>()"\]]+"#, options: [.caseInsensitive])
    private static let videoHosts = [
        "zoom.us",
        "meet.google.com",
        "teams.microsoft.com",
        "teams.live.com",
        "webex.com",
        "whereby.com",
        "facetime.apple.com",
        "chime.aws",
        "gotomeet",
        "gotomeeting.com",
        "bluejeans.com",
        "meet.jit.si",
        "around.co",
        "cal.com/video",
        "tuple.app"
    ]

    /// Stable key for a single event occurrence. Recurring events share `externalID`,
    /// so combining it with `startDate` gives each instance its own meeting note.
    static func eventKey(externalID: String, startDate: Date) -> String {
        let cleanID = externalID.trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(cleanID)@\(isoTimestamp(startDate))"
    }

    static func marker(for event: CalendarEventItem) -> String {
        "<!-- dear-calendar key=\"\(event.id)\" -->"
    }

    static func eventKey(in body: String) -> String? {
        let range = NSRange(body.startIndex..., in: body)
        guard let match = markerPattern.firstMatch(in: body, range: range),
              let keyRange = Range(match.range(at: 1), in: body) else { return nil }
        return String(body[keyRange])
    }

    /// Finds an existing non-trashed meeting note for this event occurrence in `folder`.
    static func existingNoteID(
        for event: CalendarEventItem,
        in notes: [(id: UUID, folder: String, isTrashed: Bool, body: String)],
        folder: String
    ) -> UUID? {
        let wanted = event.id
        return notes.first { note in
            !note.isTrashed
                && (note.folder == folder || note.folder.hasPrefix(folder + "/"))
                && eventKey(in: note.body) == wanted
        }?.id
    }

    /// Extracts a video meeting URL from the event's URL, location, or notes.
    static func extractVideoURL(url: String?, location: String?, notes: String?) -> String? {
        let candidates = [url, location, notes].compactMap { $0 }.flatMap { extractURLs(in: $0) }
        if let video = candidates.first(where: { isVideoURL($0) }) {
            return video
        }
        if let explicit = url?.trimmingCharacters(in: .whitespacesAndNewlines),
           !explicit.isEmpty,
           explicit.lowercased().hasPrefix("http://") || explicit.lowercased().hasPrefix("https://") {
            return explicit
        }
        return nil
    }

    /// Builds the markdown body for a meeting note. When a Prompts template is given,
    /// its `{{variables}}` are filled from the event using `PromptTemplate.fill`.
    static func noteBody(
        for event: CalendarEventItem,
        template: PromptTemplate.Prompt? = nil,
        locale: Locale = Locale(identifier: "en_US_POSIX"),
        timeZone: TimeZone = .current
    ) -> String {
        let title = event.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let safeTitle = title.isEmpty ? "Untitled Event" : title
        let dateText = formatDate(event.startDate, locale: locale, timeZone: timeZone)
        let timeText = formatTimeRange(start: event.startDate, end: event.endDate, isAllDay: event.isAllDay, locale: locale, timeZone: timeZone)
        let dateTimeText = "\(dateText) · \(timeText)"
        let attendeesText = event.attendees.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: ", ")
        let locationText = event.location?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let videoText = event.videoURL?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let notesText = event.notes?.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        if let template {
            let values: [String: String] = [
                "title": safeTitle,
                "date": dateText,
                "time": timeText,
                "datetime": dateTimeText,
                "location": locationText,
                "attendees": attendeesText,
                "video": videoText,
                "video_link": videoText,
                "link": videoText,
                "notes": notesText,
                "agenda": notesText,
                "calendar": event.calendarTitle
            ]
            let filled = PromptTemplate.fill(template.template, values: values)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let body: String
            if filled.hasPrefix("# ") {
                body = filled
            } else if filled.isEmpty {
                body = "# \(safeTitle)"
            } else {
                body = "# \(safeTitle)\n\n\(filled)"
            }
            return "\(body)\n\n\(marker(for: event))"
        }

        var lines: [String] = ["# \(safeTitle)", ""]
        lines.append("- **Date**: \(dateTimeText)")
        if !locationText.isEmpty { lines.append("- **Location**: \(locationText)") }
        if !videoText.isEmpty { lines.append("- **Video**: \(videoText)") }
        if !attendeesText.isEmpty { lines.append("- **Attendees**: \(attendeesText)") }

        if !notesText.isEmpty {
            lines.append("")
            lines.append("## Agenda")
            lines.append("")
            lines.append(notesText)
        }

        lines.append("")
        lines.append("## Notes")
        lines.append("")
        lines.append("")
        lines.append(marker(for: event))
        return lines.joined(separator: "\n")
    }

    // MARK: Formatting helpers

    private static func isoTimestamp(_ date: Date) -> String {
        let f = ISO8601DateFormatter()
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.formatOptions = [.withInternetDateTime]
        return f.string(from: date)
    }

    private static func formatDate(_ date: Date, locale: Locale, timeZone: TimeZone) -> String {
        let f = DateFormatter()
        f.locale = locale
        f.timeZone = timeZone
        f.dateFormat = "EEEE, MMM d, yyyy"
        return f.string(from: date)
    }

    private static func formatTimeRange(start: Date, end: Date, isAllDay: Bool, locale: Locale, timeZone: TimeZone) -> String {
        if isAllDay { return "All day" }
        let f = DateFormatter()
        f.locale = locale
        f.timeZone = timeZone
        f.dateFormat = "h:mm a"
        return "\(f.string(from: start)) – \(f.string(from: end))"
    }

    private static func extractURLs(in text: String) -> [String] {
        let range = NSRange(text.startIndex..., in: text)
        return urlPattern.matches(in: text, range: range).compactMap { match in
            guard let r = Range(match.range, in: text) else { return nil }
            return String(text[r]).trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?"))
        }
    }

    private static func isVideoURL(_ raw: String) -> Bool {
        let lower = raw.lowercased()
        return videoHosts.contains { lower.contains($0) }
    }
}
