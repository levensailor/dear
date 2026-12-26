import SwiftUI

/// Top 10 lists as tiles in the Accounts layout. Each slot is edited in place on the tile.
struct TopTenBoard: View {
    @Environment(NoteStore.self) private var store
    @Environment(\.dearTheme) private var theme
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    let folder: String
    @State private var adding = false

    private var wide: Bool {
        #if os(iOS)
        sizeClass != .compact
        #else
        true
        #endif
    }

    private var columns: [GridItem] {
        if wide { return [GridItem(.adaptive(minimum: 250), spacing: 18)] }
        return [GridItem(.adaptive(minimum: 240), spacing: 18)]
    }

    private var notes: [Note] {
        store.ordered
            .filter { !$0.isTrashed && ($0.folder == folder || $0.folder.hasPrefix(folder + "/")) }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 18) {
                ForEach(notes) { note in
                    TopTenTile(
                        note: note,
                        onSlot: { slot, value in save(note.id, slot: slot, value: value) },
                        onReorder: { entries in saveList(note.id, entries: entries) },
                        onRemove: { store.trash(note.id) }
                    )
                }
                Button { adding = true } label: {
                    Text("+")
                        .font(.system(size: 48, weight: .medium))
                        .foregroundStyle(theme.textColor)
                        .frame(maxWidth: .infinity, minHeight: 300)
                        .paperPlate()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("New Top 10 list")
            }
            .padding(18)
        }
        .dearSectionBackground(theme.backgroundColor, pane: .editor)
        .sheet(isPresented: $adding) { TopTenSheet(folder: folder, taken: notes.map(\.title)) }
    }

    /// Sets the slot on the note as it is now, so two quick edits on one tile keep both.
    private func save(_ id: Note.ID, slot: Int, value: String) {
        guard let note = store.ordered.first(where: { $0.id == id }) else { return }
        let current = store.currentBody(id)
        let text = TopTen.setting(current, topic: note.title, slot: slot, to: value)
        if text != current { store.replaceBody(id, with: text) }
    }

    private func saveList(_ id: Note.ID, entries: [String]) {
        guard let note = store.ordered.first(where: { $0.id == id }) else { return }
        let current = store.currentBody(id)
        let text = TopTen.replacing(current, topic: note.title, entries: entries)
        if text != current { store.replaceBody(id, with: text) }
    }
}

private struct TopTenTile: View {
    @Environment(\.dearTheme) private var theme
    let note: Note
    let onSlot: (Int, String) -> Void
    let onReorder: ([String]) -> Void
    let onRemove: () -> Void
    @State private var drafts: [String]
    @State private var showingRankOff = false
    @State private var showingGroup = false
    @State private var showingHistory = false
    @State private var showingPairwise = false
    @FocusState private var focused: Int?

    init(note: Note, onSlot: @escaping (Int, String) -> Void, onReorder: @escaping ([String]) -> Void, onRemove: @escaping () -> Void) {
        self.note = note
        self.onSlot = onSlot
        self.onReorder = onReorder
        self.onRemove = onRemove
        _drafts = State(initialValue: TopTen.entries(note.body))
    }

    private var entries: [String] { TopTen.entries(note.body) }
    private var heading: String { TopTen.heading(note.title) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(heading)
                .font(.system(size: 22, weight: .black))
                .textCase(.uppercase)
                .tracking(-0.3)
                .foregroundStyle(theme.textColor)
                .lineLimit(2)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, 28)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 2) {
                ForEach(0..<TopTen.slots, id: \.self) { at in slot(at) }
            }
            Divider()
            VStack(alignment: .leading, spacing: 6) {
            HStack {
                Button {
                    showingPairwise = true
                } label: {
                    Label("This or that", systemImage: "rectangle.split.2x1")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.secondaryColor)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("This or that for \(heading)")
                .accessibilityHint("Optional pairwise ranking. Dragging stays the default.")
                Button {
                    showingRankOff = true
                } label: {
                    Label("Rank-Off", systemImage: "arrow.up.arrow.down")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.secondaryColor)
                }
                .buttonStyle(.plain)
                .accessibilityHint(entries.filter { !$0.isEmpty }.count < TopTenSocial.minItems ? "Needs 3 filled slots" : "")
                Button {
                    showingGroup = true
                } label: {
                    Label("Group list", systemImage: "person.3")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.secondaryColor)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Group list for \(heading)")
                Spacer()
                Button {
                    showingHistory = true
                } label: {
                    let hasLive = TopTenChallengeService.activeChallenge(for: note.id.uuidString) != nil
                    Text(hasLive ? "Rank Offs •" : "Rank Offs")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(hasLive ? theme.accentColor : theme.secondaryColor)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Rank Offs for \(heading)")
            }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 300, alignment: .topLeading)
        .paperPlate()
        .contextMenu {
            Button("This or that…") { showingPairwise = true }
            Button("Start a Rank-Off…") { showingRankOff = true }
            Button("Start a group list…") { showingGroup = true }
            Button("Rank Offs…") { showingHistory = true }
        }
        .sheet(isPresented: $showingPairwise) {
            TopTenPairwiseSheet(note: note, onSave: onReorder)
        }
        .sheet(isPresented: $showingRankOff) {
            TopTenRankOffSheet(note: note)
        }
        .sheet(isPresented: $showingGroup) {
            TopTenRankOffSheet(note: note, mode: .group)
        }
        .sheet(isPresented: $showingHistory) {
            TopTenHistorySheet(note: note)
        }
        .overlay(alignment: .topTrailing) {
            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(theme.textColor)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(heading)")
            .padding(8)
        }
        .onChange(of: focused) { old, _ in
            if let old { commit(old) }
        }
        .onChange(of: entries) { _, value in follow(value) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(heading)
    }

    private func slot(_ at: Int) -> some View {
        HStack(spacing: 8) {
            Text("\(at + 1)")
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(theme.secondaryColor)
                .frame(width: 22, alignment: .trailing)
                .accessibilityHidden(true)
                .draggable(String(at))
            TextField("—", text: Binding(get: { drafts[at] }, set: { drafts[at] = $0 }))
                .textFieldStyle(.plain)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(theme.textColor)
                .lineLimit(1)
                .focused($focused, equals: at)
                .submitLabel(at + 1 < TopTen.slots ? .next : .done)
                .onSubmit {
                    commit(at)
                    focused = at + 1 < TopTen.slots ? at + 1 : nil
                }
                #if os(macOS)
                .onExitCommand {
                    drafts[at] = entries[at]
                    focused = nil
                }
                #endif
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 6).fill(focused == at ? theme.backgroundColor : Color.clear))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(focused == at ? theme.accentColor : Color.clear, lineWidth: 1))
                .accessibilityLabel("\(heading) number \(at + 1)")
        }
        .dropDestination(for: String.self) { items, _ in
            guard let raw = items.first, let from = Int(raw), from != at else { return false }
            let next = TopTenPairwise.move(drafts, from: from, to: at)
            drafts = next
            onReorder(next)
            return true
        }
        #if os(iOS)
        .frame(minHeight: 32)
        #endif
    }

    private func commit(_ at: Int) {
        let value = drafts[at].trimmingCharacters(in: .whitespacesAndNewlines)
        if value != drafts[at] { drafts[at] = value }
        if value != entries[at] { onSlot(at, value) }
    }

    /// Picks up a change made on another device, leaving the slot being typed in alone.
    private func follow(_ value: [String]) {
        for at in 0..<TopTen.slots where at != focused && drafts[at] != value[at] {
            drafts[at] = value[at]
        }
    }
}

private struct TopTenSheet: View {
    @Environment(NoteStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let folder: String
    let taken: [String]
    @State private var topic = ""

    private var clean: String {
        topic.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private var duplicate: Bool { !clean.isEmpty && TopTen.missing(existing: taken, topics: [clean]).isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                EntryField(label: "Topic", prompt: "Concerts", text: $topic)
                if duplicate {
                    Text("There is already a list for that topic.")
                        .font(.callout)
                        .foregroundStyle(.red)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("New Top 10 list")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Create") { save() }.disabled(clean.isEmpty || duplicate) }
            }
        }
        #if os(macOS)
        .frame(width: 420, height: 220)
        #endif
    }

    private func save() {
        guard !clean.isEmpty, !duplicate else { return }
        store.createNamed(in: folder, body: TopTen.body(topic: clean), name: clean)
        dismiss()
    }
}
