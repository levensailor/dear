import SwiftUI

/// A board fills the middle and right panes, the way House does. Lanes scroll up and down, the board scrolls
/// sideways, and on a phone one lane fills the screen at a time.
struct KanbanBoardView: View {
    @Environment(NoteStore.self) private var store
    @Environment(\.dearTheme) private var theme
    @Environment(\.dearChrome) private var chrome
    @Environment(\.undoManager) private var undoManager
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    let folder: String

    @State private var engine = KanbanDragEngine()
    @State private var openCard: String?
    @State private var renaming: String?
    @State private var undoMessage: String?
    @State private var undoAction: (() -> Void)?
    @State private var undoToken = UUID()
    @State private var poof: CGPoint?
    @State private var removals = 0
    @State private var position = ScrollPosition(edge: .leading)
    @State private var offset: CGFloat = 0
    @State private var maxOffset: CGFloat = 0

    private static let laneWidth: CGFloat = 272
    private static let gap: CGFloat = 16
    private static let scrollStep: CGFloat = 14
    private static let undoSeconds: Duration = .seconds(5)

    private var compact: Bool {
        #if os(iOS)
        sizeClass == .compact
        #else
        false
        #endif
    }

    var body: some View {
        Group {
            if let note = Kanban.boardNote(in: folder, store: store), let doc = Kanban.parse(store.currentBody(note.id)) {
                board(note: note, doc: doc)
            } else {
                Text("Loading board…")
                    .foregroundStyle(theme.secondaryColor)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .dearSectionBackground(theme.backgroundColor, pane: .editor)
        .onChange(of: engine.dragging) { _, dragging in store.kanban.hold(dragging) }
        .onDisappear { store.kanban.hold(false) }
    }

    private func board(note: Note, doc: Kanban.Doc) -> some View {
        let lanes = Kanban.sortedLanes(doc)
        let placed = Kanban.place(doc, store.kanban.cards(board: note.id))
        engine.laneOrder = lanes.map(\.id)
        engine.laneCards = placed.mapValues { $0.map(\.id) }
        let actions = makeActions(note: note, doc: doc, lanes: lanes, placed: placed)
        return VStack(spacing: 0) {
            if !store.kanban.problem.isEmpty {
                Text(store.kanban.problem)
                    .font(.footnote)
                    .foregroundStyle(theme.secondaryColor)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Self.gap)
                    .padding(.top, 12)
            }
            if compact { laneStrip(lanes) }
            lanesView(lanes: lanes, placed: placed, actions: actions)
        }
        .simultaneousGesture(SpatialTapGesture(coordinateSpace: .named(KanbanDragEngine.space)).onEnded { value in
            closeOpenCard(outside: value.location)
        })
        .coordinateSpace(.named(KanbanDragEngine.space))
        .overlay { KanbanDragLayer(engine: engine, poof: poof) }
        .overlay(alignment: .bottom) { undoToast }
        .task(id: engine.edge) { await scrollWhileAtEdge(lanes: lanes) }
        .sensoryFeedback(.impact(weight: .light), trigger: engine.lifts)
        .sensoryFeedback(.success, trigger: removals)
    }

    private func lanesView(lanes: [Kanban.Lane], placed: [String: [Kanban.Card]], actions: KanbanActions) -> some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: Self.gap) {
                ForEach(lanes) { lane in
                    KanbanLaneView(lane: lane, cards: placed[lane.id] ?? [], lanes: lanes, engine: engine, openCard: $openCard,
                                   renaming: renaming == lane.id, actions: actions)
                        .containerRelativeFrame(.horizontal) { width, _ in compact ? width - 2 * Self.gap - 24 : Self.laneWidth }
                        .id(lane.id)
                }
                Button { addLane() } label: {
                    KanbanGlyph(spec: KanbanGlyphs.plus, size: 22)
                        .foregroundStyle(theme.secondaryColor)
                        .frame(width: Self.laneWidth - 52)
                        .frame(maxHeight: .infinity)
                        .overlay(RoundedRectangle(cornerRadius: chrome.flat ? chrome.boardRadius : 12, style: .continuous)
                            .strokeBorder(theme.textColor.opacity(0.25), style: StrokeStyle(lineWidth: chrome.ruleWidth, dash: [5])))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add lane")
                .id(Self.addLaneID)
            }
            .padding(Self.gap)
            .scrollTargetLayout()
        }
        .scrollPosition($position)
        .modifier(LanePaging(enabled: compact))
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        #if os(iOS)
        .scrollDisabled(engine.dragging)
        #endif
        .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentOffset.x }) { _, value in offset = value }
        .onScrollGeometryChange(for: CGFloat.self, of: { max(0, $0.contentSize.width - $0.containerSize.width) }) { _, value in maxOffset = value }
        .kanbanFrame { engine.boardFrame = $0 }
    }

    private static let addLaneID = "kanban-add-lane"

    private func laneStrip(_ lanes: [Kanban.Lane]) -> some View {
        let current = position.viewID(type: String.self) ?? lanes.first?.id
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(lanes) { lane in
                    Button(lane.name) { withAnimation(.snappy) { position.scrollTo(id: lane.id) } }
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(current == lane.id ? theme.textColor : theme.secondaryColor)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .overlay(RoundedRectangle(cornerRadius: chrome.flat ? chrome.geometry.row : 100)
                            .strokeBorder(current == lane.id ? theme.textColor : theme.textColor.opacity(0.15), lineWidth: 1))
                        .buttonStyle(.plain)
                        .designTab(active: current == lane.id)
                }
            }
            .padding(.horizontal, Self.gap)
            .padding(.top, 10)
        }
    }

    @ViewBuilder private var undoToast: some View {
        if let undoMessage {
            HStack(spacing: 10) {
                Text(undoMessage).lineLimit(1)
                Button {
                    undoAction?()
                    dismissUndo()
                } label: {
                    HStack(spacing: 4) {
                        KanbanGlyph(spec: KanbanGlyphs.undo, size: 14)
                        Text("Undo").fontWeight(.semibold)
                    }
                }
                .buttonStyle(.plain)
                Button(action: dismissUndo) { KanbanGlyph(spec: KanbanGlyphs.close, size: 14) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Dismiss")
            }
            .font(.subheadline)
            .foregroundStyle(theme.backgroundColor)
            .padding(.vertical, 8)
            .padding(.horizontal, 14)
            .background(theme.textColor, in: RoundedRectangle(cornerRadius: chrome.flat ? chrome.geometry.field : 10, style: .continuous))
            .shadow(color: .black.opacity(chrome == .te || chrome == .liquid ? 0.18 : 0), radius: 14, y: 6)
            .padding(.bottom, 18)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: undoToken) {
                try? await Task.sleep(for: Self.undoSeconds)
                guard !Task.isCancelled else { return }
                withAnimation(.snappy) { self.undoMessage = nil }
                undoAction = nil
            }
        }
    }

    // MARK: Actions

    private func makeActions(note: Note, doc: Kanban.Doc, lanes: [Kanban.Lane], placed: [String: [Kanban.Card]]) -> KanbanActions {
        let board = note.id
        let laneName = { (id: String) in lanes.first { $0.id == id }?.name ?? "" }
        let update = { (change: (Kanban.Doc) -> Kanban.Doc) in
            let next = Kanban.body(change(doc))
            guard next != store.currentBody(note.id) else { return }
            withAnimation(.snappy) { store.replaceBody(note.id, with: next) }
        }
        let moveCard = { (id: String, lane: String, index: Int) in
            let cards = store.kanban.cards(board: board)
            guard let moved = Kanban.move(doc, cards, card: id, to: lane, index: index, now: Kanban.now()) else { return }
            withAnimation(.snappy) { store.kanban.change(moved) }
            let size = (placed[lane] ?? []).filter { $0.id != id }.count + 1
            announce("Moved \(moved.title) to \(laneName(lane)), position \(min(index, size - 1) + 1) of \(size).")
        }
        let removeCard = { (id: String) in
            guard let before = withAnimation(.spring(response: 0.32, dampingFraction: 0.75), { store.kanban.trash(id) }) else { return }
            removals += 1
            announce("Removed \(before.title).")
            offerUndo("Removed “\(before.title)”") { withAnimation(.snappy) { store.kanban.restore(id) } }
        }
        let removeLane = { (id: String) in
            guard let lane = doc.lanes.first(where: { $0.id == id }) else { return }
            let freshID = Kanban.newID()
            update { Kanban.deleteLane($0, lane: id, freshID: freshID) }
            let trashed = store.kanban.trashLane(board: board, lane: id)
            removals += 1
            announce("Removed lane \(lane.name).")
            offerUndo("Removed lane “\(lane.name)”") {
                guard let current = Kanban.parse(store.currentBody(note.id)) else { return }
                if !current.lanes.contains(where: { $0.id == id }) {
                    var back = current
                    var restored = lane
                    restored.rev = lane.rev + 2
                    back.lanes.append(restored)
                    withAnimation(.snappy) { store.replaceBody(note.id, with: Kanban.body(back)) }
                }
                for card in trashed { store.kanban.restore(card) }
            }
        }
        let moveLane = { (id: String, index: Int) in
            update { Kanban.moveLane($0, lane: id, to: index) }
            announce("Moved lane \(laneName(id)) to position \(index + 1) of \(lanes.count).")
        }
        return KanbanActions(
            move: moveCard,
            remove: removeCard,
            edit: { id, title, text in
                guard let card = store.kanban.card(id), let next = Kanban.edit(card, title: title, text: text, now: Kanban.now()) else { return }
                store.kanban.change(next)
            },
            addCard: { lane in
                let card = Kanban.newCard(board: board.uuidString, lane: lane, after: (placed[lane] ?? []).last?.rank, now: Kanban.now())
                withAnimation(.snappy) { store.kanban.change(card) }
                openCard = card.id
                announce("Added a card to \(laneName(lane)).")
            },
            renameLane: { id, name in
                renaming = nil
                guard let name else { return }
                update { Kanban.renameLane($0, lane: id, name: name) }
            },
            startRename: { renaming = $0 },
            moveLane: moveLane,
            removeLane: removeLane,
            drop: { outcome in
                switch outcome {
                case .none:
                    break
                case .remove(let item):
                    poof = engine.location
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(320))
                        poof = nil
                    }
                    if item.kind == .card { removeCard(item.id) } else { removeLane(item.id) }
                case .move(let item, .card(let lane, let index)):
                    if item.kind == .card { moveCard(item.id, lane, index) }
                case .move(let item, .lane(let index)):
                    if item.kind == .lane { moveLane(item.id, index) }
                }
            }
        )
    }

    /// A click anywhere but the open card saves and closes it, the way Done does; the editor saves as it goes away.
    private func closeOpenCard(outside point: CGPoint) {
        guard let id = openCard, let frame = engine.cardFrames[id], !frame.contains(point), openCard == id else { return }
        openCard = nil
    }

    private func addLane() {
        guard let note = Kanban.boardNote(in: folder, store: store), let doc = Kanban.parse(store.currentBody(note.id)) else { return }
        let id = Kanban.newID()
        withAnimation(.snappy) { store.replaceBody(note.id, with: Kanban.body(Kanban.addLane(doc, id: id))) }
        renaming = id
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(50))
            withAnimation(.snappy) { position.scrollTo(id: id) }
        }
    }

    private func offerUndo(_ message: String, _ action: @escaping () -> Void) {
        undoAction = action
        undoToken = UUID()
        withAnimation(.snappy) { undoMessage = message }
        undoManager?.registerUndo(withTarget: store.kanban) { _ in
            MainActor.assumeIsolated { action() }
        }
        undoManager?.setActionName(message)
    }

    private func dismissUndo() {
        withAnimation(.snappy) { undoMessage = nil }
        undoAction = nil
    }

    private func announce(_ text: String) {
        AccessibilityNotification.Announcement(text).post()
    }

    /// Near the left or right edge during a drag, the board scrolls; on a phone it turns to the next lane.
    private func scrollWhileAtEdge(lanes: [Kanban.Lane]) async {
        let direction = engine.edge
        guard direction != 0 else { return }
        while !Task.isCancelled {
            if compact {
                let ids = lanes.map(\.id)
                let current = position.viewID(type: String.self).flatMap { ids.firstIndex(of: $0) } ?? 0
                let next = current + direction
                guard ids.indices.contains(next) else { return }
                withAnimation(.snappy) { position.scrollTo(id: ids[next]) }
                try? await Task.sleep(for: .milliseconds(600))
            } else {
                let next = min(max(0, offset + CGFloat(direction) * Self.scrollStep), maxOffset)
                if next == offset { return }
                position.scrollTo(x: next)
                offset = next
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }
}

/// The lifted card or lane under the pointer. Only this view reads where the pointer is, so a move redraws the preview and
/// not every lane and card.
private struct KanbanDragLayer: View {
    @Environment(\.dearTheme) private var theme
    @Environment(\.dearChrome) private var chrome
    let engine: KanbanDragEngine
    let poof: CGPoint?

    var body: some View {
        ZStack {
            if let item = engine.item {
                preview(item)
                    .position(x: engine.location.x - item.grab.width + item.origin.width / 2,
                              y: engine.location.y - item.grab.height + item.origin.height / 2)
                if engine.armed {
                    Label("Remove", systemImage: "trash")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.backgroundColor)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(theme.textColor, in: Capsule())
                        .position(x: engine.location.x, y: engine.location.y - 30)
                        .accessibilityHidden(true)
                } else if chrome == .miro && engine.target == nil {
                    Image(systemName: "nosign")
                        .foregroundStyle(theme.textColor)
                        .padding(5)
                        .background(theme.backgroundColor, in: Circle())
                        .position(x: engine.location.x, y: engine.location.y - 30)
                        .accessibilityLabel("Not a drop target")
                }
            }
            if let poof { KanbanPoof().position(poof) }
        }
        .allowsHitTesting(false)
    }

    private func preview(_ item: KanbanDragEngine.Item) -> some View {
        let shape = RoundedRectangle(cornerRadius: chrome.flat ? chrome.boardRadius : item.kind == .card ? 8 : 12, style: .continuous)
        return Text(item.title)
            .font(item.kind == .card ? .subheadline.weight(.semibold) : .headline)
            .foregroundStyle(theme.textColor)
            .lineLimit(item.kind == .card ? 3 : 1)
            .padding(.vertical, 8)
            .padding(.horizontal, 10)
            .frame(width: item.origin.width, alignment: .leading)
            .background(theme.backgroundColor, in: shape)
            .overlay(shape.strokeBorder(chrome.flat ? theme.accentInk : theme.textColor.opacity(0.12), lineWidth: chrome.ruleWidth))
            .shadow(color: .black.opacity(chrome == .miro || chrome == .liquid ? 0.2 : 0), radius: 12, y: 8)
            .opacity(engine.armed ? 0.5 : 1)
    }
}

/// On a phone the board snaps to one lane at a time.
private struct LanePaging: ViewModifier {
    let enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            content.scrollTargetBehavior(.viewAligned)
        } else {
            content
        }
    }
}

/// A short puff where a dragged card was removed. Skipped when Reduce Motion is on.
private struct KanbanPoof: View {
    @Environment(\.dearTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var burst = false

    var body: some View {
        ZStack {
            if !reduceMotion {
                ForEach(0..<8, id: \.self) { index in
                    Circle()
                        .fill(theme.textColor.opacity(0.3))
                        .frame(width: 12, height: 12)
                        .offset(x: cos(Double(index) / 8 * .pi * 2) * (burst ? 30 : 4),
                                y: sin(Double(index) / 8 * .pi * 2) * (burst ? 24 : 4))
                        .opacity(burst ? 0 : 0.9)
                }
            }
        }
        .accessibilityHidden(true)
        .onAppear { withAnimation(.easeOut(duration: 0.3)) { burst = true } }
    }
}
