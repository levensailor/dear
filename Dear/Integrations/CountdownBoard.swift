import SwiftUI

struct CountdownBoard: View {
    @Environment(NoteStore.self) private var store
    @Environment(\.dearTheme) private var theme
    @Environment(\.dearChrome) private var chrome
    let folder: String
    @State private var adding = false
    @State private var editing: Note?
    @State private var hidePast = Countdown.hidePast()

    private var notes: [Note] {
        let today = Countdown.today()
        let rows = store.ordered.filter { !$0.isTrashed && ($0.folder == folder || $0.folder.hasPrefix(folder + "/")) }
        let events = rows.compactMap { note -> (Note, Countdown.Event, Int)? in
            guard let event = Countdown.event(title: note.title, body: note.body),
                  let days = Countdown.days(from: today, to: event.date) else { return nil }
            return (note, event, days)
        }
        let visible = hidePast ? events.filter { $0.2 >= 0 } : events
        let order = Countdown.sorted(visible.map { ($0.1.name.isEmpty ? $0.0.title : $0.1.name, $0.1.date) }, today: today)
        return order.compactMap { item in visible.first { ($0.1.name.isEmpty ? $0.0.title : $0.1.name) == item.name && $0.1.date == item.date }?.0 }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Countdown").font(.system(size: 24, weight: .heavy))
                    Spacer()
                    Toggle("Hide past events", isOn: $hidePast)
                        .toggleStyle(.switch)
                        .onChange(of: hidePast) { _, value in Countdown.setHidePast(value) }
                }
                ForEach(notes) { note in
                    CountdownCard(note: note, onEdit: { editing = note }, onRemove: { store.trash(note.id) })
                }
                Button { adding = true } label: {
                    Text("+")
                        .font(.system(size: 44, weight: .medium))
                        .foregroundStyle(theme.textColor)
                        .frame(maxWidth: .infinity, minHeight: 120)
                        .paperPlate()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add countdown")
            }
            .padding(16)
        }
        .foregroundStyle(theme.textColor)
        .dearSectionBackground(theme.backgroundColor, pane: .editor)
        .sheet(isPresented: $adding) { CountdownSheet(folder: folder, note: nil) }
        .sheet(item: $editing) { note in CountdownSheet(folder: folder, note: note) }
        .onChange(of: folder) { _, _ in adding = false; editing = nil }
    }
}

private struct CountdownCard: View {
    @Environment(\.dearTheme) private var theme
    @Environment(\.dearChrome) private var chrome
    let note: Note
    var onEdit: () -> Void
    var onRemove: () -> Void

    var body: some View {
        let event = Countdown.event(title: note.title, body: note.body)
        let days = event.flatMap { Countdown.days(from: Countdown.today(), to: $0.date) } ?? 0
        let shape = RoundedRectangle(cornerRadius: chrome.flat ? chrome.geometry.tile : 18, style: .continuous)
        HStack(spacing: 16) {
            Button(action: onEdit) {
                HStack(spacing: 16) {
                    FolderIconView(iconID: event?.icon ?? Countdown.icon, size: 44, lineWidth: 1.75)
                        .foregroundStyle(theme.accentColor)
                        .frame(width: 56, height: 56)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(event?.name.isEmpty == false ? event!.name : note.title)
                            .font(.system(size: 28, weight: .heavy))
                            .lineLimit(2)
                            .minimumScaleFactor(0.6)
                        Text(Countdown.label(days: days))
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(theme.textColor.opacity(0.72))
                    }
                    Spacer(minLength: 0)
                }
            }
            .buttonStyle(.plain)
            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(theme.textColor.opacity(0.7))
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Move \(note.title) to the Trash")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.backgroundColor.opacity(days < 0 ? 0.55 : 1), in: shape)
        .overlay(shape.strokeBorder(theme.textColor.opacity(0.12), lineWidth: 1))
        .contextMenu {
            Button("Edit", action: onEdit)
            Button("Move to Trash", role: .destructive, action: onRemove)
        }
    }
}

private struct CountdownSheet: View {
    @Environment(NoteStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dearTheme) private var theme
    let folder: String
    let note: Note?

    @State private var name: String
    @State private var date: Date
    @State private var icon: String

    init(folder: String, note: Note?) {
        self.folder = folder
        self.note = note
        let event = note.flatMap { Countdown.event(title: $0.title, body: $0.body) }
        let title = note?.title ?? ""
        _name = State(initialValue: title == "Untitled" ? "" : title)
        _date = State(initialValue: Self.date(event?.date) ?? Date())
        _icon = State(initialValue: event?.icon ?? Countdown.icon)
    }

    var body: some View {
        NavigationStack {
            Form {
                EntryField(label: "Name", prompt: "New Year", text: $name)
                DatePicker("Date", selection: $date, displayedComponents: .date)
                Section("Avatar") {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(36), spacing: 4), count: 6), spacing: 4) {
                        ForEach(FolderIcons.all) { spec in
                            let selected = spec.id == icon
                            Button { icon = spec.id } label: {
                                FolderIconView(iconID: spec.id, size: 18, lineWidth: 1.75)
                                    .foregroundStyle(theme.textColor)
                                    .frame(width: 34, height: 34)
                                    .background(selected ? theme.accentColor.opacity(0.22) : Color.clear)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(spec.label)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(note == nil ? "Add countdown" : "Edit countdown")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
            }
        }
        #if os(macOS)
        .frame(width: 480, height: 560)
        #endif
    }

    private func save() {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        let event = Countdown.Event(name: title, date: Countdown.today(date), icon: icon)
        let text = Countdown.body(event)
        if let note {
            store.replaceBody(note.id, with: text)
            if note.title != title { store.rename(note.id, to: title) }
        } else {
            store.createNamed(in: folder, body: text, name: title)
        }
        dismiss()
    }

    private static func date(_ iso: String?) -> Date? {
        guard let iso else { return nil }
        let parts = iso.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
}
