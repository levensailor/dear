import SwiftUI

/// A mind map fills the middle and right panes, the way a Kanban board does. The map name sits at the center and the
/// branches follow the shared tidy-tree layout, so the Mac, iPhone, and web draw the same tree.
struct MindMapBoardView: View {
    @Environment(NoteStore.self) private var store
    @Environment(\.dearTheme) private var theme
    let folder: String

    @State private var zoom: CGFloat = 1
    @State private var pinch: CGFloat = 1
    @State private var pan: CGSize = .zero
    @State private var dragging: CGSize = .zero
    @State private var fitted = false
    @State private var renaming = false
    @State private var draft = ""
    @State private var lastSize: CGSize = .zero

    @State private var selectedID: String = MindMap.rootID
    @State private var editingNodeID: String?
    @State private var editDraft = ""
    @State private var draggingNodeID: String?
    @State private var dragNodePoint: CGPoint = .zero
    @State private var dropTargetID: String?
    @State private var history = MindMap.History()

    @FocusState private var canvasFocused: Bool
    @FocusState private var nodeFieldFocused: Bool

    private static let minZoom: CGFloat = 0.2
    private static let maxZoom: CGFloat = 2.5
    private static let fitMaxZoom: CGFloat = 1.25
    private static let fitPadding: CGFloat = 40
    private static let zoomStep: CGFloat = 1.25
    private static let badgeRadius: CGFloat = 10

    var body: some View {
        Group {
            if let note = MindMap.mapNote(in: folder, store: store), let doc = MindMap.parse(store.currentBody(note.id)) {
                map(note: note, doc: doc)
            } else {
                Text("Loading map…")
                    .foregroundStyle(theme.secondaryColor)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(theme.backgroundColor)
        .onChange(of: folder) { _, _ in
            history.clear()
            selectedID = MindMap.rootID
            editingNodeID = nil
            fitted = false
        }
    }

    private func map(note: Note, doc: MindMap.Doc) -> some View {
        let boardNodes = store.mindmap.nodes(board: note.id)
        let layout = MindMap.layoutMap(title: doc.name, nodes: boardNodes)
        return VStack(spacing: 0) {
            header(note: note, doc: doc, layout: layout, boardNodes: boardNodes)
            if !store.mindmap.problem.isEmpty {
                Text(store.mindmap.problem)
                    .font(.footnote)
                    .foregroundStyle(theme.secondaryColor)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
            }
            GeometryReader { geometry in
                ZStack {
                    canvas(note: note, doc: doc, layout: layout, boardNodes: boardNodes, size: geometry.size)
                    if let editID = editingNodeID, let placed = layout.nodes.first(where: { $0.id == editID }) {
                        inlineEditor(for: placed, in: geometry.size)
                    }
                }
                .onAppear { fitIfNeeded(layout, geometry.size) }
                .onChange(of: geometry.size) { _, size in fitIfNeeded(layout, size) }
            }
            .clipped()
            nodeActionBar(note: note, doc: doc, layout: layout, boardNodes: boardNodes)
        }
    }

    // MARK: Header

    private func header(note: Note, doc: MindMap.Doc, layout: MindMap.Layout, boardNodes: [MindMap.Node]) -> some View {
        HStack(spacing: 10) {
            if renaming {
                TextField("Mind map name", text: $draft)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 320)
                    .onSubmit { commitRename(note) }
                Button("Done") { commitRename(note) }
                Button("Cancel") { renaming = false }
            } else {
                Text(doc.name)
                    .font(.headline)
                    .foregroundStyle(theme.textColor)
                    .lineLimit(1)
                Button("Rename") {
                    draft = doc.name
                    renaming = true
                }
            }
            Spacer()
            Button { undo() } label: { Image(systemName: "arrow.uturn.backward") }
                .disabled(!history.canUndo)
                .accessibilityLabel("Undo")
            Button { redo() } label: { Image(systemName: "arrow.uturn.forward") }
                .disabled(!history.canRedo)
                .accessibilityLabel("Redo")
            Button { setZoom(zoom / Self.zoomStep) } label: { Image(systemName: "minus.magnifyingglass") }
                .accessibilityLabel("Zoom out")
            Button { setZoom(zoom * Self.zoomStep) } label: { Image(systemName: "plus.magnifyingglass") }
                .accessibilityLabel("Zoom in")
            Button { fit(layout, lastSize) } label: { Image(systemName: "arrow.up.left.and.down.right.magnifyingglass") }
                .accessibilityLabel("Fit to screen")
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }

    private func commitRename(_ note: Note) {
        renaming = false
        if let next = MindMap.rename(store.currentBody(note.id), to: draft) { store.replaceBody(note.id, with: next) }
    }

    // MARK: Visible Node Action Menu (iOS & macOS)

    private func nodeActionBar(note: Note, doc: MindMap.Doc, layout: MindMap.Layout, boardNodes: [MindMap.Node]) -> some View {
        let current = layout.nodes.first(where: { $0.id == selectedID })
        let isRoot = selectedID == MindMap.rootID
        let reparentTargets: [(id: String, title: String)] = isRoot ? [] : {
            var list: [(String, String)] = []
            if MindMap.canReparent(selectedID, to: MindMap.rootID, in: boardNodes) {
                list.append((MindMap.rootID, doc.name))
            }
            for node in boardNodes where node.trashed == 0 && MindMap.canReparent(selectedID, to: node.id, in: boardNodes) {
                list.append((node.id, node.title))
            }
            return list
        }()

        return HStack(spacing: 12) {
            Text(current?.title ?? doc.name)
                .font(.caption.weight(.semibold))
                .foregroundStyle(theme.secondaryColor)
                .lineLimit(1)
            Spacer()
            Button {
                addChild(board: note.id, boardNodes: boardNodes, parentID: selectedID)
            } label: {
                Label("Child", systemImage: "plus.circle")
            }
            if !isRoot {
                Button {
                    addSibling(board: note.id, boardNodes: boardNodes, siblingID: selectedID)
                } label: {
                    Label("Sibling", systemImage: "plus.square")
                }
            }
            Menu {
                Button {
                    if isRoot {
                        draft = doc.name
                        renaming = true
                    } else if let current {
                        startEditing(current)
                    }
                } label: {
                    Label("Edit Title", systemImage: "pencil")
                }
                if let current, foldable(current) {
                    Button {
                        toggleFold(current.id)
                    } label: {
                        Label(current.collapsed ? "Unfold Branch" : "Fold Branch", systemImage: current.collapsed ? "chevron.right.circle" : "chevron.down.circle")
                    }
                }
                if !reparentTargets.isEmpty {
                    Menu {
                        ForEach(reparentTargets, id: \.id) { target in
                            Button(target.title) {
                                reparent(selectedID, to: target.id, boardNodes: boardNodes)
                            }
                        }
                    } label: {
                        Label("Move to…", systemImage: "arrow.triangle.branch")
                    }
                }
                if !isRoot {
                    Divider()
                    Button(role: .destructive) {
                        deleteNode(selectedID, layout: layout, boardNodes: boardNodes)
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
            } label: {
                Label("Actions", systemImage: "ellipsis.circle")
            }
            .accessibilityLabel("Node actions")
        }
        .font(.caption)
        .buttonStyle(.borderless)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(theme.backgroundColor)
        .overlay(alignment: .top) { Divider() }
    }

    // MARK: Inline Editor

    private func inlineEditor(for node: MindMap.Placed, in size: CGSize) -> some View {
        let scale = currentZoom
        let shift = currentPan
        let screenX = size.width / 2 + shift.width + CGFloat(node.x) * scale
        let screenY = size.height / 2 + shift.height + CGFloat(node.y) * scale
        let width = max(120, CGFloat(node.width) * scale)
        let height = max(34, CGFloat(node.height) * scale)

        return TextField("Node title", text: $editDraft)
            .textFieldStyle(.roundedBorder)
            .font(.system(size: max(12, 13 * scale)))
            .multilineTextAlignment(.center)
            .frame(width: width, height: height)
            .position(x: screenX, y: screenY)
            .focused($nodeFieldFocused)
            .onSubmit { commitNodeEdit() }
            .onKeyPress(.escape) {
                editingNodeID = nil
                canvasFocused = true
                return .handled
            }
            .onAppear { nodeFieldFocused = true }
    }

    // MARK: Canvas

    private var currentZoom: CGFloat { clamp(zoom * pinch) }
    private var currentPan: CGSize { CGSize(width: pan.width + dragging.width, height: pan.height + dragging.height) }

    private func clamp(_ value: CGFloat) -> CGFloat { min(max(value, Self.minZoom), Self.maxZoom) }

    private func setZoom(_ value: CGFloat) {
        let next = clamp(value)
        let ratio = next / zoom
        pan = CGSize(width: pan.width * ratio, height: pan.height * ratio)
        zoom = next
    }

    private func canvasPoint(_ location: CGPoint, in size: CGSize) -> CGPoint {
        let scale = currentZoom
        return CGPoint(
            x: (location.x - size.width / 2 - currentPan.width) / scale,
            y: (location.y - size.height / 2 - currentPan.height) / scale
        )
    }

    private func canvas(note: Note, doc: MindMap.Doc, layout: MindMap.Layout, boardNodes: [MindMap.Node], size: CGSize) -> some View {
        let byID = Dictionary(layout.nodes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let scale = currentZoom
        let shift = currentPan
        return Canvas { context, size in
            context.translateBy(x: size.width / 2 + shift.width, y: size.height / 2 + shift.height)
            context.scaleBy(x: scale, y: scale)
            for edge in layout.edges {
                guard let from = byID[edge.from], let to = byID[edge.to] else { continue }
                let side = Double(edge.side)
                let startX: Double = from.x + side * from.width / 2
                let endX: Double = to.x - side * to.width / 2
                let midX: Double = (startX + endX) / 2
                var path = Path()
                path.move(to: CGPoint(x: startX, y: from.y))
                path.addCurve(to: CGPoint(x: endX, y: to.y), control1: CGPoint(x: midX, y: from.y), control2: CGPoint(x: midX, y: to.y))
                context.stroke(path, with: .color(Color(hex: edge.color)), lineWidth: 2)
            }
            for node in layout.nodes { draw(node, in: &context) }
            if let dragID = draggingNodeID, let dragged = byID[dragID] {
                let ghostRect = CGRect(
                    x: dragNodePoint.x - dragged.width / 2,
                    y: dragNodePoint.y - dragged.height / 2,
                    width: dragged.width,
                    height: dragged.height
                )
                let ghost = Path(roundedRect: ghostRect, cornerRadius: 10)
                let branch = dragged.color.isEmpty ? theme.accentColor : Color(hex: dragged.color)
                context.fill(ghost, with: .color(theme.backgroundColor.opacity(0.9)))
                context.stroke(ghost, with: .color(branch), style: StrokeStyle(lineWidth: 2, dash: [5, 3]))
                context.draw(Text(dragged.title).font(.system(size: 13)).foregroundStyle(theme.textColor), in: ghostRect.insetBy(dx: 12, dy: 4))
            }
        }
        .contentShape(Rectangle())
        .focusable()
        .focused($canvasFocused)
        .onKeyPress { press in
            handleKeyPress(press, note: note, layout: layout, boardNodes: boardNodes)
        }
        .onTapGesture { location in
            tap(at: location, doc: doc, layout: layout, size: size)
        }
        .gesture(DragGesture(minimumDistance: 4)
            .onChanged { value in
                if draggingNodeID == nil && dragging == .zero {
                    let start = canvasPoint(value.startLocation, in: size)
                    if let hit = layout.nodes.last(where: { $0.id != MindMap.rootID && frame($0).contains(start) }) {
                        draggingNodeID = hit.id
                        selectedID = hit.id
                    }
                }
                if let dragID = draggingNodeID {
                    let pt = canvasPoint(value.location, in: size)
                    dragNodePoint = pt
                    dropTargetID = layout.nodes.last { candidate in
                        candidate.id != dragID
                            && MindMap.canReparent(dragID, to: candidate.id, in: boardNodes)
                            && frame(candidate).insetBy(dx: -12, dy: -12).contains(pt)
                    }?.id
                } else {
                    dragging = value.translation
                }
            }
            .onEnded { value in
                if let dragID = draggingNodeID {
                    if let target = dropTargetID {
                        reparent(dragID, to: target, boardNodes: boardNodes)
                    }
                    draggingNodeID = nil
                    dropTargetID = nil
                } else {
                    pan = CGSize(width: pan.width + value.translation.width, height: pan.height + value.translation.height)
                    dragging = .zero
                }
            })
        .simultaneousGesture(MagnifyGesture()
            .onChanged { pinch = $0.magnification }
            .onEnded { value in
                setZoom(zoom * value.magnification)
                pinch = 1
            })
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Mind map")
        .accessibilityChildren {
            ForEach(layout.nodes, id: \.id) { node in
                Rectangle()
                    .accessibilityLabel(accessibilityLabel(node))
                    .accessibilityAddTraits(foldable(node) ? .isButton : [])
                    .accessibilityAction { if foldable(node) { toggleFold(node.id) } }
            }
        }
    }

    private func handleKeyPress(_ press: KeyPress, note: Note, layout: MindMap.Layout, boardNodes: [MindMap.Node]) -> KeyPress.Result {
        guard editingNodeID == nil, !renaming else { return .ignored }
        if press.modifiers.contains(.command), press.characters.lowercased() == "z" {
            if press.modifiers.contains(.shift) { redo() } else { undo() }
            return .handled
        }
        guard press.modifiers.isEmpty else { return .ignored }
        switch press.key {
        case .upArrow:
            if let next = MindMap.navigate(in: layout, from: selectedID, direction: .up) { selectedID = next }
            return .handled
        case .downArrow:
            if let next = MindMap.navigate(in: layout, from: selectedID, direction: .down) { selectedID = next }
            return .handled
        case .leftArrow:
            if let next = MindMap.navigate(in: layout, from: selectedID, direction: .left) { selectedID = next }
            return .handled
        case .rightArrow:
            if let next = MindMap.navigate(in: layout, from: selectedID, direction: .right) { selectedID = next }
            return .handled
        case .tab:
            addChild(board: note.id, boardNodes: boardNodes, parentID: selectedID)
            return .handled
        case .return:
            addSibling(board: note.id, boardNodes: boardNodes, siblingID: selectedID)
            return .handled
        case .space:
            if let current = layout.nodes.first(where: { $0.id == selectedID }), foldable(current) {
                toggleFold(current.id)
            }
            return .handled
        case .delete, .deleteForward:
            deleteNode(selectedID, layout: layout, boardNodes: boardNodes)
            return .handled
        default:
            return .ignored
        }
    }

    // MARK: Edit Actions

    private func startEditing(_ node: MindMap.Placed) {
        selectedID = node.id
        editDraft = node.title
        editingNodeID = node.id
    }

    private func commitNodeEdit() {
        guard let id = editingNodeID else { return }
        editingNodeID = nil
        if let current = store.mindmap.node(id), let updated = MindMap.renamed(current, title: editDraft, now: Kanban.now()) {
            history.push(MindMap.UndoEntry(before: [current], after: [updated], selectBefore: id, selectAfter: id))
            store.mindmap.change(updated)
        }
        canvasFocused = true
    }

    private func toggleFold(_ id: String) {
        guard let current = store.mindmap.node(id) else { return }
        let next = MindMap.toggled(current, now: Kanban.now())
        history.push(MindMap.UndoEntry(before: [current], after: [next], selectBefore: selectedID, selectAfter: selectedID))
        store.mindmap.change(next)
    }

    private func addChild(board: UUID, boardNodes: [MindMap.Node], parentID: String) {
        let now = Kanban.now()
        let result = MindMap.addChild(board: board.uuidString, nodes: boardNodes, parentID: parentID, now: now)
        var before = [MindMap.trashed(result.node, now: now)]
        var after = [result.node]
        if let unfolded = result.unfolded {
            if let prev = store.mindmap.node(unfolded.id) { before.append(prev) }
            after.append(unfolded)
        }
        history.push(MindMap.UndoEntry(before: before, after: after, selectBefore: selectedID, selectAfter: result.node.id))
        store.mindmap.changeAll(after)
        selectedID = result.node.id
        editDraft = result.node.title
        editingNodeID = result.node.id
    }

    private func addSibling(board: UUID, boardNodes: [MindMap.Node], siblingID: String) {
        let now = Kanban.now()
        let created = MindMap.addSibling(board: board.uuidString, nodes: boardNodes, siblingID: siblingID, now: now)
        history.push(MindMap.UndoEntry(before: [MindMap.trashed(created, now: now)], after: [created], selectBefore: selectedID, selectAfter: created.id))
        store.mindmap.change(created)
        selectedID = created.id
        editDraft = created.title
        editingNodeID = created.id
    }

    private func deleteNode(_ id: String, layout: MindMap.Layout, boardNodes: [MindMap.Node]) {
        guard id != MindMap.rootID else { return }
        let current = layout.nodes.first(where: { $0.id == id })
        let nextSelect = (current?.parent.isEmpty == false ? current?.parent : nil) ?? MindMap.rootID
        let now = Kanban.now()
        let trashed = MindMap.trashedSubtree(of: id, in: boardNodes, now: now)
        guard !trashed.isEmpty else { return }
        let before = trashed.compactMap { store.mindmap.node($0.id) }
        history.push(MindMap.UndoEntry(before: before, after: trashed, selectBefore: id, selectAfter: nextSelect))
        store.mindmap.changeAll(trashed)
        selectedID = nextSelect
        editingNodeID = nil
    }

    private func reparent(_ id: String, to targetID: String, boardNodes: [MindMap.Node]) {
        let now = Kanban.now()
        guard let moved = MindMap.reparented(id, to: targetID, in: boardNodes, now: now),
              let prev = store.mindmap.node(id) else { return }
        var before = [prev]
        var after = [moved]
        if targetID != MindMap.rootID, var target = store.mindmap.node(targetID), target.collapsed {
            before.append(target)
            target.collapsed = false
            target.rev += 1
            target.modified = now
            after.append(target)
        }
        history.push(MindMap.UndoEntry(before: before, after: after, selectBefore: selectedID, selectAfter: id))
        store.mindmap.changeAll(after)
        selectedID = id
    }

    private func undo() {
        guard let entry = history.popUndo() else { return }
        store.mindmap.applySnapshots(entry.before)
        selectedID = entry.selectBefore
        editingNodeID = nil
    }

    private func redo() {
        guard let entry = history.popRedo() else { return }
        store.mindmap.applySnapshots(entry.after)
        selectedID = entry.selectAfter
        editingNodeID = nil
    }

    // MARK: Drawing & Hit Testing

    private func foldable(_ node: MindMap.Placed) -> Bool { node.id != MindMap.rootID && node.children > 0 }

    private func accessibilityLabel(_ node: MindMap.Placed) -> String {
        guard foldable(node) else { return node.title }
        return node.collapsed ? "\(node.title), folded, \(node.hidden) hidden" : "\(node.title), \(node.children) branches"
    }

    private func draw(_ node: MindMap.Placed, in context: inout GraphicsContext) {
        let rect = frame(node)
        let root = node.id == MindMap.rootID
        let shape = Path(roundedRect: rect, cornerRadius: root ? 14 : 10)
        let branch = node.color.isEmpty ? theme.accentColor : Color(hex: node.color)
        if root {
            context.fill(shape, with: .color(theme.accentColor))
        } else {
            context.fill(shape, with: .color(theme.backgroundColor))
            context.fill(shape, with: .color(branch.opacity(dropTargetID == node.id ? 0.24 : 0.12)))
            context.stroke(shape, with: .color(dropTargetID == node.id ? theme.accentColor : branch), lineWidth: dropTargetID == node.id ? 3 : 2)
        }
        if selectedID == node.id {
            let ring = Path(roundedRect: rect.insetBy(dx: -3, dy: -3), cornerRadius: root ? 17 : 13)
            context.stroke(ring, with: .color(theme.accentColor.opacity(0.6)), lineWidth: 2.5)
        }
        let label = Text(node.title)
            .font(.system(size: root ? 16 : 13, weight: root ? .bold : .regular))
            .foregroundStyle(root ? theme.backgroundColor : theme.textColor)
        context.draw(label, in: rect.insetBy(dx: 12, dy: 4))
        guard foldable(node) else { return }
        let center = badgeCenter(node)
        let r = Self.badgeRadius
        let circle = Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
        if node.collapsed {
            context.fill(circle, with: .color(branch))
            context.draw(Text("\(node.hidden)").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.white), at: center)
        } else {
            context.fill(circle, with: .color(theme.backgroundColor))
            context.stroke(circle, with: .color(branch), lineWidth: 2)
            context.draw(Text("−").font(.system(size: 11, weight: .bold)).foregroundStyle(theme.textColor), at: center)
        }
    }

    private func frame(_ node: MindMap.Placed) -> CGRect {
        CGRect(x: node.x - node.width / 2, y: node.y - node.height / 2, width: node.width, height: node.height)
    }

    private func badgeCenter(_ node: MindMap.Placed) -> CGPoint {
        let side: Double = node.side < 0 ? -1 : 1
        return CGPoint(x: node.x + side * node.width / 2, y: node.y)
    }

    /// Tapping a fold badge toggles fold; tapping a node selects it; tapping an already-selected node edits it.
    private func tap(at location: CGPoint, doc: MindMap.Doc, layout: MindMap.Layout, size: CGSize) {
        if editingNodeID != nil { commitNodeEdit() }
        let point = canvasPoint(location, in: size)
        if let badgeHit = layout.nodes.last(where: { node in
            guard foldable(node) else { return false }
            let badge = badgeCenter(node)
            return hypot(point.x - badge.x, point.y - badge.y) <= Self.badgeRadius + 4
        }) {
            toggleFold(badgeHit.id)
            canvasFocused = true
            return
        }
        if let nodeHit = layout.nodes.last(where: { frame($0).contains(point) }) {
            if selectedID == nodeHit.id {
                if nodeHit.id == MindMap.rootID {
                    draft = doc.name
                    renaming = true
                } else {
                    startEditing(nodeHit)
                }
            } else {
                selectedID = nodeHit.id
                canvasFocused = true
            }
            return
        }
        canvasFocused = true
    }

    // MARK: Fit

    private func fitIfNeeded(_ layout: MindMap.Layout, _ size: CGSize) {
        lastSize = size
        guard !fitted, size.width > 0, size.height > 0 else { return }
        fitted = true
        fit(layout, size)
    }

    /// Centers the whole visible tree and scales it to the window, never past a comfortable reading size.
    private func fit(_ layout: MindMap.Layout, _ size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        let b = layout.bounds
        let padding = Double(Self.fitPadding) * 2
        let width = CGFloat(max(1, b.maxX - b.minX + padding))
        let height = CGFloat(max(1, b.maxY - b.minY + padding))
        let next = clamp(min(size.width / width, size.height / height, Self.fitMaxZoom))
        let centerX = CGFloat((b.minX + b.maxX) / 2)
        let centerY = CGFloat((b.minY + b.maxY) / 2)
        zoom = next
        pinch = 1
        dragging = .zero
        pan = CGSize(width: -centerX * next, height: -centerY * next)
    }
}
