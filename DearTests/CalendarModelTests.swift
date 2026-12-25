import XCTest

final class CalendarModelTests: XCTestCase {
    private let utc = TimeZone(secondsFromGMT: 0)!
    private let posix = Locale(identifier: "en_US_POSIX")

    private func date(_ iso: String) -> Date {
        let f = ISO8601DateFormatter()
        f.timeZone = utc
        return f.date(from: iso)!
    }

    private func sampleEvent(
        externalID: String = "evt-design-review",
        start: String = "2026-12-25T15:00:00Z",
        end: String = "2026-12-25T15:30:00Z"
    ) -> CalendarEventItem {
        CalendarEventItem(
            externalID: externalID,
            title: "Design review",
            startDate: date(start),
            endDate: date(end),
            isAllDay: false,
            calendarTitle: "Work",
            location: "Room 4B",
            attendees: ["Alice", "Bob"],
            videoURL: "https://zoom.us/j/123456789",
            notes: "Walk through new onboarding screens."
        )
    }

    func testEventBecomesExpectedMarkdownNote() {
        let event = sampleEvent()
        let body = CalendarModel.noteBody(for: event, locale: posix, timeZone: utc)

        XCTAssertTrue(body.hasPrefix("# Design review\n\n"))
        XCTAssertTrue(body.contains("- **Date**: Friday, Dec 25, 2026 · 3:00 PM – 3:30 PM"))
        XCTAssertTrue(body.contains("- **Location**: Room 4B"))
        XCTAssertTrue(body.contains("- **Video**: https://zoom.us/j/123456789"))
        XCTAssertTrue(body.contains("- **Attendees**: Alice, Bob"))
        XCTAssertTrue(body.contains("## Agenda\n\nWalk through new onboarding screens."))
        XCTAssertTrue(body.contains("## Notes"))
        XCTAssertEqual(CalendarModel.eventKey(in: body), "evt-design-review@2026-12-25T15:00:00Z")
    }

    func testClickingSameEventTwiceKeepsOneNote() {
        let event = sampleEvent()
        let body = CalendarModel.noteBody(for: event, locale: posix, timeZone: utc)
        let existingID = UUID()
        let trashedID = UUID()
        let otherFolderID = UUID()

        let notes: [(id: UUID, folder: String, isTrashed: Bool, body: String)] = [
            (trashedID, "Meetings", true, body),
            (otherFolderID, "Archive", false, body),
            (existingID, "Meetings", false, body)
        ]

        XCTAssertEqual(CalendarModel.existingNoteID(for: event, in: notes, folder: "Meetings"), existingID)
    }

    func testRecurringEventInstancesMapToSeparateNotes() {
        let first = sampleEvent(externalID: "weekly-standup", start: "2026-12-25T15:00:00Z", end: "2026-12-25T15:15:00Z")
        let second = sampleEvent(externalID: "weekly-standup", start: "2027-01-01T15:00:00Z", end: "2027-01-01T15:15:00Z")

        XCTAssertNotEqual(first.id, second.id)

        let firstBody = CalendarModel.noteBody(for: first, locale: posix, timeZone: utc)
        let firstID = UUID()
        let notes: [(id: UUID, folder: String, isTrashed: Bool, body: String)] = [
            (firstID, "Meetings", false, firstBody)
        ]

        XCTAssertEqual(CalendarModel.existingNoteID(for: first, in: notes, folder: "Meetings"), firstID)
        XCTAssertNil(CalendarModel.existingNoteID(for: second, in: notes, folder: "Meetings"))
    }

    func testPromptsTemplateFillsVariablesFromEvent() {
        let event = sampleEvent()
        let template = PromptTemplate.Prompt(
            title: "Meeting Template",
            template: "Meeting: {{title}}\nWhen: {{date}} ({{time}})\nWho: {{attendees}}\nJoin: {{video}}\n\n### Action items\n- "
        )

        let body = CalendarModel.noteBody(for: event, template: template, locale: posix, timeZone: utc)

        XCTAssertTrue(body.hasPrefix("# Design review\n\n"))
        XCTAssertTrue(body.contains("Meeting: Design review"))
        XCTAssertTrue(body.contains("When: Friday, Dec 25, 2026 (3:00 PM – 3:30 PM)"))
        XCTAssertTrue(body.contains("Who: Alice, Bob"))
        XCTAssertTrue(body.contains("Join: https://zoom.us/j/123456789"))
        XCTAssertTrue(body.contains("### Action items"))
        XCTAssertEqual(CalendarModel.eventKey(in: body), event.id)
    }

    func testExtractVideoURLPrefersKnownVideoHost() {
        let url = CalendarModel.extractVideoURL(
            url: "https://example.com/agenda",
            location: "Join via https://meet.google.com/abc-defg-hij",
            notes: nil
        )
        XCTAssertEqual(url, "https://meet.google.com/abc-defg-hij")
    }
}
