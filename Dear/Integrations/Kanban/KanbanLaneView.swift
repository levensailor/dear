import SwiftUI

struct KanbanLaneView: View {
    @Environment(\.dearTheme) private var theme
    @Environment(\.dearChrome) private var chrome
    @Environment(\.bloodPalette) private var palette
    let lane: Kanban.Lane
    let cards: [Kanban.Card]
    let lanes: [Kanban.Lane]
    let engine: KanbanDragEngine
    @Binding var openCard: String?
    let renaming: Bool
    let actions: KanbanActions
    @State private var name = ""
    @State private var position = ScrollPosition(edge: .top)
    @State private var offset: CGFloat = 0
    @State private var maxOffset: CGFloat = 0
    @FocusState private var nameFocused: Bool

    private static let scrollStep: CGFloat = 10

    private var laneIndex: Int { lanes.firstIndex { $0.id == lane.id } ?? 0 }

    /// Where a dragged card would land in this lane, among the cards other than the one being dragged.
    private var insertion: Int? {
        guard case .card(let target, let index)? = engine.target, target == lane.id else { return nil }
        return index
    }

    /// Whether a dragged lane would land just before this lane.
    private var laneInsertion: Bool {
        guard case .lane(let index)? = engine.target, let item = engine.item, item.id != lane.id else { return false }
        let others = lanes.filter { $0.id != item.id }
        return others.firstIndex { $0.id == lane.id } == index
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: chrome.flat ? chrome.boardRadius : 12, style: .continuous)
        let border = chrome.flat ? Color(hex: palette.line) : theme.textColor.opacity(0.12)
        let fill = chrome.flat ? Color(hex: palette.panel) : theme.textColor.opacity(0.04)
        VStack(alignment: .leading, spacing: 8) {
            header
            ScrollView {
                VStack(spacing: 16) {
                    cardList
                }
                .padding(2)
            }
            .scrollPosition($position)
            .scrollBounceBehavior(.basedOnSize, axes: .vertical)
            #if os(iOS)
            .scrollDisabled(engine.dragging)
            #endif
            .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentOffset.y }) { _, value in offset = value }
            .onScrollGeometryChange(for: CGFloat.self, of: { max(0, $0.contentSize.height - $0.containerSize.height) }) { _, value in maxOffset = value }
            .kanbanFrame { engine.listFrames[lane.id] = $0 }
            Button { actions.addCard(lane.id) } label: {
                KanbanGlyph(spec: KanbanGlyphs.plus)
                    .foregroundStyle(theme.secondaryColor)
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .overlay(RoundedRectangle(cornerRadius: chrome.flat ? chrome.boardRadius : 8, style: .continuous)
                        .strokeBorder(theme.textColor.opacity(chrome.flat ? 0.4 : 0.25), style: StrokeStyle(lineWidth: chrome.ruleWidth, dash: [4])))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add a card to \(lane.name)")
        }
        .padding(10)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(insertion != nil && cards.isEmpty ? theme.textColor.opacity(0.09) : fill, in: shape)
        .overlay(shape.strokeBorder(border, lineWidth: chrome.ruleWidth))
        .overlay(alignment: .leading) {
            if laneInsertion { KanbanDropLine(axis: .vertical).offset(x: -9) }
        }
        .opacity(engine.isDragging(.lane, lane.id) ? 0.4 : 1)
        .kanbanFrame { engine.laneFrames[lane.id] = $0 }
        .task(id: engine.laneEdge) { await scrollWhileAtEdge() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(lane.name), \(cards.count) \(cards.count == 1 ? "card" : "cards")")
    }

    private var header: some View {
        HStack(spacing: 6) {
            if renaming {
                TextField("Lane", text: $name)
                    .textFieldStyle(.plain)
                    .font(.headline)
                    .focused($nameFocused)
                    .onAppear { name = lane.name; nameFocused = true }
                    .onSubmit { actions.renameLane(lane.id, name) }
                    .onChange(of: nameFocused) { _, focused in if !focused { actions.renameLane(lane.id, name) } }
                    .onEscape { actions.renameLane(lane.id, nil) }
            } else {
                Text(lane.name)
                    .font(.headline)
                    .foregroundStyle(theme.textColor)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { actions.startRename(lane.id) }
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHint("Renames the lane")
            }
            Text("\(cards.count)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(theme.secondaryColor)
                .padding(.horizontal, 6)
                .frame(minWidth: 20, minHeight: 20)
                .background(theme.textColor.opacity(0.08), in: Capsule())
                .accessibilityHidden(true)
            Menu {
                Button("Rename") { actions.startRename(lane.id) }
                if laneIndex > 0 { Button("Move Left") { actions.moveLane(lane.id, laneIndex - 1) } }
                if laneIndex < lanes.count - 1 { Button("Move Right") { actions.moveLane(lane.id, laneIndex + 1) } }
                Button("Remove Lane", role: .destructive) { actions.removeLane(lane.id) }
            } label: {
                KanbanGlyph(spec: KanbanGlyphs.more)
                    .foregroundStyle(theme.secondaryColor)
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Move or remove \(lane.name)")
        }
        .frame(minHeight: 30)
        .contentShape(Rectangle())
        .kanbanDraggable(engine, .lane, id: lane.id, title: lane.name, enabled: !renaming, onDrop: actions.drop)
    }

    @ViewBuilder private var cardList: some View {
        let draggedID = engine.item?.kind == .card ? engine.item?.id : nil
        let others = cards.filter { $0.id != draggedID }
        ForEach(cards) { card in
            if let insertion, insertion < others.count, others[insertion].id == card.id { KanbanDropLine(axis: .horizontal) }
            KanbanCardView(card: card, lane: lane, index: cards.firstIndex(of: card) ?? 0, count: cards.count, lanes: lanes,
                           engine: engine, openCard: $openCard, actions: actions)
        }
        if let insertion, insertion >= others.count { KanbanDropLine(axis: .horizontal) }
    }

    private func scrollWhileAtEdge() async {
        guard let edge = engine.laneEdge, edge.lane == lane.id else { return }
        while !Task.isCancelled {
            let next = min(max(0, offset + CGFloat(edge.direction) * Self.scrollStep), maxOffset)
            if next == offset { return }
            position.scrollTo(y: next)
            offset = next
            try? await Task.sleep(for: .milliseconds(16))
        }
    }
}

/// Keep insertion feedback in the same layout slot so a different treatment cannot change the drag target.
struct KanbanDropLine: View {
    @Environment(\.dearTheme) private var theme
    @Environment(\.dearChrome) private var chrome
    let axis: Axis

    var body: some View {
        let horizontal = axis == .horizontal
        let framed = [ChromeStyle.cisco, .duolingo, .playstation, .bento, .huggingface].contains(chrome)
        let ink = chrome == .nike || chrome == .brutalism ? theme.textColor : theme.accentInk
        let width: CGFloat = chrome == .brutalism ? 5 : chrome == .te ? 2 : 3
        ZStack(alignment: axis == .horizontal ? .leading : .top) {
            if !chrome.flat {
                Rectangle().fill(theme.textColor)
                    .frame(width: horizontal ? nil : 2, height: horizontal ? 2 : nil)
                Circle().strokeBorder(theme.textColor, lineWidth: 2).background(Circle().fill(theme.backgroundColor))
                    .frame(width: 8, height: 8)
                    .offset(x: horizontal ? -4 : -3, y: horizontal ? 0 : -4)
            } else if framed {
                let slot = RoundedRectangle(cornerRadius: chrome == .duolingo ? 8 : 2)
                slot.fill(ink.opacity(chrome == .bento ? 0 : 0.12))
                    .overlay(slot.strokeBorder(ink, style: StrokeStyle(lineWidth: 2, dash: chrome == .huggingface ? [4, 3] : [])))
                if chrome == .huggingface {
                    Rectangle().fill(ink).frame(width: horizontal ? 4 : nil, height: horizontal ? nil : 4)
                }
            } else {
                Rectangle().fill(ink).frame(width: horizontal ? nil : width, height: horizontal ? width : nil)
            }
        }
        .frame(maxWidth: horizontal ? .infinity : chrome.flat ? 8 : 2, maxHeight: horizontal ? 8 : .infinity)
        .padding(.vertical, axis == .horizontal ? 0 : 4)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
