import SwiftUI

/// Household chores stored as notes in a House folder. The starter list is `shared/house-chores.json`.
/// Timed checks follow published guidance: an air filter at least every 3 months (ENERGY STAR),
/// a refrigerator water filter every 6 months (Whirlpool and GE), a monthly smoke alarm test (NFPA),
/// and a monthly tire pressure check (NHTSA).
enum House {
    /// The tile's number wheel.
    static let everyRange = 1...10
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

    /// 1 to 10, plus an older chore's larger interval so the wheel can still show it.
    static func everyChoices(_ current: Int) -> [Int] {
        let values = Array(everyRange)
        return values.contains(current) ? values : (values + [current]).sorted()
    }

    /// The tile's corner countdown: days, then weeks, months, and years as the gap grows. Matches `houseBadge` on the web.
    static func badge(days: Int) -> String {
        if days == 0 { return "Today" }
        let span = abs(days)
        let amount: String
        if span < 14 {
            amount = "\(span)d"
        } else if span < 60 {
            amount = "\(Int((Double(span) / 7).rounded()))w"
        } else if span < 730 {
            amount = "\(Int((Double(span) / 30.437).rounded()))mo"
        } else {
            amount = "\(Int((Double(span) / 365.25).rounded()))y"
        }
        return days < 0 ? "\(amount) late" : amount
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
    let folder: String
    @State private var adding = false
    @State private var editing: Note?

    private let columns = [GridItem(.adaptive(minimum: 168), spacing: 14)]

    private var notes: [Note] {
        store.ordered
            .filter { !$0.isTrashed && ($0.folder == folder || $0.folder.hasPrefix(folder + "/")) }
            .sorted { before($0, $1) }
    }

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(notes) { note in
                    HouseTile(
                        note: note,
                        onEdit: { editing = note },
                        onReset: { update(note.id) { $0.done = House.today() } },
                        onFrequency: { every, unit in update(note.id) { $0.every = every; $0.unit = unit } },
                        onRemove: { store.trash(note.id) }
                    )
                }
                Button { adding = true } label: {
                    Text("+")
                        .font(.system(size: 44, weight: .medium))
                        .foregroundStyle(theme.textColor)
                        .frame(maxWidth: .infinity, minHeight: 180)
                        .paperPlate()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add chore")
            }
            .padding(16)
        }
        .dearSectionBackground(theme.backgroundColor, pane: .editor)
        .sheet(isPresented: $adding) { HouseSheet(folder: folder, note: nil) }
        .sheet(item: $editing) { note in HouseSheet(folder: folder, note: note) }
    }

    /// Rewrites the chore from the note as it is now, so a reset and a wheel turn do not undo each other.
    private func update(_ id: Note.ID, _ change: (inout House.Chore) -> Void) {
        guard let note = store.ordered.first(where: { $0.id == id }),
              var chore = House.chore(title: note.title, body: note.body) else { return }
        chore.name = note.title == "Untitled" ? chore.name : note.title
        change(&chore)
        let text = House.body(chore)
        if text != note.body { store.replaceBody(note.id, with: text) }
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
    var onEdit: () -> Void
    var onReset: () -> Void
    var onFrequency: (Int, House.Unit) -> Void
    var onRemove: () -> Void
    @State private var every: Int
    @State private var unit: House.Unit

    init(note: Note, onEdit: @escaping () -> Void, onReset: @escaping () -> Void, onFrequency: @escaping (Int, House.Unit) -> Void, onRemove: @escaping () -> Void) {
        self.note = note
        self.onEdit = onEdit
        self.onReset = onReset
        self.onFrequency = onFrequency
        self.onRemove = onRemove
        let chore = House.chore(title: note.title, body: note.body)
        _every = State(initialValue: chore?.every ?? 1)
        _unit = State(initialValue: chore?.unit ?? .month)
    }

    private var status: House.Status { House.status(title: note.title, body: note.body) }
    private var chore: House.Chore? { House.chore(title: note.title, body: note.body) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Button("Reset", action: onReset)
                    .font(.system(size: 12, weight: .semibold))
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(chore == nil)
                    .accessibilityLabel("Reset \(note.title)")
                Spacer(minLength: 0)
                badge
                Button(action: onRemove) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(theme.textColor)
                        .frame(width: 26, height: 26)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(note.title)")
            }
            .padding(.bottom, 4)
            HouseName(text: note.title)
            if let chore {
                Text(chore.room)
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .textCase(.uppercase)
                    .foregroundStyle(theme.secondaryColor)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if chore != nil {
                HStack(spacing: 6) {
                    HouseWheel(label: "How many for \(note.title)", values: House.everyChoices(every), selection: $every) { "\($0)" }
                        .frame(width: 38)
                    HouseWheel(label: "Days, weeks, months, or years for \(note.title)", values: House.Unit.allCases, selection: $unit) { $0.title }
                        .frame(width: 78)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 180, alignment: .topLeading)
        .paperPlate()
        .contentShape(Rectangle())
        .onTapGesture(perform: onEdit)
        .onChange(of: chore) { _, _ in follow() }
        .task(id: "\(every)-\(unit.rawValue)") {
            // The wheels change as they scroll; save once they rest.
            guard let chore, chore.every != every || chore.unit != unit else { return }
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            onFrequency(every, unit)
        }
        .accessibilityElement(children: .contain)
    }

    private var badge: some View {
        let due = status.due
        return Text(status.days.map { House.badge(days: $0) } ?? "—")
            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
            .foregroundStyle(due ? theme.backgroundColor : theme.textColor)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(due ? theme.accentColor : theme.backgroundColor.opacity(0.8)))
            .overlay(Capsule().stroke(due ? theme.accentColor : theme.textColor.opacity(0.15), lineWidth: 1))
            .accessibilityLabel(status.label)
    }

    /// Picks up a change made on another device.
    private func follow() {
        guard let chore else { return }
        if every != chore.every { every = chore.every }
        if unit != chore.unit { unit = chore.unit }
    }
}

/// A chore name at the largest size that shows all of it in a fixed box, so a longer name gets a smaller font.
/// Matches `HouseName` on the web.
private struct HouseName: View {
    @Environment(\.dearTheme) private var theme
    let text: String
    private let height: CGFloat = 58

    var body: some View {
        ViewThatFits(in: .vertical) {
            option(18)
            option(16.5)
            option(15)
            option(13.5)
            option(12)
            option(11)
            Text(text)
                .font(.system(size: 10, weight: .semibold))
                .minimumScaleFactor(0.6)
        }
        .foregroundStyle(theme.textColor)
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: .topLeading)
    }

    private func option(_ size: CGFloat) -> some View {
        Text(text)
            .font(.system(size: size, weight: .semibold))
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A three-row scroll wheel. SwiftUI's wheel picker is iPhone-only and too tall for a tile.
struct HouseWheel<Value: Hashable>: View {
    @Environment(\.dearTheme) private var theme
    let label: String
    let values: [Value]
    @Binding var selection: Value
    let text: (Value) -> String
    @State private var centered: Value?
    private let row: CGFloat = 20

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 0) {
                ForEach(values, id: \.self) { value in
                    Text(text(value))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(value == selection ? theme.textColor : theme.secondaryColor)
                        .frame(maxWidth: .infinity)
                        .frame(height: row)
                        .contentShape(Rectangle())
                        .onTapGesture { withAnimation(.snappy) { centered = value } }
                        .id(value)
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.vertical, row, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $centered, anchor: .center)
        .frame(height: row * 3)
        .background {
            RoundedRectangle(cornerRadius: 6)
                .fill(theme.accentColor.opacity(0.14))
                .frame(height: row)
        }
        .mask {
            LinearGradient(stops: [
                .init(color: .clear, location: 0),
                .init(color: .black, location: 0.32),
                .init(color: .black, location: 0.68),
                .init(color: .clear, location: 1),
            ], startPoint: .top, endPoint: .bottom)
        }
        .onAppear { centered = selection }
        .onChange(of: centered) { _, value in
            if let value, value != selection { selection = value }
        }
        .onChange(of: selection) { _, value in
            if centered != value { centered = value }
        }
        .accessibilityRepresentation {
            Picker(label, selection: $selection) {
                ForEach(values, id: \.self) { value in Text(text(value)).tag(value) }
            }
        }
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
                Stepper(value: $every, in: House.everyRange.lowerBound...max(House.everyRange.upperBound, every)) { Text("Every \(every)") }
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
