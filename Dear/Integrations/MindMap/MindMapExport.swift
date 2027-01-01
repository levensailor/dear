import SwiftUI
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// The theme colors a map is drawn with, as `#RRGGBB`, so drawing and export do not need the app's `Theme`.
struct MindMapColors: Equatable, Sendable {
    var background: String
    var text: String
    var accent: String

    static let light = MindMapColors(background: "#FBFAF7", text: "#2A2826", accent: "#5B6CFF")
    static let dark = MindMapColors(background: "#1C1A24", text: "#F4F0EA", accent: "#9AA6FF")
}

/// Draws a laid-out map. The board draws through it with the live selection, and export draws the whole tree with
/// none, so a PNG or PDF looks like the map on screen.
struct MindMapPainter {
    var colors: MindMapColors
    var selectedIDs: Set<String> = []
    var dropTargetID: String?
    var links: [MindMap.LinkPath] = []
    var selectedLinkID: String?
    /// The node whose title is open in the inline editor; its box and branch are drawn, its title is not.
    var editingID: String?

    static let badgeRadius: CGFloat = 10
    static let handleRadius: CGFloat = 6
    /// The room between a node's side and its text.
    static let titleInset: CGFloat = 12

    static func titleSize(root: Bool) -> CGFloat { root ? 16 : 13 }
    static func lineHeight(root: Bool) -> CGFloat { CGFloat(root ? MindMap.layout.rootLineHeight : MindMap.layout.lineHeight) }

    /// A main node's text is bold to begin with, so bold there is a weight heavier.
    static func titleFont(_ marks: MindMap.Marks, root: Bool) -> Font {
        let bold = marks.contains(.bold)
        let weight: Font.Weight = root ? (bold ? .black : .bold) : (bold ? .bold : .regular)
        let font = Font.system(size: titleSize(root: root), weight: weight)
        return marks.contains(.italic) ? font.italic() : font
    }

    /// One drawn line of a title, each run in its own style.
    static func titleText(_ line: [MindMap.TextRun], root: Bool) -> AttributedString {
        let single: Text.LineStyle = .single
        var out = AttributedString()
        for run in line {
            var part = AttributedString(run.text)
            part.swiftUI.font = titleFont(run.marks, root: root)
            if run.marks.contains(.underline) { part.swiftUI.underlineStyle = single }
            out.append(part)
        }
        return out
    }

    func drawsTitle(_ node: MindMap.Placed) -> Bool { node.id != editingID }

    var backgroundColor: Color { Self.color(colors.background) }
    var textColor: Color { Self.color(colors.text) }
    var accentColor: Color { Self.color(colors.accent) }

    /// A connection's color: the theme accent, the theme text color, or its own.
    func linkColor(_ value: String) -> Color {
        if value.isEmpty { return accentColor }
        return value == MindMap.textLinkColor ? textColor : Self.color(value)
    }

    func draw(_ layout: MindMap.Layout, in context: inout GraphicsContext) {
        drawBranches(layout, in: &context)
        for link in links { drawLine(link, in: &context) }
        for node in layout.nodes { draw(node, in: &context) }
        for link in links { drawLabel(link, in: &context) }
    }

    /// A cross connection: dashed or solid, with its markers, drawn under the nodes so it meets their edges.
    func drawLine(_ link: MindMap.LinkPath, in context: inout GraphicsContext) {
        let start = CGPoint(x: link.startX, y: link.startY)
        let end = CGPoint(x: link.endX, y: link.endY)
        let control = CGPoint(x: link.controlX, y: link.controlY)
        var path = Path()
        path.move(to: start)
        path.addQuadCurve(to: end, control: control)
        let width = CGFloat(link.width)
        let color = linkColor(link.color)
        if link.id == selectedLinkID { context.stroke(path, with: .color(accentColor.opacity(0.3)), style: StrokeStyle(lineWidth: width + 6, lineCap: .round)) }
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, dash: link.dashed ? [width * 3, width * 2.5] : []))
        drawMarker(link.endMarker, at: end, away: control, other: start, width: width, color: color, in: &context)
        drawMarker(link.startMarker, at: start, away: control, other: end, width: width, color: color, in: &context)
    }

    private func drawMarker(_ marker: String, at tip: CGPoint, away control: CGPoint, other: CGPoint, width: CGFloat, color: Color, in context: inout GraphicsContext) {
        switch marker {
        case "arrow":
            var dx = tip.x - control.x, dy = tip.y - control.y
            if dx == 0 && dy == 0 { dx = tip.x - other.x; dy = tip.y - other.y }
            let length = max((dx * dx + dy * dy).squareRoot(), 0.0001)
            let ux = dx / length, uy = dy / length
            let size = 7 + width * 2
            let baseX = tip.x - ux * size, baseY = tip.y - uy * size
            var head = Path()
            head.move(to: tip)
            head.addLine(to: CGPoint(x: baseX - uy * size * 0.55, y: baseY + ux * size * 0.55))
            head.addLine(to: CGPoint(x: baseX + uy * size * 0.55, y: baseY - ux * size * 0.55))
            head.closeSubpath()
            context.fill(head, with: .color(color))
        case "dot":
            let r = 2.5 + width
            context.fill(Path(ellipseIn: CGRect(x: tip.x - r, y: tip.y - r, width: r * 2, height: r * 2)), with: .color(color))
        default:
            break
        }
    }

    /// The title in a pill at the line's midpoint, and on the selected line the handle that bends it.
    func drawLabel(_ link: MindMap.LinkPath, in context: inout GraphicsContext) {
        let mid = CGPoint(x: link.midX, y: link.midY)
        let color = linkColor(link.color)
        if !link.title.isEmpty {
            let text = context.resolve(Text(link.title).font(.system(size: 12, weight: .medium)).foregroundStyle(textColor))
            let size = text.measure(in: CGSize(width: 220, height: 40))
            let pill = CGRect(x: mid.x - size.width / 2 - 8, y: mid.y - size.height / 2 - 3, width: size.width + 16, height: size.height + 6)
            let shape = Path(roundedRect: pill, cornerRadius: pill.height / 2)
            context.fill(shape, with: .color(backgroundColor))
            context.stroke(shape, with: .color(color), lineWidth: 1.5)
            context.draw(text, in: pill.insetBy(dx: 8, dy: 3))
        }
        guard link.id == selectedLinkID else { return }
        let r = Self.handleRadius
        let handle = Path(ellipseIn: CGRect(x: mid.x - r, y: mid.y - r, width: r * 2, height: r * 2))
        context.fill(handle, with: .color(backgroundColor))
        context.stroke(handle, with: .color(accentColor), lineWidth: 2)
    }

    private func drawBranches(_ layout: MindMap.Layout, in context: inout GraphicsContext) {
        let byID = Dictionary(layout.nodes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for edge in layout.edges {
            guard let from = byID[edge.from], let to = byID[edge.to] else { continue }
            let side = Double(edge.side)
            let startX = from.x + side * from.width / 2
            let endX = to.x - side * to.width / 2
            let midX = (startX + endX) / 2
            var path = Path()
            path.move(to: CGPoint(x: startX, y: from.y))
            path.addCurve(to: CGPoint(x: endX, y: to.y), control1: CGPoint(x: midX, y: from.y), control2: CGPoint(x: midX, y: to.y))
            context.stroke(path, with: .color(Self.color(edge.color)), lineWidth: 2)
        }
    }

    func draw(_ node: MindMap.Placed, in context: inout GraphicsContext) {
        let rect = Self.frame(node)
        let root = node.depth == 0
        let shape = Path(roundedRect: rect, cornerRadius: root ? 14 : 10)
        let branch = node.color.isEmpty ? accentColor : Self.color(node.color)
        let target = dropTargetID == node.id
        let selected = selectedIDs.contains(node.id)
        if root {
            context.fill(shape, with: .color(branch))
            if target { context.stroke(shape, with: .color(textColor), lineWidth: 3) }
        } else if selected {
            context.fill(shape, with: .color(backgroundColor))
            context.fill(shape, with: .color(accentColor.opacity(target ? 0.34 : 0.26)))
            context.stroke(shape, with: .color(accentColor), lineWidth: target ? 3 : 2.5)
        } else {
            context.fill(shape, with: .color(backgroundColor))
            context.fill(shape, with: .color(branch.opacity(target ? 0.24 : 0.12)))
            context.stroke(shape, with: .color(target ? accentColor : branch), lineWidth: target ? 3 : 2)
        }
        if selected {
            let ring = Path(roundedRect: rect.insetBy(dx: -3, dy: -3), cornerRadius: root ? 17 : 13)
            context.stroke(ring, with: .color(accentColor.opacity(0.6)), lineWidth: 2.5)
        }
        if drawsTitle(node) { drawTitle(node, color: root ? backgroundColor : textColor, in: context) }
        guard Self.foldable(node) else { return }
        let center = Self.badgeCenter(node)
        let r = Self.badgeRadius
        let circle = Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
        if node.collapsed {
            context.fill(circle, with: .color(branch))
            context.draw(Text("\(node.hidden)").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.white), at: center)
        } else {
            context.fill(circle, with: .color(backgroundColor))
            context.stroke(circle, with: .color(branch), lineWidth: 2)
            context.draw(Text("−").font(.system(size: 11, weight: .bold)).foregroundStyle(textColor), at: center)
        }
    }

    /// A node's text, line by line about its center, on the lines the layout gave it room for. A line too wide for the node
    /// is drawn narrower, so no text is left out.
    private func drawTitle(_ node: MindMap.Placed, color: Color, in context: GraphicsContext) {
        let root = node.depth == 0
        let lines = MindMap.titleLines(node.title)
        let room = CGFloat(node.width) - Self.titleInset * 2
        let unbounded = CGSize(width: CGFloat(10_000), height: CGFloat(1_000))
        for (row, line) in lines.enumerated() where !line.isEmpty {
            let text = context.resolve(Text(Self.titleText(line, root: root)).foregroundStyle(color))
            let width = text.measure(in: unbounded).width
            guard width > 0 else { continue }
            let offset = (CGFloat(row) - CGFloat(lines.count - 1) / 2) * Self.lineHeight(root: root)
            var place = context
            place.translateBy(x: CGFloat(node.x), y: CGFloat(node.y) + offset)
            if width > room { place.scaleBy(x: room / width, y: 1) }
            place.draw(text, at: .zero, anchor: .center)
        }
    }

    static func foldable(_ node: MindMap.Placed) -> Bool { node.id != MindMap.rootID && node.children > 0 }

    static func frame(_ node: MindMap.Placed) -> CGRect {
        CGRect(x: node.x - node.width / 2, y: node.y - node.height / 2, width: node.width, height: node.height)
    }

    static func badgeCenter(_ node: MindMap.Placed) -> CGPoint {
        let side: Double = node.side < 0 ? -1 : 1
        return CGPoint(x: node.x + side * node.width / 2, y: node.y)
    }

    static func color(_ hex: String) -> Color {
        let digits = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var value: UInt64 = 0
        Scanner(string: digits).scanHexInt64(&value)
        return Color(.sRGB, red: Double((value >> 16) & 255) / 255, green: Double((value >> 8) & 255) / 255, blue: Double(value & 255) / 255)
    }
}

/// PNG and PDF files of a whole map: every visible node, connector, and fold badge, whatever the board is zoomed to.
enum MindMapExport {
    enum Format: String, CaseIterable, Identifiable {
        case png, pdf

        var id: String { rawValue }
        var title: String { self == .png ? "PNG Image" : "PDF Document" }
        var fileExtension: String { rawValue }
        var contentType: UTType { self == .png ? .png : .pdf }
    }

    /// Space around the tree, wide enough that a fold badge on the outermost node is not cut off.
    static let margin: CGFloat = 40
    static let pngScale: CGFloat = 2
    /// The longest PNG side in pixels, so a very large map still fits in memory.
    static let maxPixels: CGFloat = 8192

    /// The tree's area in layout points, with its connections and the margin on every side.
    static func canvasRect(_ layout: MindMap.Layout, links: [MindMap.LinkPath] = []) -> CGRect {
        let b = MindMap.bounds(layout, with: links)
        guard b.minX.isFinite, b.minY.isFinite, b.maxX.isFinite, b.maxY.isFinite else {
            return CGRect(x: -margin, y: -margin, width: margin * 2, height: margin * 2)
        }
        return CGRect(x: b.minX, y: b.minY, width: b.maxX - b.minX, height: b.maxY - b.minY).insetBy(dx: -margin, dy: -margin).integral
    }

    /// Twice the layout size for a sharp image, less when that would pass `maxPixels`.
    static func pngScale(for rect: CGRect) -> CGFloat {
        let longest = max(rect.width, rect.height, 1)
        return min(pngScale, maxPixels / longest)
    }

    static func fileName(_ mapName: String, _ format: Format) -> String {
        let base = mapName.replacingOccurrences(of: #"[/:\\?*"<>|\r\n]"#, with: "-", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(base.isEmpty ? MindMap.defaultMapName : base).\(format.fileExtension)"
    }

    @MainActor
    static func data(_ format: Format, layout: MindMap.Layout, links: [MindMap.LinkPath] = [], colors: MindMapColors) -> Data? {
        switch format {
        case .png: pngData(layout, links: links, colors: colors)
        case .pdf: pdfData(layout, links: links, colors: colors)
        }
    }

    @MainActor
    static func pngData(_ layout: MindMap.Layout, links: [MindMap.LinkPath] = [], colors: MindMapColors) -> Data? {
        let rect = canvasRect(layout, links: links)
        let renderer = ImageRenderer(content: MindMapExportCanvas(layout: layout, links: links, colors: colors, rect: rect))
        renderer.scale = pngScale(for: rect)
        renderer.isOpaque = true
        guard let image = renderer.cgImage else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }

    /// One page the size of the map, drawn as vectors so text stays sharp at any zoom.
    @MainActor
    static func pdfData(_ layout: MindMap.Layout, links: [MindMap.LinkPath] = [], colors: MindMapColors) -> Data? {
        let rect = canvasRect(layout, links: links)
        let renderer = ImageRenderer(content: MindMapExportCanvas(layout: layout, links: links, colors: colors, rect: rect))
        let output = NSMutableData()
        var wrote = false
        renderer.render { size, draw in
            var box = CGRect(origin: .zero, size: size)
            guard let consumer = CGDataConsumer(data: output as CFMutableData),
                  let pdf = CGContext(consumer: consumer, mediaBox: &box, nil) else { return }
            pdf.beginPDFPage(nil)
            draw(pdf)
            pdf.endPDFPage()
            pdf.closePDF()
            wrote = true
        }
        return wrote && output.length > 0 ? output as Data : nil
    }
}

/// The whole map on its theme background, sized to `rect`, for `ImageRenderer`.
private struct MindMapExportCanvas: View {
    let layout: MindMap.Layout
    let links: [MindMap.LinkPath]
    let colors: MindMapColors
    let rect: CGRect

    var body: some View {
        Canvas { context, size in
            let painter = MindMapPainter(colors: colors, links: links)
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(painter.backgroundColor))
            context.translateBy(x: -rect.minX, y: -rect.minY)
            painter.draw(layout, in: &context)
        }
        .frame(width: rect.width, height: rect.height)
    }
}
