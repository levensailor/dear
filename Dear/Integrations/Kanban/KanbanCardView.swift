import SwiftUI

/// What a lane or card can ask the board to do. The board owns the note and the card store.
struct KanbanActions {
    var move: (_ card: String, _ lane: String, _ index: Int) -> Void
    var remove: (_ card: String) -> Void
    var edit: (_ card: String, _ title: String?, _ text: String?) -> Void
    var addCard: (_ lane: String) -> Void
    var renameLane: (_ lane: String, _ name: String?) -> Void
    var startRename: (_ lane: String) -> Void
    var moveLane: (_ lane: String, _ index: Int) -> Void
    var removeLane: (_ lane: String) -> Void
    var drop: (KanbanDragEngine.Outcome) -> Void
}

struct KanbanCardView: View {
    @Environment(\.dearTheme) private var theme
    @Environment(\.dearChrome) private var chrome
    @Environment(\.bloodPalette) private var palette
    let card: Kanban.Card
    let lane: Kanban.Lane
    /// This card's place in its lane and the lane's size, for the move menu.
    let index: Int
    let count: Int
    let lanes: [Kanban.Lane]
    let engine: KanbanDragEngine
    @Binding var openCard: String?
    let actions: KanbanActions
    @State private var hovered = false

    private var open: Bool { openCard == card.id }
    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: chrome.flat ? chrome.boardRadius : 8, style: .continuous)
    }

    var body: some View {
        let source = engine.isDragging(.card, card.id)
        let marked = chrome.flat && (open || source || (hovered && chrome == .playstation))
        let edge = chrome.flat ? Color(hex: palette.line) : theme.textColor.opacity(0.12)
        Group {
            if open {
                KanbanCardEditor(card: card, actions: actions) { openCard = nil }
            } else {
                closed
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(chrome.flat ? Color(hex: palette.paper) : theme.backgroundColor, in: shape)
        .overlay(shape.fill(theme.textColor.opacity(hovered && !open ? 0.05 : 0)).allowsHitTesting(false))
        .opacity(source ? 0.4 : 1)
        .overlay {
            shape.strokeBorder(marked ? theme.accentInk : edge,
                               style: StrokeStyle(lineWidth: marked ? 2 : chrome.ruleWidth, dash: source && chrome.flat ? [5, 3] : []))
                .allowsHitTesting(false)
        }
        .kanbanFrame { engine.cardFrames[card.id] = $0 }
        #if os(macOS)
        .onHover { hovered = $0 }
        #endif
    }

    private var closed: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(card.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(theme.textColor)
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
            if !card.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text("…").foregroundStyle(theme.secondaryColor).accessibilityHidden(true)
            }
            #if os(iOS)
            // A long press drags the card on iPhone and iPad, so the move menu is a button rather than a context menu.
            Menu { menu } label: {
                KanbanGlyph(spec: KanbanGlyphs.more)
                    .foregroundStyle(theme.secondaryColor)
                    .frame(width: 28, height: 22)
                    .contentShape(Rectangle())
            }
            .accessibilityHidden(true)
            #endif
        }
        .contentShape(shape)
        .onTapGesture { openCard = card.id }
        .kanbanDraggable(engine, .card, id: card.id, title: card.title, onDrop: actions.drop)
        #if os(macOS)
        .contextMenu { menu }
        #endif
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(card.title)
        .accessibilityValue(card.text)
        .accessibilityHint("Opens the card. Actions move or remove it without dragging.")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { openCard = card.id }
        .accessibilityActions { menu }
    }

    @ViewBuilder private var menu: some View {
        Button("Open") { openCard = card.id }
        if index > 0 {
            Button("Move to Top") { actions.move(card.id, lane.id, 0) }
            Button("Move Up") { actions.move(card.id, lane.id, index - 1) }
        }
        if index < count - 1 {
            Button("Move Down") { actions.move(card.id, lane.id, index + 1) }
        }
        ForEach(lanes.filter { $0.id != lane.id }) { other in
            Button("Move to \(other.name)") { actions.move(card.id, other.id, Int.max) }
        }
        Button("Remove", role: .destructive) { actions.remove(card.id) }
    }
}

/// The open card: its name and details edit in place, and extra text shows only here. A click anywhere else on
/// the board closes it the way Done does (see `KanbanBoardView`).
private struct KanbanCardEditor: View {
    @Environment(\.dearTheme) private var theme
    let card: Kanban.Card
    let actions: KanbanActions
    let close: () -> Void
    @State private var title = ""
    @State private var text = ""
    @State private var save: Task<Void, Never>?
    @FocusState private var focused: Bool

    /// Text waits this long after typing stops before it saves, so a sentence is one record write.
    private static let saveDelay: Duration = .milliseconds(600)

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("Name", text: $title)
                .font(.subheadline.weight(.semibold))
                .textFieldStyle(.plain)
                .focused($focused)
                .onSubmit(done)
            TextField("Details", text: $text, axis: .vertical)
                .font(.footnote)
                .textFieldStyle(.plain)
                .lineLimit(3...8)
            HStack(spacing: 8) {
                Spacer()
                Button(action: remove) {
                    KanbanGlyph(spec: KanbanGlyphs.trash)
                        .frame(width: 26, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(theme.secondaryColor)
                .help("Remove")
                .accessibilityLabel("Remove card")
                Button("Done", action: done)
                    .designPromotedButton()
                    .controlSize(.small)
            }
        }
        .foregroundStyle(theme.textColor)
        .onAppear {
            title = card.title
            text = card.text
            focused = true
        }
        .onChange(of: title) { _, _ in later() }
        .onChange(of: text) { _, _ in later() }
        .onDisappear { commit() }
        .onEscape(perform: done)
    }

    private func later() {
        save?.cancel()
        save = Task { @MainActor in
            try? await Task.sleep(for: Self.saveDelay)
            guard !Task.isCancelled else { return }
            commit()
        }
    }

    private func commit() {
        save?.cancel()
        save = nil
        actions.edit(card.id, title, text)
    }

    private func done() {
        commit()
        close()
    }

    private func remove() {
        commit()
        actions.remove(card.id)
        close()
    }
}

extension View {
    /// Escape on a Mac. An iPhone or iPad closes with Done instead.
    @ViewBuilder func onEscape(perform action: @escaping () -> Void) -> some View {
        #if os(macOS)
        onExitCommand(perform: action)
        #else
        self
        #endif
    }
}
