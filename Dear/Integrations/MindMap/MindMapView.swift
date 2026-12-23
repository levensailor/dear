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
    }

    private func map(note: Note, doc: MindMap.Doc) -> some View {
        let layout = MindMap.layoutMap(title: doc.name, nodes: store.mindmap.nodes(board: note.id))
        return VStack(spacing: 0) {
            header(note: note, doc: doc, layout: layout)
            if !store.mindmap.problem.isEmpty {
                Text(store.mindmap.problem)
                    .font(.footnote)
                    .foregroundStyle(theme.secondaryColor)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
            }
            GeometryReader { geometry in
                canvas(layout: layout, size: geometry.size)
                    .onAppear { fitIfNeeded(layout, geometry.size) }
                    .onChange(of: geometry.size) { _, size in fitIfNeeded(layout, size) }
            }
            .clipped()
        }
    }

    // MARK: Header

    private func header(note: Note, doc: MindMap.Doc, layout: MindMap.Layout) -> some View {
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

    // MARK: Canvas

    @State private var lastSize: CGSize = .zero

    private var currentZoom: CGFloat { clamp(zoom * pinch) }
    private var currentPan: CGSize { CGSize(width: pan.width + dragging.width, height: pan.height + dragging.height) }

    private func clamp(_ value: CGFloat) -> CGFloat { min(max(value, Self.minZoom), Self.maxZoom) }

    private func setZoom(_ value: CGFloat) {
        let next = clamp(value)
        let ratio = next / zoom
        pan = CGSize(width: pan.width * ratio, height: pan.height * ratio)
        zoom = next
    }

    private func canvas(layout: MindMap.Layout, size: CGSize) -> some View {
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
        }
        .contentShape(Rectangle())
        .onTapGesture { location in tap(at: location, layout: layout, size: size) }
        .gesture(DragGesture(minimumDistance: 4)
            .onChanged { dragging = $0.translation }
            .onEnded { value in
                pan = CGSize(width: pan.width + value.translation.width, height: pan.height + value.translation.height)
                dragging = .zero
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
                    .accessibilityAction { if foldable(node) { store.mindmap.toggle(node.id) } }
            }
        }
    }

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
            context.fill(shape, with: .color(branch.opacity(0.12)))
            context.stroke(shape, with: .color(branch), lineWidth: 2)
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

    /// A tap on a branch, or on its badge, folds or unfolds it.
    private func tap(at location: CGPoint, layout: MindMap.Layout, size: CGSize) {
        let scale = currentZoom
        let point = CGPoint(x: (location.x - size.width / 2 - currentPan.width) / scale,
                            y: (location.y - size.height / 2 - currentPan.height) / scale)
        let hit = layout.nodes.last { node in
            guard foldable(node) else { return false }
            let badge = badgeCenter(node)
            let reach = Self.badgeRadius + 4
            return frame(node).contains(point) || hypot(point.x - badge.x, point.y - badge.y) <= reach
        }
        if let hit { store.mindmap.toggle(hit.id) }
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
