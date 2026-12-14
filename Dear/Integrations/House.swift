import SwiftUI

/// Household chores stored as notes in a House folder. The starter list is `shared/house-chores.json`.
/// Intervals match the web scheduler: weekly surfaces, monthly deeper cleans, an air filter at least
/// every 3 months (ENERGY STAR), a refrigerator water filter every 6 months (Whirlpool and GE),
/// a monthly smoke and CO test (NFPA), a yearly dryer-vent clean, and a yearly water-heater flush.
enum House {
    struct Seed: Decodable {
        var room: String
        var name: String
        var every: Int
        var unit: String
    }

    enum Unit: String, CaseIterable, Identifiable {
        case day, week, month, year
        var id: String { rawValue }
        var title: String {
            switch self {
            case .day: "Days"
            case .week: "Weeks"
            case .month: "Months"
            case .year: "Years"
            }
        }
    }

    struct Chore: Equatable {
        var room: String
        var name: String
        var every: Int
        var unit: Unit
        var done: String
    }

    struct Status {
        var days: Int?
        var label: String
        var due: Bool { (days ?? 1) <= 0 }
    }

    static let seeds: [Seed] = {
        let url = Bundle.main.url(forResource: "house-chores", withExtension: "json")
            ?? Bundle.main.url(forResource: "house-chores", withExtension: "json", subdirectory: "shared")
        guard let url, let data = try? Data(contentsOf: url), let rows = try? JSONDecoder().decode([Seed].self, from: data) else { return [] }
        return rows
    }()

    static func isHouseRoot(_ folder: String) -> Bool {
        folder.range(of: #"^House(?: \d+)?$"#, options: .regularExpression) != nil
    }

    static func isHouseTree(_ folder: String) -> Bool {
        guard let top = folder.split(separator: "/").first else { return false }
        return isHouseRoot(String(top))
    }

    static func today(_ now: Date = Date()) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let parts = calendar.dateComponents([.year, .month, .day], from: now)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func body(_ chore: Chore) -> String {
        """
        ---
        room: \(quote(chore.room))
        every: \(chore.every)
        unit: \(chore.unit.rawValue)
        done: \(quote(chore.done))
        ---

        # \(chore.name)
        """
    }

    static func chore(title: String, body: String) -> Chore? {
        guard let everyText = SkillsSync.field("every", in: body), let every = Int(everyText), (1...120).contains(every),
              let unit = Unit(rawValue: SkillsSync.field("unit", in: body) ?? ""),
              let done = SkillsSync.field("done", in: body), valid(done) else { return nil }
        let room = SkillsSync.field("room", in: body)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = title == "Untitled" ? "" : title
        return Chore(room: room?.isEmpty == false ? room! : "House", name: name, every: every, unit: unit, done: done)
    }

    static func status(title: String, body: String, now: String = today()) -> Status {
        guard let chore = chore(title: title, body: body), let due = add(chore.done, every: chore.every, unit: chore.unit),
              let days = dayNumber(due).flatMap({ dueDay in dayNumber(now).map { dueDay - $0 } }) else {
            return Status(days: nil, label: "Set a schedule")
        }
        return Status(days: days, label: label(days: days, unit: chore.unit))
    }

    static func everyText(_ every: Int, _ unit: Unit) -> String {
        if every == 1 { return "Every \(unit.rawValue)" }
        return "Every \(every) \(unit.rawValue)s"
    }

    static func add(_ done: String, every: Int, unit: Unit) -> String? {
        let parts = done.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        let year = parts[0]
        let month = parts[1]
        let day = parts[2]
        switch unit {
        case .month:
            let total = month - 1 + every
            let nextYear = year + Int(floor(Double(total) / 12))
            let nextMonth = ((total % 12) + 12) % 12
            return format(clamp(year: nextYear, monthIndex: nextMonth, day: day))
        case .year:
            return format(clamp(year: year + every, monthIndex: month - 1, day: day))
        case .day, .week:
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(secondsFromGMT: 0)!
            guard let start = calendar.date(from: DateComponents(year: year, month: month, day: day)),
                  let next = calendar.date(byAdding: .day, value: unit == .week ? every * 7 : every, to: start) else { return nil }
            let parts = calendar.dateComponents([.year, .month, .day], from: next)
            return format(year: parts.year ?? year, month: parts.month ?? month, day: parts.day ?? day)
        }
    }

    static func label(days: Int, unit: Unit) -> String {
        if days == 0 { return "Due today" }
        let overdue = days < 0
        let span = abs(days)
        let tail = overdue ? "overdue" : "left"
        let monthScale = unit == .month || unit == .year
        if span >= (monthScale ? 28 : 60) {
            let months = max(1, Int((Double(span) / 30.437).rounded()))
            return "\(months) \(months == 1 ? "month" : "months") \(tail)"
        }
        if span >= 14 {
            let weeks = max(1, Int((Double(span) / 7.0).rounded()))
            return "\(weeks) \(weeks == 1 ? "week" : "weeks") \(tail)"
        }
        return "\(span) \(span == 1 ? "day" : "days") \(tail)"
    }

    private static func valid(_ value: String) -> Bool {
        let parts = value.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, value.count == 10, (1...12).contains(parts[1]), parts[2] >= 1 else { return false }
        let clamped = clamp(year: parts[0], monthIndex: parts[1] - 1, day: parts[2])
        return format(clamped) == value
    }

    private static func clamp(year: Int, monthIndex: Int, day: Int) -> (year: Int, month: Int, day: Int) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let last = calendar.range(of: .day, in: .month, for: calendar.date(from: DateComponents(year: year, month: monthIndex + 1, day: 1)) ?? Date())?.count ?? day
        return (year, monthIndex + 1, min(day, last))
    }

    private static func format(_ parts: (year: Int, month: Int, day: Int)) -> String {
        format(year: parts.year, month: parts.month, day: parts.day)
    }

    private static func format(year: Int, month: Int, day: Int) -> String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    private static func dayNumber(_ iso: String) -> Int? {
        let parts = iso.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        guard let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else { return nil }
        let start = calendar.date(from: DateComponents(year: 1970, month: 1, day: 1)) ?? date
        return calendar.dateComponents([.day], from: start, to: date).day
    }

    private static func quote(_ value: String) -> String {
        let clean = value
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\"", with: "")
            .replacingOccurrences(of: "\\", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return "\"\(clean)\""
    }
}

struct HouseBoard: View {
    @Environment(NoteStore.self) private var store
    @Environment(\.dearTheme) private var theme
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    let folder: String
    @State private var adding = false
    @State private var editing: Note?

    private var wide: Bool {
        #if os(iOS)
        sizeClass != .compact
        #else
        true
        #endif
    }

    private var columns: [GridItem] {
        if wide { return Array(repeating: GridItem(.flexible(), spacing: 18), count: 4) }
        return [GridItem(.adaptive(minimum: 240), spacing: 18)]
    }

    private var notes: [Note] {
        store.ordered
            .filter { !$0.isTrashed && ($0.folder == folder || $0.folder.hasPrefix(folder + "/")) }
            .sorted { before($0, $1) }
    }

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 18) {
                ForEach(notes) { note in
                    HouseTile(note: note, scale: wide ? 0.75 : 1, onEdit: { editing = note }, onDone: { markDone(note) }, onRemove: { store.trash(note.id) })
                }
                Button { adding = true } label: {
                    Text("+")
                        .font(.system(size: 64 * (wide ? 0.75 : 1), weight: .medium))
                        .foregroundStyle(theme.textColor)
                        .frame(maxWidth: .infinity, minHeight: 300)
                        .background {
                            Rectangle()
                                .fill(theme.backgroundColor)
                                .overlay(Rectangle().stroke(Color.black, lineWidth: 3))
                                .shadow(color: .black, radius: 0, x: 4, y: 4)
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add chore")
            }
            .padding(18)
        }
        .background(theme.backgroundColor)
        .sheet(isPresented: $adding) { HouseSheet(folder: folder, note: nil) }
        .sheet(item: $editing) { note in HouseSheet(folder: folder, note: note) }
    }

    private func markDone(_ note: Note) {
        guard var chore = House.chore(title: note.title, body: note.body) else { return }
        chore.done = House.today()
        chore.name = note.title == "Untitled" ? chore.name : note.title
        store.replaceBody(note.id, with: House.body(chore))
    }

    private func before(_ a: Note, _ b: Note) -> Bool {
        let left = House.status(title: a.title, body: a.body).days ?? Int.max
        let right = House.status(title: b.title, body: b.body).days ?? Int.max
        if left != right { return left < right }
        return a.title.localizedStandardCompare(b.title) == .orderedAscending
    }
}

private struct HouseTile: View {
    @Environment(\.dearTheme) private var theme
    let note: Note
    var scale: Double = 1
    var onEdit: () -> Void
    var onDone: () -> Void
    var onRemove: () -> Void

    private var status: House.Status { House.status(title: note.title, body: note.body) }
    private var chore: House.Chore? { House.chore(title: note.title, body: note.body) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(status.label)
                .font(.system(size: 28 * scale, weight: .bold, design: .rounded))
                .foregroundStyle(status.due ? theme.accentColor : theme.textColor)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(note.title)
                .font(.system(size: 16 * scale, weight: .semibold))
                .foregroundStyle(theme.textColor)
                .fixedSize(horizontal: false, vertical: true)
            if let chore {
                Text("\(chore.room) · \(House.everyText(chore.every, chore.unit))")
                    .font(.system(size: 11 * scale, weight: .bold, design: .monospaced))
                    .textCase(.uppercase)
                    .foregroundStyle(theme.secondaryColor)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 300, alignment: .topLeading)
        .background {
            Rectangle()
                .fill(theme.backgroundColor)
                .overlay(Rectangle().stroke(Color.black, lineWidth: 3))
                .shadow(color: .black, radius: 0, x: 4, y: 4)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onEdit)
        .overlay(alignment: .topTrailing) {
            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.system(size: 13 * scale, weight: .bold))
                    .foregroundStyle(theme.textColor)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(note.title)")
            .padding(8)
        }
        .overlay(alignment: .bottomLeading) {
            Button("Done", action: onDone)
                .font(.system(size: 14 * scale, weight: .semibold))
                .buttonStyle(.bordered)
                .disabled(chore == nil)
                .accessibilityLabel("Mark \(note.title) done")
                .padding(12)
        }
        .accessibilityElement(children: .contain)
    }
}

private struct HouseSheet: View {
    @Environment(NoteStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let folder: String
    let note: Note?

    @State private var name: String
    @State private var room: String
    @State private var every: Int
    @State private var unit: House.Unit
    @State private var done: Date

    init(folder: String, note: Note?) {
        self.folder = folder
        self.note = note
        let chore = note.flatMap { House.chore(title: $0.title, body: $0.body) }
        let title = note?.title ?? ""
        _name = State(initialValue: title == "Untitled" ? "" : title)
        _room = State(initialValue: chore?.room ?? "Kitchen")
        _every = State(initialValue: chore?.every ?? 1)
        _unit = State(initialValue: chore?.unit ?? .month)
        _done = State(initialValue: Self.date(chore?.done) ?? Date())
    }

    var body: some View {
        NavigationStack {
            Form {
                EntryField(label: "Name", prompt: "Replace or clean the air filter", text: $name)
                EntryField(label: "Room", prompt: "Kitchen", text: $room)
                Stepper(value: $every, in: 1...120) { Text("Every \(every)") }
                Picker("Unit", selection: $unit) {
                    ForEach(House.Unit.allCases) { item in Text(item.title).tag(item) }
                }
                DatePicker("Last done", selection: $done, displayedComponents: .date)
            }
            .formStyle(.grouped)
            .navigationTitle(note == nil ? "Add chore" : "Edit chore")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
            }
        }
        #if os(macOS)
        .frame(width: 480, height: 460)
        #endif
    }

    private func save() {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        let place = room.trimmingCharacters(in: .whitespacesAndNewlines)
        let chore = House.Chore(room: place.isEmpty ? "House" : place, name: title, every: every, unit: unit, done: House.today(done))
        let text = House.body(chore)
        if let note {
            store.replaceBody(note.id, with: text)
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
