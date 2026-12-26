import SwiftUI

struct TopTenPairwiseSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dearTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let note: Note
    let onSave: ([String]) -> Void

    @State private var ranked: [String]
    @State private var draft = ""
    @State private var error = ""
    @State private var session: PairwiseSession?
    @State private var phase: Phase
    @State private var revision = 0
    @FocusState private var adding: Bool

    private enum Phase { case menu, add, compare, done }

    init(note: Note, onSave: @escaping ([String]) -> Void) {
        self.note = note
        self.onSave = onSave
        let filled = TopTenPairwise.filled(TopTen.entries(note.body))
        _ranked = State(initialValue: filled)
        _phase = State(initialValue: filled.isEmpty ? .add : .menu)
    }

    private var heading: String { TopTen.heading(note.title) }
    private var view: PairwiseView? {
        _ = revision
        return session?.view()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("This or that · \(heading)").font(.headline)
            Text("Optional. Dragging and typing stay the usual way to rank. Esc leaves this builder.")
                .font(.subheadline)
                .foregroundStyle(theme.secondaryColor)

            switch phase {
            case .menu: menu
            case .add: add
            case .compare: compare
            case .done: done
            }
        }
        .padding(20)
        .focusable()
        #if os(macOS)
        .frame(width: 460)
        .onExitCommand { dismiss() }
        .onKeyPress(.leftArrow) {
            guard phase == .compare else { return .ignored }
            choose(.left)
            return .handled
        }
        .onKeyPress(.rightArrow) {
            guard phase == .compare else { return .ignored }
            choose(.right)
            return .handled
        }
        #endif
        .onAppear { if phase == .add { adding = true } }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.15), value: phase)
    }

    private var menu: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Fill the list one item at a time, or re-rank what you already have. You can stop whenever you want.")
            HStack {
                Spacer()
                if ranked.count < TopTen.slots {
                    Button("Add items") { phase = .add; adding = true }
                        .keyboardShortcut(.defaultAction)
                }
                if ranked.count >= 2 {
                    Button("Re-rank this list") { startRerank() }
                }
                Button("Not now") { dismiss() }
            }
        }
    }

    private var add: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("\(ranked.count) of \(TopTen.slots) placed.")
                .foregroundStyle(theme.secondaryColor)
            if !ranked.isEmpty {
                ForEach(Array(ranked.enumerated()), id: \.offset) { at, item in
                    Text("\(at + 1). \(item)")
                }
            }
            TextField("New item", text: $draft)
                .focused($adding)
                .onSubmit { startInsert() }
            if !error.isEmpty {
                Text(error).foregroundStyle(.red).accessibilityAddTraits(.isStaticText)
            }
            HStack {
                Spacer()
                Button("Place it") { startInsert() }
                    .keyboardShortcut(.defaultAction)
                if ranked.count >= 2 { Button("Re-rank this list") { startRerank() } }
                Button("Done") { dismiss() }
            }
        }
    }

    @ViewBuilder
    private var compare: some View {
        if let view, let left = view.left, let right = view.right {
            Text("comparison \(view.comparison) of up to \(view.maxComparisons). Left and right arrows choose. Esc exits.")
                .font(.caption)
                .foregroundStyle(theme.secondaryColor)
                .accessibilityLabel("comparison \(view.comparison) of up to \(view.maxComparisons)")
            HStack(spacing: 10) {
                choice(side: "Left", item: left, hint: "Left: \(left). Choose with left arrow.") { choose(.left) }
                choice(side: "Right", item: right, hint: "Right: \(right). Choose with right arrow.") { choose(.right) }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Which is better? Left: \(left). Right: \(right). Left arrow chooses \(left). Right arrow chooses \(right).")
            HStack {
                Button("Skip") { session?.skip(); refresh() }
                Button("Undo") { session?.undo(); refresh(keepGoing: true) }
                Button("Too close to call") { session?.tooClose(); refresh() }
                if view.mode == .rerank {
                    Button("Stop and keep order") { session?.stop(); refresh() }
                }
            }
        }
    }

    private var done: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Saved this order on the list.")
            ForEach(Array(ranked.enumerated()), id: \.offset) { at, item in
                Text("\(at + 1). \(item)")
            }
            HStack {
                Spacer()
                if ranked.count < TopTen.slots {
                    Button("Add another") { phase = .add; adding = true }
                }
                Button("Close") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func choice(side: String, item: String, hint: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                Text(side.uppercased())
                    .font(.caption.weight(.bold))
                    .foregroundStyle(theme.secondaryColor)
                Text(item).font(.title3.weight(.semibold)).foregroundStyle(theme.textColor)
            }
            .frame(maxWidth: .infinity, minHeight: 88, alignment: .leading)
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12).stroke(theme.secondaryColor.opacity(0.35)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(hint)
    }

    private func persist(_ next: [String]) {
        ranked = next
        onSave(TopTenPairwise.pad(next))
    }

    private func startInsert() {
        let clean = TopTenPairwise.clean(draft)
        if clean.isEmpty { error = "Type an item to add."; return }
        if ranked.count >= TopTen.slots { error = "This list already has 10 items."; return }
        if ranked.contains(where: { TopTenPairwise.sameItem($0, clean) }) {
            error = "That item is already on the list."
            return
        }
        error = ""
        draft = ""
        let next = PairwiseSession.insert(ranked: ranked, item: clean)
        session = next
        if next.view().done {
            persist(next.view().ranked)
            session = nil
            phase = next.view().ranked.count >= TopTen.slots ? .done : .add
            adding = true
        } else {
            phase = .compare
        }
    }

    private func startRerank() {
        let next = PairwiseSession.rerank(ranked)
        session = next
        if next.view().done {
            persist(next.view().ranked)
            session = nil
            phase = .done
        } else {
            phase = .compare
        }
    }

    private func choose(_ side: PairSide) {
        session?.choose(side)
        refresh()
    }

    private func refresh(keepGoing: Bool = false) {
        revision += 1
        guard let session else { return }
        let end = session.view()
        if keepGoing || !end.done { return }
        if !end.skippedItem { persist(end.ranked) }
        self.session = nil
        phase = (end.ranked.count >= TopTen.slots || end.mode == .rerank) ? .done : .add
        if phase == .add { adding = true }
    }
}
