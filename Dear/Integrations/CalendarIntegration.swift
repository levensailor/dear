import EventKit
import Observation
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

@MainActor
@Observable
final class CalendarService {
    enum AccessState: Equatable {
        case notDetermined
        case authorized
        case denied
    }

    private(set) var access: AccessState = .notDetermined
    private(set) var todayEvents: [CalendarEventItem] = []
    private(set) var tomorrowEvents: [CalendarEventItem] = []
    private(set) var loading = false
    private(set) var error: String?

    @ObservationIgnored private let store = EKEventStore()

    init() {
        refreshAccess()
    }

    func refreshAccess() {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess:
            access = .authorized
        case .notDetermined:
            access = .notDetermined
        case .denied, .restricted, .writeOnly:
            access = .denied
        @unknown default:
            access = .denied
        }
    }

    @discardableResult
    func requestAccess() async -> Bool {
        error = nil
        do {
            let granted = try await store.requestFullAccessToEvents()
            refreshAccess()
            if granted {
                loadEvents()
            } else {
                access = .denied
            }
            return granted
        } catch {
            self.error = error.localizedDescription
            refreshAccess()
            return false
        }
    }

    func loadEvents(now: Date = Date()) {
        refreshAccess()
        guard access == .authorized else {
            todayEvents = []
            tomorrowEvents = []
            return
        }
        loading = true
        defer { loading = false }

        let cal = Calendar.current
        let startOfToday = cal.startOfDay(for: now)
        guard let startOfTomorrow = cal.date(byAdding: .day, value: 1, to: startOfToday),
              let endOfTomorrow = cal.date(byAdding: .day, value: 2, to: startOfToday) else {
            return
        }

        let predicate = store.predicateForEvents(withStart: startOfToday, end: endOfTomorrow, calendars: nil)
        let fetched = store.events(matching: predicate)
            .map { Self.convert($0) }
            .sorted { a, b in
                if a.isAllDay != b.isAllDay { return a.isAllDay }
                if a.startDate != b.startDate { return a.startDate < b.startDate }
                return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
            }

        todayEvents = fetched.filter { $0.startDate < startOfTomorrow && $0.endDate > startOfToday }
        tomorrowEvents = fetched.filter { $0.startDate < endOfTomorrow && $0.endDate > startOfTomorrow }
    }

    static func openSystemSettings() {
        #if os(macOS)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
            NSWorkspace.shared.open(url)
        }
        #else
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
        #endif
    }

    private static func convert(_ ek: EKEvent) -> CalendarEventItem {
        let externalID = ek.calendarItemExternalIdentifier ?? ek.eventIdentifier ?? UUID().uuidString
        let attendees: [String] = (ek.attendees ?? []).compactMap { participant in
            if let name = participant.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
                return name
            }
            let raw = participant.url.absoluteString
            if raw.lowercased().hasPrefix("mailto:") {
                return String(raw.dropFirst(7))
            }
            return nil
        }
        let videoURL = CalendarModel.extractVideoURL(
            url: ek.url?.absoluteString,
            location: ek.location,
            notes: ek.notes
        )
        return CalendarEventItem(
            externalID: externalID,
            title: ek.title ?? "Untitled Event",
            startDate: ek.startDate,
            endDate: ek.endDate,
            isAllDay: ek.isAllDay,
            calendarTitle: ek.calendar.title,
            location: ek.location,
            attendees: attendees,
            videoURL: videoURL,
            notes: ek.notes
        )
    }
}

/// Shows today's and tomorrow's Apple Calendar events. Clicking an event opens or creates its meeting note.
struct CalendarPane: View {
    @Environment(NoteStore.self) private var store
    @Environment(IntegrationStore.self) private var integrations
    @Environment(\.dearTheme) private var theme
    @Environment(\.dearChrome) private var chrome

    let config: IntegrationConfig
    @Binding var selection: Set<UUID>

    @State private var service = CalendarService()

    private var promptNotes: [(id: UUID, prompt: PromptTemplate.Prompt)] {
        store.notes
            .filter { !$0.isTrashed && PromptTemplate.isTree($0.folder) }
            .map { ($0.id, PromptTemplate.read(title: $0.title, body: $0.body)) }
            .filter { !PromptTemplate.variables($0.1.template).isEmpty }
            .sorted { $0.prompt.title.localizedCaseInsensitiveCompare($1.prompt.title) == .orderedAscending }
    }

    private var selectedTemplate: PromptTemplate.Prompt? {
        guard let templateID = config.calendarTemplateID else { return nil }
        return promptNotes.first(where: { $0.id == templateID })?.prompt
    }

    private var meetingNotes: [Note] {
        let folder = config.folder
        return store.notes
            .filter { !$0.isTrashed && ($0.folder == folder || $0.folder.hasPrefix(folder + "/")) }
            .sorted { $0.modified > $1.modified }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
        }
        .dearSectionBackground(theme.backgroundColor, pane: .editor)
        .onAppear {
            service.refreshAccess()
            if service.access == .authorized {
                service.loadEvents()
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(config.displayName)
                .font(.headline)
                .foregroundStyle(theme.textColor)
            Spacer()
            if !promptNotes.isEmpty {
                Menu {
                    Button {
                        integrations.update(config.id) { $0.calendarTemplateID = nil }
                    } label: {
                        if config.calendarTemplateID == nil {
                            Label("Default template", systemImage: "checkmark")
                        } else {
                            Text("Default template")
                        }
                    }
                    Divider()
                    ForEach(promptNotes, id: \.id) { item in
                        Button {
                            integrations.update(config.id) { $0.calendarTemplateID = item.id }
                        } label: {
                            if config.calendarTemplateID == item.id {
                                Label(item.prompt.title, systemImage: "checkmark")
                            } else {
                                Text(item.prompt.title)
                            }
                        }
                    }
                } label: {
                    Image(systemName: "doc.text")
                        .foregroundStyle(selectedTemplate != nil ? theme.accentInk : theme.secondaryColor)
                }
                #if os(macOS)
                .menuStyle(.borderlessButton)
                #endif
                .help(selectedTemplate.map { "Template: \($0.title)" } ?? "Meeting note template")
            }
            Button {
                service.loadEvents()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .foregroundStyle(theme.secondaryColor)
            }
            .buttonStyle(.plain)
            .help("Refresh events")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    @ViewBuilder private var content: some View {
        switch service.access {
        case .notDetermined:
            permissionPrompt(
                title: "Connect Apple Calendar",
                message: "Allow full calendar access so Dear can show today and tomorrow's events and create meeting notes.",
                buttonTitle: "Allow Calendar Access",
                action: { Task { await service.requestAccess() } }
            )
        case .denied:
            permissionPrompt(
                title: "Calendar Access Denied",
                message: "Dear needs full access to Apple Calendar to read your events. Open System Settings to allow Calendars for Dear, then check again.",
                buttonTitle: settingsButtonTitle,
                action: { CalendarService.openSystemSettings() },
                secondaryTitle: "Check Again",
                secondaryAction: {
                    service.refreshAccess()
                    if service.access == .authorized { service.loadEvents() }
                }
            )
        case .authorized:
            eventsList
        }
    }

    private var settingsButtonTitle: String {
        #if os(macOS)
        "Open System Settings"
        #else
        "Open Settings"
        #endif
    }

    private func permissionPrompt(
        title: String,
        message: String,
        buttonTitle: String,
        action: @escaping () -> Void,
        secondaryTitle: String? = nil,
        secondaryAction: (() -> Void)? = nil
    ) -> some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "calendar.badge.exclamationmark")
                .font(.system(size: 32))
                .foregroundStyle(theme.accentInk)
            Text(title)
                .font(.headline)
                .foregroundStyle(theme.textColor)
            Text(message)
                .font(.callout)
                .foregroundStyle(theme.secondaryColor)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 260)
            if let error = service.error {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }
            Button(buttonTitle, action: action)
                .designPrimaryButton()
            if let secondaryTitle, let secondaryAction {
                Button(secondaryTitle, action: secondaryAction)
                    .designSecondaryButton()
            }
            Spacer()
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var eventsList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                eventSection(title: "Today", events: service.todayEvents)
                eventSection(title: "Tomorrow", events: service.tomorrowEvents)
                if !meetingNotes.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("MEETING NOTES")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(theme.secondaryColor)
                            .padding(.horizontal, 14)
                        ForEach(meetingNotes) { note in
                            Button {
                                selection = [note.id]
                            } label: {
                                HStack {
                                    Text(note.title)
                                        .font(.subheadline)
                                        .foregroundStyle(rowInk(selection.contains(note.id)))
                                        .lineLimit(1)
                                    Spacer()
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(!chrome.flat && selection.contains(note.id) ? theme.accentColor : Color.clear)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                                .designRow(selected: selection.contains(note.id))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .padding(.horizontal, 6)
                        }
                    }
                }
            }
            .padding(.vertical, 12)
        }
    }

    private func eventSection(title: String, events: [CalendarEventItem]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased())
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(theme.secondaryColor)
                .padding(.horizontal, 14)
            if events.isEmpty {
                Text("No events")
                    .font(.callout)
                    .foregroundStyle(theme.secondaryColor)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 4)
            } else {
                ForEach(events) { event in
                    eventRow(event)
                }
            }
        }
    }

    private func rowInk(_ selected: Bool, muted: Bool = false) -> Color {
        if selected && !chrome.flat { return .white }
        if selected && chrome.inverseRows { return theme.backgroundColor }
        return muted ? theme.secondaryColor : theme.textColor
    }

    private func eventRow(_ event: CalendarEventItem) -> some View {
        let existingID = existingNoteID(for: event)
        let isSelected = existingID.map(selection.contains) ?? false
        let muted = rowInk(isSelected, muted: true)
        return Button {
            openOrCreateNote(for: event)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(timeLabel(for: event))
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(muted)
                    Spacer()
                    if existingID != nil {
                        Image(systemName: "doc.text.fill")
                            .font(.caption2)
                            .foregroundStyle(isSelected ? rowInk(true) : theme.accentInk)
                    }
                }
                Text(event.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(rowInk(isSelected))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                HStack(spacing: 8) {
                    Text(event.calendarTitle)
                        .font(.caption)
                        .foregroundStyle(muted)
                        .lineLimit(1)
                    if event.videoURL != nil {
                        Image(systemName: "video.fill")
                            .font(.caption2)
                            .foregroundStyle(muted)
                    }
                    if !event.attendees.isEmpty {
                        Label("\(event.attendees.count)", systemImage: "person.2")
                            .font(.caption2)
                            .foregroundStyle(muted)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(chrome.flat ? Color.clear : isSelected ? theme.accentColor : theme.textColor.opacity(0.04))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .designRow(selected: isSelected)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 8)
    }

    private func existingNoteID(for event: CalendarEventItem) -> UUID? {
        let snapshots = store.notes.map { (id: $0.id, folder: $0.folder, isTrashed: $0.isTrashed, body: $0.body) }
        return CalendarModel.existingNoteID(for: event, in: snapshots, folder: config.folder)
    }

    private func openOrCreateNote(for event: CalendarEventItem) {
        if let existing = existingNoteID(for: event) {
            selection = [existing]
            return
        }
        let body = CalendarModel.noteBody(for: event, template: selectedTemplate)
        if let created = store.createNamed(in: config.folder, body: body, name: event.title) {
            selection = [created]
        }
    }

    private func timeLabel(for event: CalendarEventItem) -> String {
        if event.isAllDay { return "All day" }
        let f = DateFormatter()
        f.timeStyle = .short
        return "\(f.string(from: event.startDate)) – \(f.string(from: event.endDate))"
    }
}

/// Permission step shown when adding Calendar from the Marketplace.
struct CalendarAuthRow: View {
    @Binding var verified: String?
    @Binding var error: String?
    @State private var service = CalendarService()
    @State private var requesting = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch service.access {
            case .authorized:
                Label("Calendar access granted.", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .onAppear {
                        error = nil
                        verified = "Calendar access granted"
                    }
            case .notDetermined:
                HStack {
                    Button("Allow Calendar Access") {
                        requesting = true
                        error = nil
                        Task {
                            let granted = await service.requestAccess()
                            requesting = false
                            if granted {
                                verified = "Calendar access granted"
                            } else {
                                verified = nil
                                error = "Calendar access was denied. Open System Settings to allow Calendars for Dear."
                            }
                        }
                    }
                    .disabled(requesting)
                    if requesting { ProgressView().controlSize(.small) }
                }
            case .denied:
                Text("Calendar access is turned off for Dear. Open System Settings to allow full access to Calendars.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    Button(settingsTitle) {
                        CalendarService.openSystemSettings()
                    }
                    .designPrimaryButton()
                    Button("Check Again") {
                        service.refreshAccess()
                        if service.access == .authorized {
                            error = nil
                            verified = "Calendar access granted"
                        }
                    }
                    .designSecondaryButton()
                }
            }
        }
        .onAppear {
            service.refreshAccess()
            if service.access == .authorized {
                verified = "Calendar access granted"
            }
        }
    }

    private var settingsTitle: String {
        #if os(macOS)
        "Open System Settings"
        #else
        "Open Settings"
        #endif
    }
}
