import SwiftUI
#if os(macOS)
import AppKit
#endif

extension MindMapColors {
    init(_ theme: Theme) { self.init(background: theme.background, text: theme.text, accent: theme.accent) }
}

/// A mind map fills the middle and right panes, the way a Kanban board does. The map name sits at the center and the
/// branches follow the shared tidy-tree layout, so the Mac, iPhone, and web draw the same tree.
struct MindMapBoardView: View {
    @Environment(NoteStore.self) private var store
    @Environment(\.dearTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let folder: String

    @State private var zoom: CGFloat = 1
    @State private var pinch: CGFloat = 1
    @State private var pan: CGSize = .zero
    @State private var dragging: CGSize = .zero
    @State private var fitted = false
    @State private var renaming = false
    @State private var draft = ""
    @State private var lastSize: CGSize = .zero

    /// Drawn node ids; the last one is where keyboard actions start. In focus mode the drawn root stands for the focused node.
    @State private var selection: [String] = [MindMap.rootID]
    @State private var editingNodeID: String?
    @State private var editDraft = ""
    @State private var draggingNodeID: String?
    /// Where the dragged node's center is now, on the canvas.
    @State private var dragNodePoint: CGPoint = .zero
    /// Where the pointer took hold of the dragged node, from its center, so the node does not jump under the pointer.
    @State private var dragGrab: CGSize = .zero
    /// The pointer during a node drag, in view points, and the view's size, for scrolling at the edge.
    @State private var dragLocation: CGPoint = .zero
    @State private var dragViewSize: CGSize = .zero
    @State private var edgeScrollTask: Task<Void, Never>?
    @State private var viewTask: Task<Void, Never>?
    @State private var reveal: Reveal?
    @State private var dropTargetID: String?
    /// Set when Space or `d` finished a drag before the pointer was let go, so the release does nothing more.
    @State private var dragConsumed = false
    @State private var history = MindMap.History()
    @State private var focusID: String?
    /// The node under the pointer on the Mac, or under the last touch on iPhone, for the node well and context menu.
    @State private var pointerID: String?
    @State private var optionHeld = false

    @FocusState private var canvasFocused: Bool
    @FocusState private var nodeFieldFocused: Bool

    private static let minZoom = CGFloat(MindMap.minZoom)
    private static let maxZoom: CGFloat = 2.5
    private static let revealFrames = 15
    private static let frameTime: Duration = .milliseconds(16)
    private static let fitMaxZoom: CGFloat = 1.25
    private static let fitPadding: CGFloat = 40
    private static let zoomStep: CGFloat = 1.25
    private static let badgeRadius = MindMapPainter.badgeRadius
    private static let wellSize: CGFloat = 22
    private static let removeSize: CGFloat = 18

    /// What one render of the board works from.
    private struct MapContext {
        let board: UUID
        let name: String
        let layout: MindMap.Layout
        let nodes: [MindMap.Node]
    }

    /// A node to bring into view once it is drawn, with its parent when it was just added.
    private struct Reveal: Equatable {
        var id: String
        var withParent: Bool
        var nonce = UUID()
    }

    private struct RevealTarget: Equatable {
        var nonce: UUID
        var rect: MindMap.Bounds
    }

    private var selectedID: String { selection.last ?? MindMap.rootID }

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
            selection = [MindMap.rootID]
            editingNodeID = nil
            focusID = nil
            pointerID = nil
            reveal = nil
            fitted = false
        }
    }

    private func revealTarget(_ layout: MindMap.Layout) -> RevealTarget? {
        guard let reveal, let item = layout.nodes.first(where: { $0.id == reveal.id }) else { return nil }
        let ids = reveal.withParent && !item.parent.isEmpty ? [item.id, item.parent] : [item.id]
        return MindMap.nodeBounds(layout, ids: ids).map { RevealTarget(nonce: reveal.nonce, rect: $0) }
    }

    private func map(note: Note, doc: MindMap.Doc) -> some View {
        let boardNodes = store.mindmap.nodes(board: note.id)
        let fullLayout = MindMap.layoutMap(title: doc.name, nodes: boardNodes)
        let focused = focusID.flatMap { id in boardNodes.first { $0.id == id && $0.trashed == 0 } }
        let layout: MindMap.Layout
        if let focused {
            let color = fullLayout.nodes.first { $0.id == focused.id }?.color ?? ""
            layout = MindMap.layoutMap(title: focused.title, nodes: MindMap.focusNodes(boardNodes, focusID: focused.id, color: color))
        } else {
            layout = fullLayout
        }
        let ctx = MapContext(board: note.id, name: doc.name, layout: layout, nodes: boardNodes)
        return VStack(spacing: 0) {
            header(note: note, doc: doc, fullLayout: fullLayout, layout: layout)
            if let focused { focusBar(name: doc.name, focused: focused, nodes: boardNodes) }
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
                    canvas(ctx, size: geometry.size)
                    if editingNodeID == nil, draggingNodeID == nil, let wellNode = wellTarget(ctx) {
                        well(for: wellNode, ctx: ctx, size: geometry.size)
                        if wellNode.id != MindMap.rootID {
                            removeBadge(for: wellNode, ctx: ctx, size: geometry.size)
                        }
                    }
                    if let editID = editingNodeID, let placed = layout.nodes.first(where: { $0.id == editID }) {
                        inlineEditor(for: placed, in: geometry.size)
                    }
                }
                #if os(macOS)
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let location):
                        let hit = hoverTarget(location, layout: layout, size: geometry.size)
                        if hit != pointerID { pointerID = hit }
                    case .ended:
                        if pointerID != nil { pointerID = nil }
                    }
                }
                .onModifierKeysChanged(mask: .option) { _, keys in optionHeld = keys.contains(.option) }
                #endif
                .onAppear { fitIfNeeded(layout, geometry.size) }
                .onChange(of: geometry.size) { _, size in fitIfNeeded(layout, size) }
                .onChange(of: focusID) { _, _ in fit(layout, geometry.size) }
                .onChange(of: revealTarget(layout)) { _, target in
                    guard let target else { return }
                    reveal = nil
                    bringIntoView(target.rect, size: geometry.size)
                }
                .onChange(of: focused?.id) { _, id in
                    if id == nil, focusID != nil { focusID = nil }
                }
            }
            .clipped()
            nodeActionBar(ctx)
        }
    }

    // MARK: Header

    private func header(note: Note, doc: MindMap.Doc, fullLayout: MindMap.Layout, layout: MindMap.Layout) -> some View {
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
            Menu {
                ForEach(MindMapExport.Format.allCases) { format in
                    Button("Export as \(format.title)…") { export(format, name: doc.name, layout: fullLayout) }
                }
            } label: {
                Image(systemName: "square.and.arrow.up")
            }
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Export")
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }

    /// The focused node's ancestors as a breadcrumb, with a way back to the whole map.
    private func focusBar(name: String, focused: MindMap.Node, nodes: [MindMap.Node]) -> some View {
        let parents = MindMap.effectiveParents(nodes)
        let byID = Dictionary(nodes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var trail: [MindMap.Node] = []
        var up = parents[focused.id] ?? ""
        while !up.isEmpty, trail.count < nodes.count, let node = byID[up] {
            trail.insert(node, at: 0)
            up = parents[up] ?? ""
        }
        return HStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    Button(name) { exitFocus() }
                    ForEach(trail, id: \.id) { node in
                        Image(systemName: "chevron.right")
                            .font(.caption2)
                            .foregroundStyle(theme.secondaryColor)
                            .accessibilityHidden(true)
                        Button(node.title) { enterFocus(node.id) }
                    }
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(theme.secondaryColor)
                        .accessibilityHidden(true)
                    Text(focused.title)
                        .fontWeight(.semibold)
                        .foregroundStyle(theme.textColor)
                }
            }
            Button("Exit Focus") { exitFocus() }
        }
        .font(.caption)
        .buttonStyle(.borderless)
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Focus path")
    }

    /// Exports what the board shows, folds included, but always the whole tree rather than the zoomed or focused view.
    private func export(_ format: MindMapExport.Format, name: String, layout: MindMap.Layout) {
        let data = MindMapExport.data(format, layout: layout, colors: MindMapColors(theme))
        NoteExporter.deliver(data, name: MindMapExport.fileName(name, format), type: format.contentType)
    }

    private func commitRename(_ note: Note) {
        renaming = false
        if let next = MindMap.rename(store.currentBody(note.id), to: draft) { store.replaceBody(note.id, with: next) }
    }

    // MARK: Visible Node Action Menu (iOS & macOS)

    private func nodeActionBar(_ ctx: MapContext) -> some View {
        let current = ctx.layout.nodes.first(where: { $0.id == selectedID })
        let isRoot = selectedID == MindMap.rootID
        let source = real(selectedID)
        let reparentTargets: [(id: String, title: String)] = isRoot ? [] : {
            var list: [(String, String)] = []
            if MindMap.canReparent(source, to: MindMap.rootID, in: ctx.nodes) {
                list.append((MindMap.rootID, ctx.name))
            }
            for node in ctx.nodes where node.trashed == 0 && MindMap.canReparent(source, to: node.id, in: ctx.nodes) {
                list.append((node.id, node.title))
            }
            return list
        }()

        return HStack(spacing: 12) {
            Text(current?.title ?? ctx.name)
                .font(.caption.weight(.semibold))
                .foregroundStyle(theme.secondaryColor)
                .lineLimit(1)
            if selection.count > 1 {
                Text("\(selection.count) selected")
                    .font(.caption)
                    .foregroundStyle(theme.secondaryColor)
            }
            Spacer()
            Button {
                addChild(ctx, parentID: selectedID)
            } label: {
                Label("Child", systemImage: "plus.circle")
            }
            if !isRoot {
                Button {
                    addSibling(ctx, siblingID: selectedID)
                } label: {
                    Label("Sibling", systemImage: "plus.square")
                }
            }
            Menu {
                Button {
                    if isRoot && focusID == nil {
                        draft = ctx.name
                        renaming = true
                    } else if let current {
                        startEditing(current.id, title: current.title)
                    }
                } label: {
                    Label("Edit Title", systemImage: "pencil")
                }
                if !reparentTargets.isEmpty {
                    Menu {
                        ForEach(reparentTargets, id: \.id) { target in
                            Button(target.title) {
                                reparent(ctx, selectedID, to: target.id)
                            }
                        }
                    } label: {
                        Label("Move to…", systemImage: "arrow.triangle.branch")
                    }
                }
                if let current {
                    Divider()
                    nodeActions(for: current, ctx: ctx)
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

    /// The node's actions, shared by the context menu, the action bar, and VoiceOver.
    @ViewBuilder
    private func nodeActions(for node: MindMap.Placed, ctx: MapContext) -> some View {
        let isRoot = node.id == MindMap.rootID
        let isMain = node.depth == 0
        let chosen = selection.filter { $0 != MindMap.rootID }
        Button { addChild(ctx, parentID: node.id) } label: { Label("Add Child", systemImage: "plus.circle") }
        if !isMain {
            Button { addSibling(ctx, siblingID: node.id) } label: { Label("Add Sibling", systemImage: "plus.square") }
        }
        if isRoot && focusID == nil {
            Button { addMain(ctx) } label: { Label("New Main Node", systemImage: "plus.rectangle.on.rectangle") }
        }
        if !isMain {
            Button { detach(ctx, node.id) } label: { Label("Detach", systemImage: "arrow.up.right.square") }
        }
        if canReset(ctx, around: node.id) {
            Button { resetPositions(ctx, around: node.id) } label: { Label("Reset Position", systemImage: "arrow.uturn.backward.square") }
        }
        if foldable(node) {
            Button {
                if chosen.count > 1 && chosen.contains(node.id) { foldSelection(ctx) } else { toggleFold(node.id) }
            } label: {
                Label(node.collapsed ? "Unfold" : "Fold", systemImage: node.collapsed ? "chevron.right.circle" : "chevron.down.circle")
            }
        }
        if !isRoot {
            Button { enterFocus(node.id) } label: { Label("Enter Focus", systemImage: "scope") }
        } else if focusID != nil {
            Button { exitFocus() } label: { Label("Exit Focus", systemImage: "arrow.up.left.and.arrow.down.right") }
        }
        if !isRoot {
            Divider()
            Button(role: .destructive) { deleteNode(ctx, node.id) } label: { Label("Delete Node", systemImage: "trash") }
            Button(role: .destructive) { deleteSingle(ctx, node.id) } label: { Label("Delete Single Node", systemImage: "trash.slash") }
        }
        if chosen.count > 1 {
            Button(role: .destructive) { deleteSelected(ctx) } label: { Label("Delete Selected Nodes", systemImage: "trash.fill") }
        }
    }

    @ViewBuilder
    private func contextMenuItems(_ ctx: MapContext) -> some View {
        if let id = pointerID, let node = ctx.layout.nodes.first(where: { $0.id == id }) {
            nodeActions(for: node, ctx: ctx)
        }
    }

    // MARK: Node Well

    /// The Mac shows the well on the hovered node; iPhone keeps it beside the selected node.
    private func wellTarget(_ ctx: MapContext) -> MindMap.Placed? {
        #if os(macOS)
        guard let id = pointerID else { return nil }
        #else
        let id = selectedID
        #endif
        return ctx.layout.nodes.first { $0.id == id }
    }

    private func wellOffset(_ node: MindMap.Placed) -> CGFloat {
        CGFloat(node.width) / 2 + (foldable(node) ? Self.badgeRadius * 3 : Self.badgeRadius + 8)
    }

    private func wellCenter(_ node: MindMap.Placed) -> CGPoint {
        let side: CGFloat = node.side < 0 ? -1 : 1
        return CGPoint(x: CGFloat(node.x) + side * wellOffset(node), y: CGFloat(node.y))
    }

    private func screenPoint(_ point: CGPoint, in size: CGSize) -> CGPoint {
        CGPoint(x: size.width / 2 + currentPan.width + point.x * currentZoom, y: size.height / 2 + currentPan.height + point.y * currentZoom)
    }

    /// A plus that adds a child. With Option held over a selected branch it folds or unfolds it instead.
    private func well(for node: MindMap.Placed, ctx: MapContext, size: CGSize) -> some View {
        let folds = optionHeld && foldable(node) && selection.contains(node.id)
        let branch = node.color.isEmpty ? theme.accentColor : MindMapPainter.color(node.color)
        let outward = (node.side < 0) != node.collapsed
        return Button {
            if folds { toggleFold(node.id) } else { addChild(ctx, parentID: node.id) }
        } label: {
            Image(systemName: folds ? (outward ? "chevron.left" : "chevron.right") : "plus")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(folds ? Color.white : theme.textColor)
                .frame(width: Self.wellSize, height: Self.wellSize)
                .background(Circle().fill(folds ? branch : theme.backgroundColor))
                .overlay(Circle().stroke(branch, lineWidth: 2))
                .frame(width: Self.wellSize + 10, height: Self.wellSize + 10)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .position(screenPoint(wellCenter(node), in: size))
        .accessibilityLabel(folds ? "\(node.collapsed ? "Unfold" : "Fold") \(node.title)" : "Add child to \(node.title)")
    }

    /// The remove badge sits on the node's top corner toward its parent, clear of the well and the fold badge.
    private func removeCenter(_ node: MindMap.Placed) -> CGPoint {
        let inward: CGFloat = node.side < 0 ? 1 : -1
        return CGPoint(x: CGFloat(node.x) + inward * CGFloat(node.width) / 2, y: CGFloat(node.y) - CGFloat(node.height) / 2)
    }

    /// A minus that deletes the node and every subnode, as one undo step. The map name has none.
    private func removeBadge(for node: MindMap.Placed, ctx: MapContext, size: CGSize) -> some View {
        let branch = node.color.isEmpty ? theme.accentColor : MindMapPainter.color(node.color)
        return Button {
            deleteNode(ctx, node.id)
            pointerID = nil
            canvasFocused = true
        } label: {
            Image(systemName: "minus")
                .font(.system(size: 9, weight: .heavy))
                .foregroundStyle(theme.textColor)
                .frame(width: Self.removeSize, height: Self.removeSize)
                .background(Circle().fill(theme.backgroundColor))
                .overlay(Circle().stroke(branch, lineWidth: 2))
                .frame(width: Self.removeSize + 10, height: Self.removeSize + 10)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .position(screenPoint(removeCenter(node), in: size))
        .accessibilityLabel(node.children > 0 ? "Delete \(node.title) and its subnodes" : "Delete \(node.title)")
    }

    /// The node under the pointer, counting the strip on its outward side where the well sits and the corner where
    /// the remove badge sits.
    private func hoverTarget(_ location: CGPoint, layout: MindMap.Layout, size: CGSize) -> String? {
        let point = canvasPoint(location, in: size)
        return layout.nodes.last { node in
            let rect = frame(node)
            let reach = wellOffset(node) - rect.width / 2 + Self.wellSize
            let zone = node.side < 0
                ? CGRect(x: rect.minX - reach, y: rect.minY, width: rect.width + reach, height: rect.height)
                : CGRect(x: rect.minX, y: rect.minY, width: rect.width + reach, height: rect.height)
            if zone.contains(point) { return true }
            guard node.id != MindMap.rootID else { return false }
            let corner = removeCenter(node)
            return hypot(point.x - corner.x, point.y - corner.y) <= Self.removeSize
        }?.id
    }

    // MARK: Inline Editor

    private func inlineEditor(for node: MindMap.Placed, in size: CGSize) -> some View {
        let scale = currentZoom
        let center = screenPoint(CGPoint(x: node.x, y: node.y), in: size)
        let width = max(120, CGFloat(node.width) * scale)
        let height = max(34, CGFloat(node.height) * scale)

        return TextField("Node title", text: $editDraft)
            .textFieldStyle(.roundedBorder)
            .font(.system(size: max(12, 13 * scale)))
            .multilineTextAlignment(.center)
            .frame(width: width, height: height)
            .position(center)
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

    private func canvas(_ ctx: MapContext, size: CGSize) -> some View {
        let layout = ctx.layout
        let byID = Dictionary(layout.nodes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let scale = currentZoom
        let shift = currentPan
        let selected = Set(selection)
        let shown: MindMap.Layout = {
            guard let dragID = draggingNodeID, let dragged = byID[dragID] else { return layout }
            return MindMap.dragPreview(layout, id: dragID, dx: Double(dragNodePoint.x) - dragged.x, dy: Double(dragNodePoint.y) - dragged.y)
        }()
        return Canvas { context, size in
            context.translateBy(x: size.width / 2 + shift.width, y: size.height / 2 + shift.height)
            context.scaleBy(x: scale, y: scale)
            MindMapPainter(colors: MindMapColors(theme), selectedIDs: selected, dropTargetID: dropTargetID).draw(shown, in: &context)
        }
        .contentShape(Rectangle())
        .focusable()
        .focusEffectDisabled()
        .focused($canvasFocused)
        .onKeyPress { press in
            handleKeyPress(press, ctx: ctx)
        }
        .onTapGesture { location in
            tap(at: location, ctx: ctx, size: size)
        }
        .gesture(DragGesture(minimumDistance: 4)
            .onChanged { value in
                if dragConsumed { return }
                if draggingNodeID == nil && dragging == .zero {
                    viewTask?.cancel()
                    let start = canvasPoint(value.startLocation, in: size)
                    if let hit = layout.nodes.last(where: { frame($0).contains(start) }) {
                        draggingNodeID = hit.id
                        dragGrab = CGSize(width: start.x - hit.x, height: start.y - hit.y)
                        selection = [hit.id]
                        canvasFocused = true
                        startEdgeScroll(ctx)
                    }
                }
                if draggingNodeID != nil {
                    dragLocation = value.location
                    dragViewSize = size
                    updateDrag(ctx)
                } else {
                    dragging = value.translation
                }
            }
            .onEnded { value in
                if dragConsumed {
                    dragConsumed = false
                } else if let dragID = draggingNodeID {
                    if let target = dropTargetID {
                        reparent(ctx, dragID, to: target, keepStyle: optionHeld || commandHeld)
                    } else if dragID == MindMap.rootID, let root = byID[dragID] {
                        moveRoot(ctx, dx: Double(dragNodePoint.x) - root.x, dy: Double(dragNodePoint.y) - root.y)
                    } else {
                        move(ctx, dragID, to: dragNodePoint)
                    }
                    endDrag()
                } else {
                    pan = CGSize(width: pan.width + value.translation.width, height: pan.height + value.translation.height)
                    dragging = .zero
                }
            })
        #if os(iOS)
        .simultaneousGesture(DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard value.translation == .zero else { return }
                let point = canvasPoint(value.startLocation, in: size)
                let hit = layout.nodes.last { frame($0).contains(point) }?.id
                if hit != pointerID { pointerID = hit }
            })
        #endif
        .simultaneousGesture(MagnifyGesture()
            .onChanged { pinch = $0.magnification }
            .onEnded { value in
                setZoom(zoom * value.magnification)
                pinch = 1
            })
        .contextMenu { contextMenuItems(ctx) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Mind map")
        .accessibilityChildren {
            ForEach(layout.nodes, id: \.id) { node in
                nodeAccessibility(node, ctx: ctx, selected: selected.contains(node.id))
            }
        }
    }

    private func nodeAccessibility(_ node: MindMap.Placed, ctx: MapContext, selected: Bool) -> some View {
        Rectangle()
            .accessibilityLabel(accessibilityLabel(node))
            .accessibilityAddTraits(foldable(node) ? .isButton : [])
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityAction { if foldable(node) { toggleFold(node.id) } else { selection = [node.id] } }
            .accessibilityAction(named: "Select") { selection = [node.id] }
            .accessibilityAction(named: "Add Child") { addChild(ctx, parentID: node.id) }
            .accessibilityAction(named: "Add Sibling") { addSibling(ctx, siblingID: node.id) }
            .accessibilityAction(named: Text(node.collapsed ? "Unfold" : "Fold")) { if foldable(node) { toggleFold(node.id) } }
            .accessibilityAction(named: Text(node.id == MindMap.rootID && focusID != nil ? "Exit Focus" : "Enter Focus")) {
                if node.id == MindMap.rootID { exitFocus() } else { enterFocus(node.id) }
            }
            .accessibilityAction(named: "Delete Node") { deleteNode(ctx, node.id) }
            .accessibilityAction(named: "Delete Single Node") { deleteSingle(ctx, node.id) }
            .accessibilityAction(named: "Detach") { detach(ctx, node.id) }
            .accessibilityAction(named: "Reset Position") { resetPositions(ctx, around: node.id) }
    }

    private func handleKeyPress(_ press: KeyPress, ctx: MapContext) -> KeyPress.Result {
        guard editingNodeID == nil, !renaming else { return .ignored }
        let mods = press.modifiers.intersection([.command, .option, .shift, .control])
        let letter = String(press.key.character).lowercased()
        if let dragID = draggingNodeID, !dragConsumed, !mods.contains(.command) {
            if press.key == .space {
                guard let target = dropTargetID else { return .handled }
                finishDrag()
                reparent(ctx, dragID, to: target, keepStyle: mods.contains(.option))
                return .handled
            }
            if letter == "d", dragID != MindMap.rootID {
                finishDrag()
                detach(ctx, dragID, at: dragNodePoint)
                return .handled
            }
        }
        if mods.contains(.command), press.characters.lowercased() == "z" {
            if mods.contains(.shift) { redo() } else { undo() }
            return .handled
        }
        if mods == [.command, .option], letter == "r" || letter == "®" {
            resetPositions(ctx, around: selectedID)
            return .handled
        }
        if mods == [.command, .shift], letter == "d" {
            detach(ctx, selectedID)
            return .handled
        }
        let arrow: MindMap.NavDirection? = switch press.key {
        case .upArrow: .up
        case .downArrow: .down
        case .leftArrow: .left
        case .rightArrow: .right
        default: nil
        }
        if let direction = arrow {
            if mods == [.command] {
                switch direction {
                case .up: reorder(ctx, selectedID, direction: -1)
                case .down: reorder(ctx, selectedID, direction: 1)
                case .left: shift(ctx, selectedID, direction: -1)
                case .right: shift(ctx, selectedID, direction: 1)
                }
                return .handled
            }
            guard mods.isEmpty || mods == [.shift] else { return .ignored }
            if let next = MindMap.navigate(in: ctx.layout, from: selectedID, direction: direction) {
                if mods == [.shift] { selection = selection.filter { $0 != next } + [next] } else { selection = [next] }
                reveal = Reveal(id: next, withParent: false)
            }
            return .handled
        }
        if mods.contains(.command) || mods.contains(.control) { return .ignored }
        switch press.key {
        case .escape:
            if selection.count > 1 { selection = [selectedID]; return .handled }
            if focusID != nil { exitFocus(); return .handled }
            return .ignored
        case .tab:
            if mods.contains(.option) { insertParent(ctx, selectedID) } else { addChild(ctx, parentID: selectedID) }
            return .handled
        case .return:
            if mods.contains(.shift) { addMain(ctx) } else { addSibling(ctx, siblingID: selectedID, above: mods.contains(.option)) }
            return .handled
        case .delete, .deleteForward:
            if mods.contains(.option) {
                deleteSingle(ctx, selectedID)
            } else if selection.count > 1 {
                deleteSelected(ctx)
            } else {
                deleteNode(ctx, selectedID)
            }
            return .handled
        case .space:
            guard mods.isEmpty else { return .ignored }
            foldSelection(ctx)
            return .handled
        default:
            return .ignored
        }
    }

    // MARK: Edit Actions

    /// The node a drawn id stands for: in focus mode the drawn root is the focused node.
    private func real(_ id: String) -> String { id == MindMap.rootID ? (focusID ?? id) : id }

    private func drawn(_ id: String) -> String { id == focusID ? MindMap.rootID : id }

    /// Saves one edit as one undo step. A node that did not exist before undoes to trashed.
    private func apply(_ after: [MindMap.Node], selectAfter: String) {
        guard !after.isEmpty else { return }
        let before = after.map { store.mindmap.node($0.id) ?? MindMap.trashed($0, now: $0.modified) }
        history.push(MindMap.UndoEntry(before: before, after: after, selectBefore: real(selectedID), selectAfter: selectAfter))
        store.mindmap.changeAll(after)
        selection = [drawn(selectAfter)]
    }

    /// Opens a node for its title, bringing it and its parent into view, since it may have just been added off screen.
    private func startEditing(_ id: String, title: String) {
        selection = [drawn(id)]
        editDraft = title
        editingNodeID = drawn(id)
        reveal = Reveal(id: drawn(id), withParent: true)
    }

    private func commitNodeEdit() {
        guard let id = editingNodeID else { return }
        editingNodeID = nil
        let target = real(id)
        if let current = store.mindmap.node(target), let updated = MindMap.renamed(current, title: editDraft, now: Kanban.now()) {
            history.push(MindMap.UndoEntry(before: [current], after: [updated], selectBefore: target, selectAfter: target))
            store.mindmap.change(updated)
        }
        canvasFocused = true
    }

    private func toggleFold(_ id: String) {
        guard let current = store.mindmap.node(real(id)) else { return }
        let next = MindMap.toggled(current, now: Kanban.now())
        history.push(MindMap.UndoEntry(before: [current], after: [next], selectBefore: real(selectedID), selectAfter: real(selectedID)))
        store.mindmap.change(next)
    }

    private func foldSelection(_ ctx: MapContext) {
        let ids = selection.filter { $0 != MindMap.rootID }.map(real)
        let changed = MindMap.folded(ids, in: ctx.nodes, now: Kanban.now())
        guard !changed.isEmpty else { return }
        let before = changed.compactMap { store.mindmap.node($0.id) }
        history.push(MindMap.UndoEntry(before: before, after: changed, selectBefore: real(selectedID), selectAfter: real(selectedID)))
        store.mindmap.changeAll(changed)
    }

    private func addChild(_ ctx: MapContext, parentID: String) {
        let result = MindMap.addChild(board: ctx.board.uuidString, nodes: ctx.nodes, parentID: real(parentID), now: Kanban.now())
        apply([result.node] + (result.unfolded.map { [$0] } ?? []), selectAfter: result.node.id)
        startEditing(result.node.id, title: result.node.title)
    }

    private func addSibling(_ ctx: MapContext, siblingID: String, above: Bool = false) {
        guard siblingID != MindMap.rootID, ctx.layout.nodes.first(where: { $0.id == siblingID })?.depth != 0 else {
            addChild(ctx, parentID: siblingID)
            return
        }
        let now = Kanban.now()
        let created = above
            ? MindMap.addSiblingAbove(board: ctx.board.uuidString, nodes: ctx.nodes, siblingID: real(siblingID), now: now)
            : MindMap.addSibling(board: ctx.board.uuidString, nodes: ctx.nodes, siblingID: real(siblingID), now: now)
        apply([created], selectAfter: created.id)
        startEditing(created.id, title: created.title)
    }

    private func insertParent(_ ctx: MapContext, _ id: String) {
        guard id != MindMap.rootID,
              let result = MindMap.insertParent(board: ctx.board.uuidString, nodes: ctx.nodes, of: real(id), now: Kanban.now()) else { return }
        apply([result.node, result.moved], selectAfter: result.node.id)
        startEditing(result.node.id, title: result.node.title)
    }

    private func reorder(_ ctx: MapContext, _ id: String, direction: Int) {
        guard id != MindMap.rootID, let moved = MindMap.reordered(real(id), direction: direction, in: ctx.nodes, now: Kanban.now()) else { return }
        apply([moved], selectAfter: moved.id)
    }

    private func shift(_ ctx: MapContext, _ id: String, direction: Int) {
        guard id != MindMap.rootID, let placed = ctx.layout.nodes.first(where: { $0.id == id }), placed.side != 0,
              let result = MindMap.shifted(real(id), side: placed.side, direction: direction, in: ctx.nodes, now: Kanban.now()) else { return }
        apply([result.node] + (result.unfolded.map { [$0] } ?? []), selectAfter: result.node.id)
    }

    private func afterDelete(_ ctx: MapContext, _ id: String) -> String {
        let parent = ctx.layout.nodes.first(where: { $0.id == id })?.parent ?? ""
        return real(parent.isEmpty ? MindMap.rootID : parent)
    }

    private func deleteNode(_ ctx: MapContext, _ id: String) {
        guard id != MindMap.rootID else { return }
        let trashed = MindMap.trashedSubtree(of: real(id), in: ctx.nodes, now: Kanban.now())
        guard !trashed.isEmpty else { return }
        apply(trashed, selectAfter: afterDelete(ctx, id))
        editingNodeID = nil
    }

    private func deleteSingle(_ ctx: MapContext, _ id: String) {
        guard id != MindMap.rootID else { return }
        let changed = MindMap.trashedSingle(real(id), in: ctx.nodes, now: Kanban.now())
        guard !changed.isEmpty else { return }
        apply(changed, selectAfter: afterDelete(ctx, id))
        editingNodeID = nil
    }

    private func deleteSelected(_ ctx: MapContext) {
        let ids = selection.filter { $0 != MindMap.rootID }.map(real)
        let trashed = MindMap.trashedNodes(ids, in: ctx.nodes, now: Kanban.now())
        guard !trashed.isEmpty else { return }
        let gone = Set(trashed.map(\.id))
        let parents = MindMap.effectiveParents(ctx.nodes)
        var next = afterDelete(ctx, selectedID)
        while gone.contains(next) {
            let up = parents[next] ?? ""
            next = up.isEmpty ? MindMap.rootID : up
        }
        apply(trashed, selectAfter: next)
        editingNodeID = nil
    }

    /// `keepStyle` (Option or Command on drop) keeps the color the node shows instead of taking the new branch's.
    private func reparent(_ ctx: MapContext, _ id: String, to targetID: String, keepStyle: Bool = false) {
        let now = Kanban.now()
        let target = real(targetID)
        let keepColor = keepStyle ? ctx.layout.nodes.first(where: { $0.id == id })?.color ?? "" : ""
        guard let moved = MindMap.reparented(real(id), to: target, in: ctx.nodes, now: now, keepColor: keepColor) else { return }
        var after = [moved]
        if target != MindMap.rootID, var parent = store.mindmap.node(target), parent.collapsed {
            parent.collapsed = false
            parent.rev += 1
            parent.modified = now
            after.append(parent)
        }
        apply(after, selectAfter: moved.id)
    }

    /// Shift-Return: a new main node below the whole map, so focus mode ends to show it.
    private func addMain(_ ctx: MapContext) {
        let full = MindMap.layoutMap(title: ctx.name, nodes: ctx.nodes)
        let created = MindMap.addMain(board: ctx.board.uuidString, nodes: ctx.nodes, layout: full, now: Kanban.now())
        focusID = nil
        apply([created], selectAfter: created.id)
        startEditing(created.id, title: created.title)
    }

    /// Drops a node with its center exactly at `point`, with its subtree.
    private func move(_ ctx: MapContext, _ id: String, to point: CGPoint) {
        guard let moved = MindMap.moved(real(id), toX: Double(point.x), y: Double(point.y), in: ctx.nodes, layout: ctx.layout, now: Kanban.now()) else { return }
        apply([moved], selectAfter: moved.id)
    }

    /// Drops the map name (dx, dy) from where it was. Its branches go with it and the main nodes of their own stay where
    /// they are on screen. In focus mode nothing else is drawn, so only the view moves.
    private func moveRoot(_ ctx: MapContext, dx: Double, dy: Double) {
        let result = MindMap.movedRoot(dx: dx, dy: dy, in: focusID == nil ? ctx.nodes : [], now: Kanban.now())
        guard result.dx != 0 || result.dy != 0 else { return }
        if !result.nodes.isEmpty { apply(result.nodes, selectAfter: real(MindMap.rootID)) }
        pan = CGSize(width: pan.width + CGFloat(result.dx) * currentZoom, height: pan.height + CGFloat(result.dy) * currentZoom)
    }

    /// Makes a subtree its own main node, where it is drawn now or at `point` while dragging.
    private func detach(_ ctx: MapContext, _ id: String, at point: CGPoint? = nil) {
        let target = real(id)
        let full = MindMap.layoutMap(title: ctx.name, nodes: ctx.nodes)
        let drawnPoint = full.nodes.first(where: { $0.id == target }).map { CGPoint(x: $0.x, y: $0.y) }
        guard let at = point.flatMap({ focusID == nil ? $0 : nil }) ?? drawnPoint,
              let detached = MindMap.detached(target, x: Double(at.x), y: Double(at.y), in: ctx.nodes, now: Kanban.now()) else { return }
        focusID = nil
        apply([detached], selectAfter: detached.id)
    }

    /// The nodes Reset Position acts on: the whole selection when it includes `id`, otherwise `id` alone.
    private func resetTargets(around id: String) -> [String] {
        (selection.contains(id) ? selection : [id]).map(real)
    }

    private func canReset(_ ctx: MapContext, around id: String) -> Bool {
        !MindMap.resetPositions(resetTargets(around: id), in: ctx.nodes, now: 0).isEmpty
    }

    /// Option-Command-R: the chosen nodes go back to automatic layout, as one undo step.
    private func resetPositions(_ ctx: MapContext, around id: String) {
        let changed = MindMap.resetPositions(resetTargets(around: id), in: ctx.nodes, now: Kanban.now())
        guard !changed.isEmpty else { return }
        let before = changed.compactMap { store.mindmap.node($0.id) }
        history.push(MindMap.UndoEntry(before: before, after: changed, selectBefore: real(selectedID), selectAfter: real(selectedID)))
        store.mindmap.changeAll(changed)
    }

    /// Follows the pointer: the dragged node's center, and the node whose frame is under the pointer if it can connect.
    private func updateDrag(_ ctx: MapContext) {
        guard let dragID = draggingNodeID else { return }
        let point = canvasPoint(dragLocation, in: dragViewSize)
        dragNodePoint = CGPoint(x: point.x - dragGrab.width, y: point.y - dragGrab.height)
        guard dragID != MindMap.rootID else { dropTargetID = nil; return }
        let moving = MindMap.dragSet(ctx.layout, id: dragID)
        dropTargetID = ctx.layout.nodes.last { candidate in
            !moving.contains(candidate.id)
                && MindMap.canReparent(real(dragID), to: real(candidate.id), in: ctx.nodes)
                && frame(candidate).contains(point)
        }?.id
    }

    /// While a node is dragged near the edge of the view, the view keeps scrolling, even when the pointer rests.
    private func startEdgeScroll(_ ctx: MapContext) {
        edgeScrollTask?.cancel()
        edgeScrollTask = Task { @MainActor in
            while !Task.isCancelled, draggingNodeID != nil {
                let step = MindMap.edgeScroll(x: Double(dragLocation.x), y: Double(dragLocation.y),
                                              width: Double(dragViewSize.width), height: Double(dragViewSize.height))
                if step.dx != 0 || step.dy != 0 {
                    pan = CGSize(width: pan.width + CGFloat(step.dx), height: pan.height + CGFloat(step.dy))
                    updateDrag(ctx)
                }
                try? await Task.sleep(for: Self.frameTime)
            }
        }
    }

    private func endDrag() {
        edgeScrollTask?.cancel()
        edgeScrollTask = nil
        draggingNodeID = nil
        dropTargetID = nil
    }

    private func finishDrag() {
        dragConsumed = true
        endDrag()
    }

    private func enterFocus(_ id: String) {
        let target = real(id)
        guard target != MindMap.rootID else { return }
        focusID = target
        selection = [MindMap.rootID]
        editingNodeID = nil
        canvasFocused = true
    }

    private func exitFocus() {
        let was = focusID
        focusID = nil
        selection = [was ?? MindMap.rootID]
        canvasFocused = true
    }

    private func undo() {
        guard let entry = history.popUndo() else { return }
        store.mindmap.applySnapshots(entry.before)
        selection = [drawn(entry.selectBefore)]
        editingNodeID = nil
    }

    private func redo() {
        guard let entry = history.popRedo() else { return }
        store.mindmap.applySnapshots(entry.after)
        selection = [drawn(entry.selectAfter)]
        editingNodeID = nil
    }

    // MARK: Drawing & Hit Testing

    private func foldable(_ node: MindMap.Placed) -> Bool { MindMapPainter.foldable(node) }

    private func accessibilityLabel(_ node: MindMap.Placed) -> String {
        guard foldable(node) else { return node.title }
        return node.collapsed ? "\(node.title), folded, \(node.hidden) hidden" : "\(node.title), \(node.children) branches"
    }

    private func frame(_ node: MindMap.Placed) -> CGRect { MindMapPainter.frame(node) }

    private func badgeCenter(_ node: MindMap.Placed) -> CGPoint { MindMapPainter.badgeCenter(node) }

    private var shiftHeld: Bool {
        #if os(macOS)
        NSEvent.modifierFlags.contains(.shift)
        #else
        false
        #endif
    }

    private var commandHeld: Bool {
        #if os(macOS)
        NSEvent.modifierFlags.contains(.command)
        #else
        false
        #endif
    }

    /// Tapping a fold badge toggles fold; tapping a node selects it; tapping an already-selected node edits it.
    /// Shift-click on the Mac adds a node to the selection or takes it out.
    private func tap(at location: CGPoint, ctx: MapContext, size: CGSize) {
        if editingNodeID != nil { commitNodeEdit() }
        let point = canvasPoint(location, in: size)
        let layout = ctx.layout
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
            if shiftHeld {
                if !selection.contains(nodeHit.id) {
                    selection.append(nodeHit.id)
                } else if selection.count > 1 {
                    selection.removeAll { $0 == nodeHit.id }
                }
            } else if selection == [nodeHit.id] {
                if nodeHit.id == MindMap.rootID && focusID == nil {
                    draft = ctx.name
                    renaming = true
                } else {
                    startEditing(nodeHit.id, title: nodeHit.title)
                }
            } else {
                selection = [nodeHit.id]
            }
            canvasFocused = true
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

    /// Pans, and zooms out only if it must, so `rect` is in view with room around it. Reduce Motion jumps there.
    private func bringIntoView(_ rect: MindMap.Bounds, size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        let view = MindMap.Viewport(x: Double(size.width / 2 + currentPan.width), y: Double(size.height / 2 + currentPan.height), zoom: Double(currentZoom))
        let next = MindMap.revealRect(rect, in: view, width: Double(size.width), height: Double(size.height))
        guard next != view else { return }
        animateView(zoom: CGFloat(next.zoom), pan: CGSize(width: CGFloat(next.x) - size.width / 2, height: CGFloat(next.y) - size.height / 2))
    }

    private func animateView(zoom goalZoom: CGFloat, pan goalPan: CGSize) {
        viewTask?.cancel()
        let startZoom = currentZoom
        let startPan = currentPan
        pinch = 1
        dragging = .zero
        guard !reduceMotion else {
            zoom = goalZoom
            pan = goalPan
            return
        }
        viewTask = Task { @MainActor in
            for step in 1...Self.revealFrames {
                try? await Task.sleep(for: Self.frameTime)
                if Task.isCancelled { return }
                let t = CGFloat(step) / CGFloat(Self.revealFrames)
                let eased = t < 0.5 ? 2 * t * t : 1 - (2 - 2 * t) * (2 - 2 * t) / 2
                zoom = startZoom + (goalZoom - startZoom) * eased
                pan = CGSize(width: startPan.width + (goalPan.width - startPan.width) * eased,
                             height: startPan.height + (goalPan.height - startPan.height) * eased)
            }
        }
    }

    /// Centers the whole visible tree and scales it to the window, never past a comfortable reading size.
    private func fit(_ layout: MindMap.Layout, _ size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        viewTask?.cancel()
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
