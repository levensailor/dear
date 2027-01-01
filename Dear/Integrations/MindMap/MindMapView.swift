import SwiftUI
#if os(macOS)
import AppKit
#endif

extension MindMapColors {
    init(_ theme: Theme) { self.init(background: theme.background, text: theme.text, accent: theme.accent) }
}

/// One mind map, shown under its tab. The map name sits at the center and the branches follow the shared tidy-tree
/// layout, so the Mac, iPhone, and web draw the same tree.
struct MindMapBoardView: View {
    @Environment(NoteStore.self) private var store
    @Environment(\.dearTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let noteID: UUID
    /// A map just added from the tab bar opens with its name ready to type.
    var editRoot = false
    var onEditRoot: () -> Void = {}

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
    @State private var titleController = MindMapTitleController()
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
    @State private var saveViewTask: Task<Void, Never>?
    @State private var reveal: Reveal?
    @State private var dropTargetID: String?
    /// Set when Space or `d` finished a drag before the pointer was let go, so the release does nothing more.
    @State private var dragConsumed = false
    @State private var history = MindMap.History()
    @State private var focusID: String?
    /// The node under the pointer on the Mac, or under the last touch on iPhone, for the node well and context menu.
    @State private var pointerID: String?
    @State private var optionHeld = false
    /// The selected cross connection. Selecting a node clears it.
    @State private var selectedLinkID: String?
    /// The connection under the pointer on the Mac, or under the last touch on iPhone, for the context menu.
    @State private var pointerLinkID: String?
    /// Set by Command-L or Create Connection: the next node clicked becomes the other end.
    @State private var connectFromID: String?
    /// A Shift-drag from this node draws a new connection to wherever the pointer is.
    @State private var connectDragFrom: String?
    @State private var connectDragPoint: CGPoint = .zero
    /// The connection whose midpoint is being dragged, and where that midpoint is now.
    @State private var curvingLinkID: String?
    @State private var curvePoint: CGPoint = .zero
    @State private var editingLinkID: String?
    @State private var linkDraft = ""
    @State private var lastLinkTap: (id: String, at: Date)?

    @FocusState private var canvasFocused: Bool
    @FocusState private var nodeFieldFocused: Bool

    private static let minZoom = CGFloat(MindMap.minZoom)
    private static let maxZoom: CGFloat = 2.5
    private static let revealFrames = 15
    private static let frameTime: Duration = .milliseconds(16)
    private static let fitMaxZoom: CGFloat = 1.25
    private static let fitPadding: CGFloat = 40
    private static let zoomStep: CGFloat = 1.25
    private static let styleMarks: [String: MindMap.Marks] = ["b": .bold, "i": .italic, "u": .underline]
    private static let badgeRadius = MindMapPainter.badgeRadius
    private static let wellSize: CGFloat = 22
    private static let removeSize: CGFloat = 18
    private static let doubleTap: TimeInterval = 0.4
    private struct Choice: Hashable {
        let value: String
        let name: String
    }

    /// Names for the connection colors: the theme's own two, then the branch palette in order.
    private static let linkColorNames: [Choice] = zip(["", MindMap.textLinkColor] + MindMap.palette,
                                                      ["Accent", "Text", "Orange", "Blue", "Green", "Purple", "Amber", "Teal", "Pink", "Indigo"])
        .map { Choice(value: $0, name: $1) }
    private static let markerNames: [Choice] = zip(MindMap.linkMarkers, ["None", "Arrow", "Dot"]).map { Choice(value: $0, name: $1) }

    /// What one render of the board works from.
    private struct MapContext {
        let board: UUID
        let name: String
        /// The text at the map's center, with its styles and line breaks.
        let label: String
        let layout: MindMap.Layout
        let nodes: [MindMap.Node]
        /// Every connection on this map, with their real node ids.
        let links: [MindMap.Connection]
        /// The connections drawn on this layout. In focus mode their ends use drawn ids.
        let paths: [MindMap.LinkPath]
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
            if let note = store.note(noteID), !note.isTrashed, let doc = MindMap.parse(store.currentBody(noteID)) {
                map(note: note, doc: doc)
            } else {
                Text("Loading map…")
                    .foregroundStyle(theme.secondaryColor)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .dearSectionBackground(theme.backgroundColor, pane: .editor)
        .onChange(of: selection) { _, _ in
            if selectedLinkID != nil { selectedLinkID = nil }
        }
        .onChange(of: zoom) { _, _ in rememberView() }
        .onChange(of: pan) { _, _ in rememberView() }
    }

    // MARK: Saved View

    private var viewKey: String { "MindMapView.\(noteID.uuidString)" }

    /// This map's zoom and pan on this device, kept a moment after it stops changing.
    private func rememberView() {
        guard fitted else { return }
        saveViewTask?.cancel()
        let key = viewKey, value = [Double(zoom), Double(pan.width), Double(pan.height)]
        saveViewTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            UserDefaults.standard.set(value, forKey: key)
        }
    }

    private func restoreView() -> Bool {
        guard let saved = UserDefaults.standard.array(forKey: viewKey) as? [Double], saved.count == 3,
              saved.allSatisfy(\.isFinite), saved[0] > 0 else { return false }
        zoom = clamp(CGFloat(saved[0]))
        pan = CGSize(width: saved[1], height: saved[2])
        return true
    }

    /// Connections as this layout draws them: in focus mode the focused node is the drawn root, and the map name is not drawn.
    private func drawnLinks(_ links: [MindMap.Connection]) -> [MindMap.Connection] {
        guard focusID != nil else { return links }
        return links.compactMap { link in
            guard link.from != MindMap.rootID, link.to != MindMap.rootID else { return nil }
            var copy = link
            copy.from = drawn(link.from)
            copy.to = drawn(link.to)
            return copy
        }
    }

    private func revealTarget(_ layout: MindMap.Layout) -> RevealTarget? {
        guard let reveal, let item = layout.nodes.first(where: { $0.id == reveal.id }) else { return nil }
        let ids = reveal.withParent && !item.parent.isEmpty ? [item.id, item.parent] : [item.id]
        return MindMap.nodeBounds(layout, ids: ids).map { RevealTarget(nonce: reveal.nonce, rect: $0) }
    }

    private func map(note: Note, doc: MindMap.Doc) -> some View {
        let boardNodes = store.mindmap.nodes(board: note.id)
        let center = MindMap.label(doc)
        let fullLayout = MindMap.layoutMap(title: center, nodes: boardNodes)
        let shapedNodes = draftNodes(boardNodes)
        let shapedFull = editingNodeID == nil ? fullLayout : MindMap.layoutMap(title: editingRoot ? editDraft : center, nodes: shapedNodes)
        let focused = focusID.flatMap { id in shapedNodes.first { $0.id == id && $0.trashed == 0 } }
        let layout: MindMap.Layout
        if let focused {
            let color = shapedFull.nodes.first { $0.id == focused.id }?.color ?? ""
            layout = MindMap.layoutMap(title: focused.title, nodes: MindMap.focusNodes(shapedNodes, focusID: focused.id, color: color))
        } else {
            layout = shapedFull
        }
        let boardLinks = store.mindmap.connections(board: note.id)
        let ctx = MapContext(board: note.id, name: doc.name, label: center, layout: layout, nodes: boardNodes, links: boardLinks,
                             paths: MindMap.linkPaths(layout, connections: drawnLinks(boardLinks)))
        let exportLinks = MindMap.linkPaths(fullLayout, connections: boardLinks)
        return VStack(spacing: 0) {
            header(note: note, doc: doc, fullLayout: fullLayout, layout: layout, exportLinks: exportLinks)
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
                    if let linkID = editingLinkID, let path = ctx.paths.first(where: { $0.id == linkID }) {
                        linkTitleEditor(for: path, in: geometry.size)
                    }
                    if let from = connectFromID {
                        connectHint(from: MindMap.plainTitle(ctx.layout.nodes.first { $0.id == from }?.title ?? ctx.label))
                    }
                }
                #if os(macOS)
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let location):
                        let hit = hoverTarget(location, layout: layout, size: geometry.size)
                        if hit != pointerID { pointerID = hit }
                        let point = canvasPoint(location, in: geometry.size)
                        let link = hit == nil ? MindMap.linkHit(ctx.paths, x: point.x, y: point.y, tolerance: linkTolerance) : nil
                        if link != pointerLinkID { pointerLinkID = link }
                    case .ended:
                        if pointerID != nil { pointerID = nil }
                        if pointerLinkID != nil { pointerLinkID = nil }
                    }
                }
                .onModifierKeysChanged(mask: .option) { _, keys in optionHeld = keys.contains(.option) }
                #endif
                .onAppear {
                    fitIfNeeded(layout, geometry.size)
                    if editRoot {
                        onEditRoot()
                        startEditing(MindMap.rootID, title: MindMap.label(doc))
                    }
                }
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

    private func header(note: Note, doc: MindMap.Doc, fullLayout: MindMap.Layout, layout: MindMap.Layout, exportLinks: [MindMap.LinkPath]) -> some View {
        HStack(spacing: 10) {
            if renaming {
                TextField("Mind map name", text: $draft)
                    .designField()
                    .frame(maxWidth: 320)
                    .onSubmit { commitRename(note) }
                Button("Done") { commitRename(note) }
                    .designCommitment()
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
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    Button { toggleConnect() } label: {
                        Image(systemName: connectFromID == nil ? "point.topleft.down.to.point.bottomright.curvepath" : "xmark.circle")
                    }
                    .help(connectFromID == nil ? "Create Connection (⌘L)" : "Cancel Connection")
                    .accessibilityLabel(connectFromID == nil ? "Create Connection" : "Cancel Connection")
                    Button { undo() } label: { Image(systemName: "arrow.uturn.backward") }
                        .disabled(!history.canUndo)
                        .accessibilityLabel("Undo")
                    Button { redo() } label: { Image(systemName: "arrow.uturn.forward") }
                        .disabled(!history.canRedo)
                        .accessibilityLabel("Redo")
                    formatButtons(doc: doc)
                    Button { setZoom(zoom / Self.zoomStep) } label: { Image(systemName: "minus.magnifyingglass") }
                        .accessibilityLabel("Zoom out")
                    Button { setZoom(zoom * Self.zoomStep) } label: { Image(systemName: "plus.magnifyingglass") }
                        .accessibilityLabel("Zoom in")
                    Button { fit(layout, lastSize) } label: { Image(systemName: "arrow.up.left.and.down.right.magnifyingglass") }
                        .accessibilityLabel("Fit to screen")
                    Menu {
                        ForEach(MindMapExport.Format.allCases) { format in
                            Button("Export as \(format.title)…") { export(format, name: doc.name, layout: fullLayout, links: exportLinks) }
                        }
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .accessibilityLabel("Export")
                }
            }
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
                        Button(MindMap.plainTitle(node.title)) { enterFocus(node.id) }
                    }
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(theme.secondaryColor)
                        .accessibilityHidden(true)
                    Text(MindMap.plainTitle(focused.title))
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
    private func export(_ format: MindMapExport.Format, name: String, layout: MindMap.Layout, links: [MindMap.LinkPath]) {
        let data = MindMapExport.data(format, layout: layout, links: links, colors: MindMapColors(theme))
        NoteExporter.deliver(data, name: MindMapExport.fileName(name, format), type: format.contentType)
    }

    private func commitRename(_ note: Note) {
        renaming = false
        if let next = MindMap.rename(store.currentBody(note.id), to: draft) { store.replaceBody(note.id, with: next) }
    }

    // MARK: Visible Node Action Menu (iOS & macOS)

    /// The selected connection's bar when one is selected, otherwise the selected node's.
    @ViewBuilder
    private func nodeActionBar(_ ctx: MapContext) -> some View {
        if let id = selectedLinkID, let link = ctx.links.first(where: { $0.id == id && $0.trashed == 0 }) {
            linkBar(link)
        } else {
            nodeBar(ctx)
        }
    }

    private func linkBar(_ link: MindMap.Connection) -> some View {
        HStack(spacing: 12) {
            Text(link.title.isEmpty ? "Connection" : link.title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(theme.secondaryColor)
                .lineLimit(1)
            Spacer()
            Button { startLinkTitle(link) } label: { Label("Title", systemImage: "character.cursor.ibeam") }
            Menu { linkActions(link) } label: { Label("Style", systemImage: "paintbrush") }
                .accessibilityLabel("Connection style")
            Button(role: .destructive) { deleteLink(link.id) } label: { Label("Delete Connection", systemImage: "trash") }
        }
        .font(.caption)
        .buttonStyle(.borderless)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .dearSectionBackground(theme.backgroundColor, pane: .editor)
        .overlay(alignment: .top) { Divider() }
    }

    @ViewBuilder
    private func choice(_ name: String, chosen: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            if chosen { Label(name, systemImage: "checkmark") } else { Text(name) }
        }
    }

    /// A connection's actions, shared by the context menu, the connection bar, and VoiceOver.
    @ViewBuilder
    private func linkActions(_ link: MindMap.Connection) -> some View {
        Button { startLinkTitle(link) } label: { Label(link.title.isEmpty ? "Add Title" : "Edit Title", systemImage: "character.cursor.ibeam") }
        if link.curveX != 0 || link.curveY != 0 {
            Button { straighten(link.id) } label: { Label("Straighten", systemImage: "line.diagonal") }
        }
        Menu("Start") {
            ForEach(Self.markerNames, id: \.value) { item in
                choice(item.name, chosen: link.startMarker == item.value) { restyle(link.id) { MindMap.restyled($0, startMarker: item.value, now: $1) } }
            }
        }
        Menu("End") {
            ForEach(Self.markerNames, id: \.value) { item in
                choice(item.name, chosen: link.endMarker == item.value) { restyle(link.id) { MindMap.restyled($0, endMarker: item.value, now: $1) } }
            }
        }
        Menu("Width") {
            ForEach(Array(MindMap.linkWidths), id: \.self) { width in
                choice("\(width) pt", chosen: link.width == width) { restyle(link.id) { MindMap.restyled($0, width: width, now: $1) } }
            }
        }
        choice("Dashed", chosen: link.dashed) { restyle(link.id) { MindMap.restyled($0, dashed: !link.dashed, now: $1) } }
        Menu("Color") {
            ForEach(Self.linkColorNames, id: \.value) { item in
                choice(item.name, chosen: link.color == item.value) { restyle(link.id) { MindMap.restyled($0, color: item.value, now: $1) } }
            }
        }
        Divider()
        Button(role: .destructive) { deleteLink(link.id) } label: { Label("Delete Connection", systemImage: "trash") }
    }

    private func nodeBar(_ ctx: MapContext) -> some View {
        let current = ctx.layout.nodes.first(where: { $0.id == selectedID })
        let isRoot = selectedID == MindMap.rootID
        let source = real(selectedID)
        let titles = Dictionary(ctx.nodes.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })
        let reparentTargets: [(id: String, title: String)] = isRoot ? [] : MindMap.reparentTargets(source, in: ctx.nodes).map { id in
            (id: id, title: id == MindMap.rootID ? ctx.name : MindMap.plainTitle(titles[id] ?? ""))
        }

        return HStack(spacing: 12) {
            Text(MindMap.plainTitle(current?.title ?? ctx.label))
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
                    if let current { startEditing(current.id, title: current.id == MindMap.rootID && focusID == nil ? ctx.label : current.title) }
                } label: {
                    Label("Edit Title", systemImage: "pencil")
                }
                if !reparentTargets.isEmpty {
                    Menu {
                        ForEach(reparentTargets, id: \.id) { target in
                            Button(MindMap.plainTitle(target.title)) {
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
        .dearSectionBackground(theme.backgroundColor, pane: .editor)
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
        Button { startConnect(from: node.id) } label: { Label("Create Connection", systemImage: "point.topleft.down.to.point.bottomright.curvepath") }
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
        } else if let id = pointerLinkID ?? selectedLinkID, let link = ctx.links.first(where: { $0.id == id && $0.trashed == 0 }) {
            linkActions(link)
        }
    }

    // MARK: Node Well

    /// The Mac shows the well on the hovered node; iPhone keeps it beside the selected node.
    private func wellTarget(_ ctx: MapContext) -> MindMap.Placed? {
        #if os(macOS)
        guard let id = pointerID else { return nil }
        #else
        guard let id = selection.last else { return nil }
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
        .accessibilityLabel(folds ? "\(node.collapsed ? "Unfold" : "Fold") \(MindMap.plainTitle(node.title))" : "Add child to \(MindMap.plainTitle(node.title))")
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
        .accessibilityLabel(node.children > 0 ? "Delete \(MindMap.plainTitle(node.title)) and its subnodes" : "Delete \(MindMap.plainTitle(node.title))")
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

    /// The board's nodes with the open title as typed, so the edited node grows by the layout's width rules.
    private func draftNodes(_ nodes: [MindMap.Node]) -> [MindMap.Node] {
        guard let id = editingNodeID.map(real) else { return nodes }
        return nodes.map { node in
            guard node.id == id else { return node }
            var next = node
            next.title = editDraft
            return next
        }
    }

    /// The open title sits over the node, in the painter's font, color and inset at the current zoom, so the title reads
    /// once and edits in place. Lines wrap after 40 characters as they do on the map. The painter leaves this node's title
    /// out while it is open.
    private func inlineEditor(for node: MindMap.Placed, in size: CGSize) -> some View {
        let scale = currentZoom
        let root = node.depth == 0
        let inset = MindMapPainter.titleInset
        let center = screenPoint(CGPoint(x: node.x, y: node.y), in: size)
        let width = max(1, (CGFloat(node.width) - inset * 2) * scale)
        let height = max(1, (CGFloat(node.height) - inset * 2) * scale)
        let color = root ? theme.backgroundColor : theme.textColor
        return MindMapTitleEditor(
            title: editDraft,
            look: MindMapTitleLook(root: root, scale: scale, color: color),
            controller: titleController,
            onChange: { editDraft = $0 },
            onCommit: { commitNodeEdit() },
            onCancel: {
                editingNodeID = nil
                canvasFocused = true
            }
        )
        .frame(width: width, height: height)
        .position(center)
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
        let links: [MindMap.LinkPath] = {
            guard draggingNodeID != nil || curvingLinkID != nil else { return ctx.paths }
            let bent = drawnLinks(ctx.links).map { link -> MindMap.Connection in
                guard link.id == curvingLinkID, let from = byID[link.from], let to = byID[link.to] else { return link }
                var copy = link
                copy.curveX = Double(curvePoint.x) - (from.x + to.x) / 2
                copy.curveY = Double(curvePoint.y) - (from.y + to.y) / 2
                return copy
            }
            return MindMap.linkPaths(shown, connections: bent)
        }()
        let connectLine: (from: CGPoint, to: CGPoint)? = connectDragFrom.flatMap { id in
            byID[id].map { (CGPoint(x: $0.x, y: $0.y), connectDragPoint) }
        }
        return Canvas { context, size in
            context.translateBy(x: size.width / 2 + shift.width, y: size.height / 2 + shift.height)
            context.scaleBy(x: scale, y: scale)
            MindMapPainter(colors: MindMapColors(theme), selectedIDs: selected, dropTargetID: dropTargetID, links: links, selectedLinkID: selectedLinkID,
                           editingID: editingNodeID)
                .draw(shown, in: &context)
            if let connectLine {
                var line = Path()
                line.move(to: connectLine.from)
                line.addLine(to: connectLine.to)
                context.stroke(line, with: .color(theme.accentColor), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [6, 5]))
            }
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
                if connectDragFrom != nil {
                    connectDragPoint = canvasPoint(value.location, in: size)
                    dropTargetID = connectTarget(ctx, from: connectDragFrom, at: connectDragPoint)
                    return
                }
                if curvingLinkID != nil {
                    curvePoint = canvasPoint(value.location, in: size)
                    return
                }
                if draggingNodeID == nil && dragging == .zero {
                    viewTask?.cancel()
                    let start = canvasPoint(value.startLocation, in: size)
                    if let id = selectedLinkID, let path = ctx.paths.first(where: { $0.id == id }),
                       onHandle(path, start) {
                        curvingLinkID = id
                        curvePoint = canvasPoint(value.location, in: size)
                        return
                    }
                    if shiftHeld, let hit = layout.nodes.last(where: { frame($0).contains(start) }) {
                        connectDragFrom = hit.id
                        connectDragPoint = canvasPoint(value.location, in: size)
                        canvasFocused = true
                        return
                    }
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
                if let from = connectDragFrom {
                    let target = connectTarget(ctx, from: from, at: canvasPoint(value.location, in: size))
                    connectDragFrom = nil
                    dropTargetID = nil
                    if let target { connect(ctx, from: from, to: target) }
                } else if let id = curvingLinkID {
                    curvingLinkID = nil
                    curve(ctx, id, to: canvasPoint(value.location, in: size))
                } else if dragConsumed {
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
                let link = hit == nil ? MindMap.linkHit(ctx.paths, x: point.x, y: point.y, tolerance: linkTolerance) : nil
                if link != pointerLinkID { pointerLinkID = link }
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
            ForEach(ctx.paths, id: \.id) { path in
                linkAccessibility(path, ctx: ctx)
            }
        }
    }

    private func linkAccessibility(_ path: MindMap.LinkPath, ctx: MapContext) -> some View {
        let names = Dictionary(ctx.layout.nodes.map { ($0.id, MindMap.plainTitle($0.title)) }, uniquingKeysWith: { a, _ in a })
        let link = ctx.links.first { $0.id == path.id }
        let ends = link.map { "\(names[drawn($0.from)] ?? "") to \(names[drawn($0.to)] ?? "")" } ?? ""
        return Rectangle()
            .accessibilityLabel(path.title.isEmpty ? "Connection, \(ends)" : "Connection \(path.title), \(ends)")
            .accessibilityAddTraits(selectedLinkID == path.id ? .isSelected : [])
            .accessibilityAction { selectLink(path.id) }
            .accessibilityAction(named: "Edit Title") { if let link { startLinkTitle(link) } }
            .accessibilityAction(named: "Straighten") { straighten(path.id) }
            .accessibilityAction(named: "Delete Connection") { deleteLink(path.id) }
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
        guard editingNodeID == nil, editingLinkID == nil, !renaming else { return .ignored }
        let mods = press.modifiers.intersection([.command, .option, .shift, .control])
        let letter = String(press.key.character).lowercased()
        if mods == [.command], letter == "l" {
            toggleConnect()
            return .handled
        }
        if press.key == .escape, connectFromID != nil {
            connectFromID = nil
            return .handled
        }
        if let linkID = selectedLinkID, mods.isEmpty {
            switch press.key {
            case .delete, .deleteForward:
                deleteLink(linkID)
                return .handled
            case .escape:
                selectedLinkID = nil
                return .handled
            case .return:
                if let link = store.mindmap.connection(linkID) { startLinkTitle(link) }
                return .handled
            default:
                break
            }
        }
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
        if (mods == [.command] || mods == [.control]), let mark = Self.styleMarks[letter] {
            applyMark(mark, ctx: ctx)
            return .handled
        }
        if selection.isEmpty, ![.escape, .upArrow, .downArrow, .leftArrow, .rightArrow].contains(press.key) {
            return [.delete, .deleteForward].contains(press.key) ? .handled : .ignored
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

    /// Saves one edit as one undo step. A node that did not exist before undoes to trashed. Deleting a node trashes the
    /// connections that end at it in the same step, so undo brings them back with it.
    private func apply(_ after: [MindMap.Node], selectAfter: String) {
        guard !after.isEmpty else { return }
        let before = after.map { store.mindmap.node($0.id) ?? MindMap.trashed($0, now: $0.modified) }
        let removed = Set(after.filter { $0.trashed > 0 && (store.mindmap.node($0.id)?.trashed ?? 0) == 0 }.map(\.id))
        let linksAfter = removed.isEmpty ? [] : MindMap.trashedLinks(touching: removed, in: Array(store.mindmap.connections.values), now: Kanban.now())
        let linksBefore = linksAfter.compactMap { store.mindmap.connection($0.id) }
        history.push(MindMap.UndoEntry(before: before, after: after, selectBefore: real(selectedID), selectAfter: selectAfter,
                                       linksBefore: linksBefore, linksAfter: linksAfter))
        store.mindmap.changeAll(after)
        store.mindmap.changeLinks(linksAfter)
        selection = [drawn(selectAfter)]
    }

    /// Saves one connection edit as one undo step. A connection that did not exist before undoes to trashed.
    private func applyLinks(_ after: [MindMap.Connection]) {
        guard !after.isEmpty else { return }
        let before = after.map { store.mindmap.connection($0.id) ?? MindMap.trashedLink($0, now: $0.modified) }
        history.push(MindMap.UndoEntry(before: [], after: [], selectBefore: real(selectedID), selectAfter: real(selectedID),
                                       linksBefore: before, linksAfter: after))
        store.mindmap.changeLinks(after)
    }

    // MARK: Connection Actions

    private var linkTolerance: Double { MindMap.linkHitTolerance / Double(max(currentZoom, 0.2)) }

    /// Whether `point`, in map coordinates, is on the midpoint handle of `path`.
    private func onHandle(_ path: MindMap.LinkPath, _ point: CGPoint) -> Bool {
        hypot(Double(point.x) - path.midX, Double(point.y) - path.midY) <= Double(MindMapPainter.handleRadius) + linkTolerance
    }

    /// Command-L or the toolbar: the selected node becomes the start, and the next node clicked the end. Again cancels.
    private func toggleConnect() {
        if connectFromID != nil { connectFromID = nil } else if !selection.isEmpty { startConnect(from: selectedID) }
    }

    private func startConnect(from id: String) {
        editingNodeID = nil
        selectedLinkID = nil
        selection = [id]
        connectFromID = id
        canvasFocused = true
    }

    /// The drawn node under `point` that `from` may connect to.
    private func connectTarget(_ ctx: MapContext, from: String?, at point: CGPoint) -> String? {
        guard let from else { return nil }
        return ctx.layout.nodes.last { node in
            node.id != from && frame(node).contains(point) && MindMap.canConnect(real(from), to: real(node.id), nodes: ctx.nodes, connections: ctx.links)
        }?.id
    }

    private func connect(_ ctx: MapContext, from: String, to: String) {
        let a = real(from), b = real(to)
        guard MindMap.canConnect(a, to: b, nodes: ctx.nodes, connections: ctx.links) else { return }
        let link = MindMap.newConnection(board: ctx.board.uuidString, from: a, to: b, now: Kanban.now())
        applyLinks([link])
        connectFromID = nil
        selectLink(link.id)
    }

    private func selectLink(_ id: String) {
        selectedLinkID = id
        editingNodeID = nil
        canvasFocused = true
    }

    /// Drops the midpoint of a connection at `point`, bending the line through it.
    private func curve(_ ctx: MapContext, _ id: String, to point: CGPoint) {
        let byID = Dictionary(ctx.layout.nodes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        guard let link = store.mindmap.connection(id), let from = byID[drawn(link.from)], let to = byID[drawn(link.to)],
              let next = MindMap.curved(link, x: Double(point.x) - (from.x + to.x) / 2, y: Double(point.y) - (from.y + to.y) / 2, now: Kanban.now()) else { return }
        applyLinks([next])
    }

    private func straighten(_ id: String) {
        guard let link = store.mindmap.connection(id), let next = MindMap.curved(link, x: 0, y: 0, now: Kanban.now()) else { return }
        applyLinks([next])
    }

    private func restyle(_ id: String, _ change: (MindMap.Connection, Int64) -> MindMap.Connection?) {
        guard let link = store.mindmap.connection(id), let next = change(link, Kanban.now()) else { return }
        applyLinks([next])
    }

    private func deleteLink(_ id: String) {
        guard let link = store.mindmap.connection(id), link.trashed == 0 else { return }
        applyLinks([MindMap.trashedLink(link, now: Kanban.now())])
        if selectedLinkID == id { selectedLinkID = nil }
        canvasFocused = true
    }

    private func startLinkTitle(_ link: MindMap.Connection) {
        selectedLinkID = link.id
        linkDraft = link.title
        editingLinkID = link.id
    }

    private func commitLinkTitle() {
        guard let id = editingLinkID else { return }
        editingLinkID = nil
        if let link = store.mindmap.connection(id), let next = MindMap.retitled(link, title: linkDraft, now: Kanban.now()) { applyLinks([next]) }
        canvasFocused = true
    }

    private func linkTitleEditor(for path: MindMap.LinkPath, in size: CGSize) -> some View {
        TextField("Connection title", text: $linkDraft)
            .designField(focus: $nodeFieldFocused)
            .font(.system(size: 12))
            .multilineTextAlignment(.center)
            .frame(width: 180)
            .position(screenPoint(CGPoint(x: path.midX, y: path.midY), in: size))
            .onSubmit { commitLinkTitle() }
            .onKeyPress(.escape) {
                editingLinkID = nil
                canvasFocused = true
                return .handled
            }
            .onAppear { nodeFieldFocused = true }
    }

    private func connectHint(from title: String) -> some View {
        VStack {
            HStack(spacing: 8) {
                Text("Choose a node to connect to \(title).")
                Button("Cancel") { connectFromID = nil }
            }
            .font(.caption)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Capsule().fill(theme.backgroundColor))
            .overlay(Capsule().stroke(theme.accentColor, lineWidth: 1))
            .padding(.top, 8)
            Spacer()
        }
        .buttonStyle(.borderless)
    }

    /// Opens a node for its title, bringing it and its parent into view, since it may have just been added off screen.
    private func startEditing(_ id: String, title: String) {
        selection = [drawn(id)]
        editDraft = title
        editingNodeID = drawn(id)
        reveal = Reveal(id: drawn(id), withParent: true)
    }

    /// The map name is open in place: renaming it renames the map and its tab.
    private var editingRoot: Bool { editingNodeID == MindMap.rootID && focusID == nil }

    private func commitNodeEdit() {
        guard let id = editingNodeID else { return }
        if editingRoot {
            editingNodeID = nil
            applyLabel(editDraft)
            canvasFocused = true
            return
        }
        editingNodeID = nil
        let target = real(id)
        if let current = store.mindmap.node(target), let updated = MindMap.renamed(current, title: editDraft, now: Kanban.now()) {
            history.push(MindMap.UndoEntry(before: [current], after: [updated], selectBefore: target, selectAfter: target))
            store.mindmap.change(updated)
        }
        canvasFocused = true
    }

    /// Saves new text for the map's center, with any nodes that changed along with it, as one undo step.
    private func applyLabel(_ source: String, nodes after: [MindMap.Node] = []) {
        guard let doc = MindMap.parse(store.currentBody(noteID)) else { return }
        let beforeLabel = MindMap.label(doc)
        let next = MindMap.cleanTitle(source)
        let body = MindMap.relabeled(store.currentBody(noteID), to: next)
        guard body != nil || !after.isEmpty else { return }
        let before = after.map { store.mindmap.node($0.id) ?? MindMap.trashed($0, now: $0.modified) }
        history.push(MindMap.UndoEntry(before: before, after: after, selectBefore: real(selectedID), selectAfter: real(selectedID),
                                       labelBefore: body == nil ? nil : beforeLabel, labelAfter: body == nil ? nil : next))
        if !after.isEmpty { store.mindmap.changeAll(after) }
        if let body { store.replaceBody(noteID, with: body) }
    }

    /// Styles the text selected in the open title, or with none open the whole text of every selected node.
    private func applyMark(_ mark: MindMap.Marks, ctx: MapContext) {
        if editingNodeID != nil {
            titleController.toggle(mark)
            titleController.focus()
            return
        }
        let ids = selection.map(real)
        let includeCenter = selection.contains(MindMap.rootID) && focusID == nil
        let styled = MindMap.styled(ids, with: mark, in: ctx.nodes, label: includeCenter ? ctx.label : nil, now: Kanban.now())
        if let next = styled.label {
            applyLabel(next, nodes: styled.nodes)
            return
        }
        guard !styled.nodes.isEmpty else { return }
        let before = styled.nodes.compactMap { store.mindmap.node($0.id) }
        history.push(MindMap.UndoEntry(before: before, after: styled.nodes, selectBefore: real(selectedID), selectAfter: real(selectedID)))
        store.mindmap.changeAll(styled.nodes)
    }

    /// The header's Bold, Italic, Underline, and Line Break controls, next to Undo and Redo.
    private func formatButtons(doc: MindMap.Doc) -> some View {
        let marks = shownMarks(doc)
        return HStack(spacing: 4) {
            formatButton("Bold", icon: "bold", on: marks.contains(.bold), enabled: editingNodeID != nil || !selection.isEmpty) {
                applyMark(.bold, ctx: currentContext(doc))
            }
            formatButton("Italic", icon: "italic", on: marks.contains(.italic), enabled: editingNodeID != nil || !selection.isEmpty) {
                applyMark(.italic, ctx: currentContext(doc))
            }
            formatButton("Underline", icon: "underline", on: marks.contains(.underline), enabled: editingNodeID != nil || !selection.isEmpty) {
                applyMark(.underline, ctx: currentContext(doc))
            }
            Button { titleController.insertBreak(); titleController.focus() } label: {
                Image(systemName: "arrow.turn.down.left")
            }
            .disabled(editingNodeID == nil)
            .help("Line Break (Shift-Return)")
            .accessibilityLabel("Line Break")
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Text style")
    }

    private func formatButton(_ name: String, icon: String, on: Bool, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .fontWeight(on ? .bold : .regular)
                .foregroundStyle(on ? theme.accentColor : theme.textColor)
        }
        .disabled(!enabled)
        .help("\(name) (⌘\(name.prefix(1)))")
        .accessibilityLabel(name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// The styles the header shows: the open title's, or the ones every selected node has throughout.
    private func shownMarks(_ doc: MindMap.Doc) -> MindMap.Marks {
        if editingNodeID != nil { return titleController.marks }
        let titles = selection.compactMap { id -> String? in
            if id == MindMap.rootID, focusID == nil { return MindMap.label(doc) }
            return store.mindmap.node(real(id))?.title
        }
        guard let first = titles.first else { return [] }
        return titles.dropFirst().reduce(MindMap.titleMarks(first)) { $0.intersection(MindMap.titleMarks($1)) }
    }

    /// A context for header actions that run outside the canvas render.
    private func currentContext(_ doc: MindMap.Doc) -> MapContext {
        let nodes = store.mindmap.nodes(board: noteID)
        let label = MindMap.label(doc)
        let layout = MindMap.layoutMap(title: label, nodes: nodes)
        return MapContext(board: noteID, name: doc.name, label: label, layout: layout, nodes: nodes,
                          links: store.mindmap.connections(board: noteID), paths: [])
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
        let full = MindMap.layoutMap(title: ctx.label, nodes: ctx.nodes)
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
        let full = MindMap.layoutMap(title: ctx.label, nodes: ctx.nodes)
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
        store.mindmap.applyLinkSnapshots(entry.linksBefore)
        if let label = entry.labelBefore { restoreLabel(label) }
        selection = [drawn(entry.selectBefore)]
        editingNodeID = nil
        editingLinkID = nil
    }

    private func redo() {
        guard let entry = history.popRedo() else { return }
        store.mindmap.applySnapshots(entry.after)
        store.mindmap.applyLinkSnapshots(entry.linksAfter)
        if let label = entry.labelAfter { restoreLabel(label) }
        selection = [drawn(entry.selectAfter)]
        editingNodeID = nil
        editingLinkID = nil
    }

    private func restoreLabel(_ label: String) {
        if let next = MindMap.relabeled(store.currentBody(noteID), to: label) { store.replaceBody(noteID, with: next) }
    }

    // MARK: Drawing & Hit Testing

    private func foldable(_ node: MindMap.Placed) -> Bool { MindMapPainter.foldable(node) }

    private func accessibilityLabel(_ node: MindMap.Placed) -> String {
        let name = MindMap.plainTitle(node.title)
        guard foldable(node) else { return name }
        return node.collapsed ? "\(name), folded, \(node.hidden) hidden" : "\(name), \(node.children) branches"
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
    /// While connecting, a tap on another node finishes the connection and a tap anywhere else cancels it. A tap on a
    /// connection selects it; a double tap on its midpoint straightens it, and anywhere else on it edits its title.
    private func tap(at location: CGPoint, ctx: MapContext, size: CGSize) {
        if editingNodeID != nil { commitNodeEdit() }
        if editingLinkID != nil { commitLinkTitle() }
        let point = canvasPoint(location, in: size)
        let layout = ctx.layout
        if let from = connectFromID {
            if let target = connectTarget(ctx, from: from, at: point) {
                connect(ctx, from: from, to: target)
            } else if layout.nodes.last(where: { frame($0).contains(point) }) == nil {
                connectFromID = nil
            }
            canvasFocused = true
            return
        }
        if layout.nodes.last(where: { frame($0).contains(point) }) == nil,
           let linkID = MindMap.linkHit(ctx.paths, x: Double(point.x), y: Double(point.y), tolerance: linkTolerance + Double(MindMapPainter.handleRadius)) {
            let now = Date()
            if let last = lastLinkTap, last.id == linkID, now.timeIntervalSince(last.at) < Self.doubleTap {
                lastLinkTap = nil
                if let path = ctx.paths.first(where: { $0.id == linkID }), onHandle(path, point) {
                    straighten(linkID)
                } else if let link = store.mindmap.connection(linkID) {
                    startLinkTitle(link)
                }
            } else {
                lastLinkTap = (linkID, now)
                selectLink(linkID)
            }
            return
        }
        lastLinkTap = nil
        if selectedLinkID != nil { selectedLinkID = nil }
        if let badgeHit = layout.nodes.last(where: { node in
            guard foldable(node) else { return false }
            let badge = badgeCenter(node)
            return hypot(point.x - badge.x, point.y - badge.y) <= Self.badgeRadius + 4
        }) {
            toggleFold(badgeHit.id)
            canvasFocused = true
            return
        }
        let nodeHit = layout.nodes.last(where: { frame($0).contains(point) })
        if let nodeHit, !shiftHeld, selection == [nodeHit.id] {
            startEditing(nodeHit.id, title: nodeHit.title)
        } else {
            selection = MindMap.clickSelection(selection, hit: nodeHit?.id, extend: shiftHeld)
        }
        canvasFocused = true
    }

    // MARK: Fit

    /// The first time the map has a size it opens where it was left on this device, or fitted to the window.
    private func fitIfNeeded(_ layout: MindMap.Layout, _ size: CGSize) {
        lastSize = size
        guard !fitted, size.width > 0, size.height > 0 else { return }
        if !restoreView() { fit(layout, size) }
        fitted = true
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
