import SwiftUI
import SceneKit
import Vision
import ImageIO
import CoreImage
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#else
import UIKit
#endif

enum Lightr {
    static let trim = CGSize(width: 792, height: 813)
    static let bleed: CGFloat = 37.5
    static let seam: CGFloat = 37.5
    static let letter = CGSize(width: 612, height: 792)

    enum Vinyl: String, Codable, CaseIterable, Identifiable {
        case white, clear
        var id: String { rawValue }
        var title: String { rawValue.capitalized + " Vinyl" }
    }

    enum Shell: String, Codable, CaseIterable, Identifiable {
        case red, blue, yellow, black, white, pink, forestGreen
        var id: String { rawValue }
        var title: String { self == .forestGreen ? "Forest Green" : rawValue.capitalized }
        var color: Color {
            switch self {
            case .red: Color(red: 0.827, green: 0.129, blue: 0.208)
            case .blue: Color(red: 0.129, green: 0.318, blue: 0.655)
            case .yellow: Color(red: 0.961, green: 0.796, blue: 0.224)
            case .black: Color(red: 0.137, green: 0.145, blue: 0.165)
            case .white: Color(red: 0.941, green: 0.937, blue: 0.918)
            case .pink: Color(red: 0.925, green: 0.459, blue: 0.659)
            case .forestGreen: Color(red: 0.141, green: 0.380, blue: 0.271)
            }
        }
    }

    struct Ink: Codable, Equatable {
        var red = 1.0, green = 1.0, blue = 1.0, alpha = 1.0
    }

    struct Outline: Codable, Equatable {
        var enabled = false
        var color = Ink()
        var radius = 12.0
    }

    struct Layer: Codable, Identifiable, Equatable {
        var id = UUID()
        var name: String
        var sourcePNG: Data
        var maskPNG: Data?
        var center = CGPoint(x: 396, y: 406.5)
        var size: CGSize
        var scale = 1.0
        var angle = 0.0
        var outline = Outline()
    }

    struct Design: Codable, Equatable {
        var vinyl = Vinyl.white
        var bodyColor = Shell.red
        var layers: [Layer] = []
    }

    struct Archive: Codable {
        var version = 1
        var design: Design
    }

    static func isRoot(_ folder: String) -> Bool {
        folder.range(of: #"^Lightr(?: \d+)?$"#, options: .regularExpression) != nil
    }

    static func isTree(_ folder: String) -> Bool {
        guard let top = folder.split(separator: "/").first else { return false }
        return isRoot(String(top))
    }

    static func body(title: String, design: Design) -> String {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let archive = Archive(design: design)
        let json = (try? JSONEncoder().encode(archive)).flatMap { String(data: $0, encoding: .utf8) } ?? #"{"version":1,"design":{"vinyl":"white","bodyColor":"red","layers":[]}}"#
        return "# \(name.isEmpty ? "Untitled wrap" : name)\n\n<!-- dear-lightr \(json) -->\n"
    }

    static func read(title: String, body: String) -> (String, Design) {
        let name = title == "Untitled" ? "Untitled wrap" : title
        guard let line = body.split(separator: "\n").first(where: { $0.hasPrefix("<!-- dear-lightr ") && $0.hasSuffix(" -->") }) else {
            return (name, Design())
        }
        let json = line.dropFirst("<!-- dear-lightr ".count).dropLast(4)
        guard let data = String(json).data(using: .utf8), let archive = try? JSONDecoder().decode(Archive.self, from: data), archive.version == 1 else {
            return (name, Design())
        }
        return (name, archive.design)
    }
}

struct LightrBoard: View {
    @Environment(NoteStore.self) private var store
    @Environment(\.dearTheme) private var theme
    @Environment(\.dearChrome) private var chrome
    @Environment(\.horizontalSizeClass) private var sizeClass
    let folder: String
    @State private var selected: UUID?
    @State private var title = "Untitled wrap"
    @State private var design = Lightr.Design()
    @State private var layerID: UUID?
    @State private var sheet = false
    @State private var showBleed = true
    @State private var showSeam = true
    @State private var inspect: CGPoint?
    @State private var yaw = 0.42
    @State private var pitch = 0.14
    @State private var distance = 6.3
    @State private var message = ""
    @State private var loaded: UUID?

    private var notes: [Note] {
        store.ordered.filter { !$0.isTrashed && ($0.folder == folder || $0.folder.hasPrefix(folder + "/")) }
    }

    private var compact: Bool { sizeClass == .compact }

    var body: some View {
        Group {
            if compact {
                ScrollView {
                    studioColumn
                        .padding(12)
                }
            } else {
                studioColumn
                    .padding(12)
            }
        }
        .foregroundStyle(theme.textColor)
        .dearSectionBackground(theme.backgroundColor, pane: .editor)
        #if os(macOS)
        .onPasteCommand(of: [.image, .png, .jpeg, .tiff]) { _ in paste() }
        .background(LightrPasteCatcher(onPaste: paste))
        #endif
        .onAppear(perform: load)
        .onChange(of: selected) { _, _ in load() }
    }

    private var studioColumn: some View {
        VStack(alignment: .leading, spacing: 10) {
            topBar
            if !message.isEmpty { Text(message).foregroundStyle(.red).font(.caption) }
            if sheet {
                LightrSheet(design: design, notes: notes, store: store)
            } else {
                studio
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var topBar: some View {
        VStack(alignment: .trailing, spacing: 8) {
            wrapTabs
            toolbar
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var wrapTabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(notes) { note in
                    wrapTab(note)
                }
                Button("New wrap") { create() }
                    .designCommitment()
                    .padding(.leading, 6)
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .accessibilityLabel("Wraps")
    }

    private func wrapTab(_ note: Note) -> some View {
        let name = Lightr.read(title: note.title, body: store.currentBody(note.id)).0
        let active = selected == note.id
        let tab = UnevenRoundedRectangle(topLeadingRadius: chrome.geometry.row, topTrailingRadius: chrome.geometry.row, style: .continuous)
        return HStack(spacing: 2) {
            Button(name) { selected = note.id }
                .buttonStyle(.plain)
                .fontWeight(active ? .semibold : .regular)
                .lineLimit(1)
            Button {
                store.trash(note.id)
                if selected == note.id { selected = nil }
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Delete wrap \(name)")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(active ? theme.backgroundColor : theme.textColor.opacity(0.06), in: tab)
        .overlay(tab.strokeBorder(theme.textColor.opacity(0.18), lineWidth: chrome.ruleWidth))
        .designTab(active: active)
    }

    private var toolbar: some View {
        let layout = compact && chrome.flat ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        return layout {
            TextField("Wrap name", text: $title).designField().frame(maxWidth: 180)
                .onSubmit(save)
            Picker("Workspace", selection: $sheet) {
                Text("Wrap Studio").tag(false)
                Text("Print Sheet").tag(true)
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 240)
            HStack {
                Button("Paste Image") { paste() }.designAlternative()
                Button("Save") { save() }.designCommitment()
            }
        }
    }

    private var studio: some View {
        Group {
            if compact {
                VStack(spacing: 10) {
                    canvasPane.frame(minHeight: 320)
                    previewPane.frame(minHeight: 320)
                    LightrInspector(design: $design, layerID: $layerID, message: $message, onCommit: save)
                }
            } else {
                HStack(alignment: .top, spacing: 10) {
                    canvasPane
                    previewPane
                    LightrInspector(design: $design, layerID: $layerID, message: $message, onCommit: save)
                        .frame(width: 240)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var canvasPane: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Flat Wrap").font(.headline)
                Spacer()
                Toggle("Bleed", isOn: $showBleed)
                Toggle("Back Seam", isOn: $showSeam)
            }
            .padding(12)
            Divider()
            LightrCanvas(design: $design, layerID: $layerID, showBleed: showBleed, showSeam: showSeam, inspect: inspect, onCommit: save)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            HStack {
                Text("2.64 × 2.71 in · 792 × 813 px · 300 DPI")
                Spacer()
                if let inspect {
                    Text("X \(Int(inspect.x.rounded()))  Y \(Int(inspect.y.rounded())) px").monospacedDigit()
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(10)
        }
        .background {
            if chrome.flat { Color.clear.designTile() }
            else { RoundedRectangle(cornerRadius: 18, style: .continuous).fill(theme.backgroundColor) }
        }
    }

    private var previewPane: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Lighter Studio").font(.headline)
                Spacer()
                Text("Drag to orbit · Scroll to zoom").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Button("Reset View") {
                    yaw = 0.42; pitch = 0.14; distance = 6.3; inspect = nil
                }
            }
            .padding(12)
            Divider()
            LightrPreview(design: design, yaw: $yaw, pitch: $pitch, distance: $distance, inspect: $inspect)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            HStack {
                Button("Front") { yaw = 0; pitch = 0 }
                Button("Left") { yaw = -.pi / 2; pitch = 0 }
                Button("Right") { yaw = .pi / 2; pitch = 0 }
                Button("Back Seam") { yaw = .pi; pitch = 0 }
            }
            .padding(8)
        }
        .background {
            if chrome.flat { Color.clear.designTile() }
            else { RoundedRectangle(cornerRadius: 18, style: .continuous).fill(theme.backgroundColor) }
        }
    }

    private func load() {
        let id = selected ?? notes.first?.id
        selected = id
        guard let id, loaded != id, let note = store.note(id) else { return }
        let read = Lightr.read(title: note.title, body: store.currentBody(id))
        loaded = id
        title = read.0
        design = read.1
        layerID = design.layers.last?.id
    }

    private func save() {
        guard let selected else { return }
        store.replaceBody(selected, with: Lightr.body(title: title, design: design))
    }

    private func create() {
        let body = Lightr.body(title: "Untitled wrap", design: Lightr.Design())
        guard let id = store.createNamed(in: folder, body: body, name: "Untitled wrap") else { return }
        loaded = nil
        selected = id
    }

    private func paste() {
        guard let data = clipboardImage() else {
            message = "Copy an image, then paste it into the studio."
            return
        }
        add(data, name: "Pasted Image")
    }

    private func add(_ data: Data, name: String) {
        guard let image = platformImage(data) else { message = "The image could not be decoded."; return }
        let size = CGSize(width: image.width, height: image.height)
        let scale = min(1, min(Lightr.trim.width / size.width, Lightr.trim.height / size.height) * 0.62)
        let layer = Lightr.Layer(name: name, sourcePNG: data, size: size, scale: scale)
        design.layers.append(layer)
        layerID = layer.id
        message = ""
        save()
    }
}

private struct LightrCanvas: View {
    @Binding var design: Lightr.Design
    @Binding var layerID: UUID?
    var showBleed: Bool
    var showSeam: Bool
    var inspect: CGPoint?
    var onCommit: () -> Void
    @State private var drag: CanvasDrag?

    private struct CanvasDrag {
        var id: UUID
        var mode: Mode
        var start: CGPoint
        var layer: Lightr.Layer
        enum Mode { case move, scale, rotate }
    }

    var body: some View {
        GeometryReader { geo in
            let area = showBleed
                ? CGRect(x: -Lightr.bleed, y: -Lightr.bleed, width: Lightr.trim.width + Lightr.bleed * 2, height: Lightr.trim.height + Lightr.bleed * 2)
                : CGRect(origin: .zero, size: Lightr.trim)
            let zoom = min((geo.size.width - 48) / area.width, (geo.size.height - 48) / area.height)
            Canvas { context, size in
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(white: 0.93)))
                context.translateBy(x: size.width / 2, y: size.height / 2)
                context.scaleBy(x: zoom, y: zoom)
                context.translateBy(x: -(area.midX), y: -(area.midY))
                context.fill(Path(area), with: .color(.white))
                drawWrap(design, simulate: true, in: &context)
                if showBleed {
                    context.stroke(Path(CGRect(origin: .zero, size: Lightr.trim)), with: .color(.black), style: StrokeStyle(lineWidth: 1 / zoom, dash: [5 / zoom, 4 / zoom]))
                }
                if showSeam {
                    let seam = CGRect(x: Lightr.trim.width - Lightr.seam, y: 0, width: Lightr.seam, height: Lightr.trim.height)
                    context.fill(Path(seam), with: .color(.orange.opacity(0.26)))
                }
                if let layerID, let layer = design.layers.first(where: { $0.id == layerID }) {
                    let corners = layerCorners(layer)
                    var outline = Path()
                    outline.addLines(corners)
                    outline.closeSubpath()
                    context.stroke(outline, with: .color(.blue), lineWidth: 1.5 / zoom)
                    for point in corners {
                        context.fill(Path(ellipseIn: CGRect(x: point.x - 4.5 / zoom, y: point.y - 4.5 / zoom, width: 9 / zoom, height: 9 / zoom)), with: .color(.blue))
                    }
                }
                if let inspect {
                    var cross = Path()
                    cross.move(to: CGPoint(x: inspect.x - 10, y: inspect.y))
                    cross.addLine(to: CGPoint(x: inspect.x + 10, y: inspect.y))
                    cross.move(to: CGPoint(x: inspect.x, y: inspect.y - 10))
                    cross.addLine(to: CGPoint(x: inspect.x, y: inspect.y + 10))
                    context.stroke(cross, with: .color(.black), lineWidth: 2 / zoom)
                }
            }
            .gesture(DragGesture().onChanged { value in
                let point = canvasPoint(value.location, in: geo.size, zoom: zoom, area: area)
                if drag == nil {
                    if let layerID, let layer = design.layers.first(where: { $0.id == layerID }),
                       layerCorners(layer).contains(where: { hypot($0.x - point.x, $0.y - point.y) < 12 / zoom }) {
                        drag = CanvasDrag(id: layer.id, mode: .scale, start: point, layer: layer)
                    } else if let hit = design.layers.reversed().first(where: { contains($0, point) }) {
                        layerID = hit.id
                        drag = CanvasDrag(id: hit.id, mode: .move, start: point, layer: hit)
                    } else {
                        layerID = nil
                    }
                }
                guard var current = drag, let index = design.layers.firstIndex(where: { $0.id == current.id }) else { return }
                if current.mode == .move {
                    design.layers[index].center.x = current.layer.center.x + point.x - current.start.x
                    design.layers[index].center.y = current.layer.center.y + point.y - current.start.y
                } else if current.mode == .scale {
                    let before = max(hypot(current.start.x - current.layer.center.x, current.start.y - current.layer.center.y), 1)
                    let after = hypot(point.x - current.layer.center.x, point.y - current.layer.center.y)
                    design.layers[index].scale = min(20, max(0.03, current.layer.scale * after / before))
                }
            }.onEnded { _ in
                drag = nil
                onCommit()
            })
        }
        .accessibilityLabel("Wrap artboard")
    }

    private func canvasPoint(_ location: CGPoint, in size: CGSize, zoom: CGFloat, area: CGRect) -> CGPoint {
        CGPoint(x: (location.x - size.width / 2) / zoom + area.midX, y: (location.y - size.height / 2) / zoom + area.midY)
    }

    private func contains(_ layer: Lightr.Layer, _ point: CGPoint) -> Bool {
        let dx = point.x - layer.center.x
        let dy = point.y - layer.center.y
        let cosA = cos(-layer.angle), sinA = sin(-layer.angle)
        let lx = dx * cosA - dy * sinA
        let ly = dx * sinA + dy * cosA
        return abs(lx) <= layer.size.width * layer.scale / 2 && abs(ly) <= layer.size.height * layer.scale / 2
    }
}

private struct LightrPreview: View {
    let design: Lightr.Design
    @Binding var yaw: Double
    @Binding var pitch: Double
    @Binding var distance: Double
    @Binding var inspect: CGPoint?

    var body: some View {
        LightrScene(design: design, yaw: yaw, pitch: pitch, distance: distance, onOrbit: { dx, dy in
            yaw -= dx * 0.009
            pitch = max(-1.45, min(1.45, pitch + dy * 0.009))
        }, onZoom: { factor in
            distance = max(3, min(15, distance * factor))
        }, onInspect: { inspect = $0 })
        .background(Color(red: 0.095, green: 0.107, blue: 0.13))
        .accessibilityLabel("Interactive lighter preview")
    }
}

private struct LightrScene {
    let design: Lightr.Design
    let yaw: Double
    let pitch: Double
    let distance: Double
    var onOrbit: (Double, Double) -> Void
    var onZoom: (Double) -> Void
    var onInspect: (CGPoint?) -> Void

    func make() -> LightrSceneView {
        let view = LightrSceneView()
        view.installScene()
        return view
    }

    func update(_ view: LightrSceneView) {
        view.onOrbit = onOrbit
        view.onZoom = onZoom
        view.onInspect = onInspect
        view.positionCamera(yaw: yaw, pitch: pitch, distance: distance)
        view.updateTexture(design)
    }
}

final class LightrSceneView: SCNView {
    var onOrbit: ((Double, Double) -> Void)?
    var onZoom: ((Double) -> Void)?
    var onInspect: ((CGPoint?) -> Void)?
    private let cameraNode = SCNNode()
    private let vinyl = LighterMesh.material(color: platformGray(1), roughness: 0.25)
    private let plastic = LighterMesh.material(color: platformPaint(Lightr.Shell.red), roughness: 0.41)
    private var wrapNode: SCNNode?
    private var lastDesign: Lightr.Design?
    #if os(macOS)
    private var lastPointer: CGPoint?
    private var pointerTravel: CGFloat = 0
    #endif

    func installScene() {
        let scene = SCNScene()
        scene.background.contents = platformGray(0.1)
        let printSurface = SCNNode(geometry: LighterMesh.body(vinyl))
        wrapNode = printSurface
        scene.rootNode.addChildNode(printSurface)
        scene.rootNode.addChildNode(SCNNode(geometry: LighterMesh.caps(plastic)))
        LighterMesh.addHardware(to: scene.rootNode, plastic: plastic)
        cameraNode.camera = SCNCamera()
        cameraNode.camera?.fieldOfView = 39
        cameraNode.camera?.zNear = 0.02
        cameraNode.camera?.zFar = 40
        scene.rootNode.addChildNode(cameraNode)
        light(.ambient, intensity: 400, at: v3(0, 0, 0), in: scene)
        light(.directional, intensity: 1100, at: v3(3, 5, 6), in: scene)
        light(.directional, intensity: 750, at: v3(-3, 4, -4), in: scene)
        light(.directional, intensity: 270, at: v3(-5, 0, 2), in: scene)
        self.scene = scene
        pointOfView = cameraNode
        allowsCameraControl = false
        antialiasingMode = .multisampling4X
        #if os(iOS)
        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        addGestureRecognizer(pan)
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
        addGestureRecognizer(pinch)
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        addGestureRecognizer(tap)
        #endif
    }

    func positionCamera(yaw: Double, pitch: Double, distance: Double) {
        let target = v3(0, 1.58, 0)
        let horizontal = distance * cos(pitch)
        cameraNode.position = v3(horizontal * sin(yaw), 1.58 + distance * sin(pitch), horizontal * cos(yaw))
        cameraNode.look(at: target, up: v3(0, 1, 0), localFront: v3(0, 0, -1))
        refresh()
    }

    func updateTexture(_ design: Lightr.Design) {
        guard lastDesign != design else { return }
        lastDesign = design
        plastic.diffuse.contents = platformPaint(design.bodyColor)
        vinyl.diffuse.contents = renderWrap(design, simulate: true)
        refresh()
    }

    private func refresh() {
        #if os(macOS)
        needsDisplay = true
        #else
        setNeedsDisplay()
        #endif
    }

    private func light(_ type: SCNLight.LightType, intensity: CGFloat, at position: SCNVector3, in scene: SCNScene) {
        let node = SCNNode()
        let lamp = SCNLight()
        lamp.type = type
        lamp.intensity = intensity
        node.light = lamp
        node.position = position
        scene.rootNode.addChildNode(node)
        if type != .ambient { node.look(at: v3(0, 1.5, 0)) }
    }

    private func inspect(at point: CGPoint) {
        let result = hitTest(point, options: [.searchMode: SCNHitTestSearchMode.closest.rawValue]).first
        if let result, result.node === wrapNode {
            let uv = result.textureCoordinates(withMappingChannel: 0)
            onInspect?(CGPoint(x: uv.x * Lightr.trim.width, y: uv.y * Lightr.trim.height))
        } else {
            onInspect?(nil)
        }
    }

    #if os(macOS)
    override func mouseDown(with event: NSEvent) {
        lastPointer = convert(event.locationInWindow, from: nil)
        pointerTravel = 0
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let lastPointer else { return }
        let dx = point.x - lastPointer.x
        let dy = point.y - lastPointer.y
        pointerTravel += hypot(dx, dy)
        if pointerTravel > 3 { onOrbit?(Double(dx), Double(-dy)) }
        self.lastPointer = point
    }

    override func mouseUp(with event: NSEvent) {
        defer { lastPointer = nil }
        guard lastPointer != nil, pointerTravel <= 3 else { return }
        inspect(at: convert(event.locationInWindow, from: nil))
    }

    override func scrollWheel(with event: NSEvent) {
        onZoom?(exp(-max(-55, min(55, event.scrollingDeltaY)) * 0.012))
    }
    #else
    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        let delta = gesture.translation(in: self)
        gesture.setTranslation(.zero, in: self)
        onOrbit?(Double(delta.x), Double(-delta.y))
    }

    @objc private func handlePinch(_ gesture: UIPinchGestureRecognizer) {
        onZoom?(Double(1 / max(gesture.scale, 0.01)))
        gesture.scale = 1
    }

    @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
        inspect(at: gesture.location(in: self))
    }
    #endif
}

private enum LighterMesh {
    struct Sample {
        let x: Double
        let z: Double
        let normalX: Double
        let normalZ: Double
        let u: Double
    }

    static let radius = 0.33
    static let fillet = 0.058
    static let filletSteps = 6
    static let perimeter = Double(Lightr.trim.width / 300)
    static let halfStraight = (perimeter - 2 * .pi * radius) / 4
    static let height = Double(Lightr.trim.height / 300)

    static func profile(at y: Double) -> (shrink: Double, ny: Double, side: Double) {
        if y < fillet {
            let dy = fillet - y
            let horiz = sqrt(max(0, fillet * fillet - dy * dy))
            return (fillet - horiz, -dy / fillet, horiz / fillet)
        }
        if y > height - fillet {
            let dy = y - (height - fillet)
            let horiz = sqrt(max(0, fillet * fillet - dy * dy))
            return (fillet - horiz, dy / fillet, horiz / fillet)
        }
        return (0, 0, 1)
    }

    static func bodyHeights() -> [Double] {
        var ys: [Double] = []
        for i in 0...filletSteps { ys.append(fillet * Double(i) / Double(filletSteps)) }
        ys.append(height - fillet)
        for i in 1...filletSteps { ys.append(height - fillet + fillet * Double(i) / Double(filletSteps)) }
        return ys
    }

    static func perimeterSamples(arcSteps: Int = 32) -> [Sample] {
        let steps = max(2, arcSteps)
        var points: [Sample] = []
        func add(_ x: Double, _ z: Double, _ nx: Double, _ nz: Double, _ distance: Double) {
            points.append(Sample(x: x, z: z, normalX: nx, normalZ: nz, u: distance / perimeter))
        }
        let s = halfStraight
        let r = radius
        let arc = Double.pi * r
        add(0, -r, 0, -1, 0)
        for i in 0...steps {
            let fraction = Double(i) / Double(steps)
            let theta = fraction * .pi
            add(-s - r * sin(theta), -r * cos(theta), -sin(theta), -cos(theta), s + arc * fraction)
        }
        for i in 0...steps {
            let fraction = Double(i) / Double(steps)
            let theta = fraction * .pi
            add(s + r * sin(theta), r * cos(theta), sin(theta), cos(theta), 3 * s + arc * (1 + fraction))
        }
        add(0, -r, 0, -1, perimeter)
        return points
    }

    static func body(_ material: SCNMaterial) -> SCNGeometry {
        let ring = perimeterSamples()
        let heights = bodyHeights()
        var vertices: [SCNVector3] = []
        var normals: [SCNVector3] = []
        var uv: [CGPoint] = []
        var indices: [UInt16] = []
        for y in heights {
            let profile = profile(at: y)
            for sample in ring {
                vertices.append(v3(sample.x - sample.normalX * profile.shrink, y, sample.z - sample.normalZ * profile.shrink))
                normals.append(v3(sample.normalX * profile.side, profile.ny, sample.normalZ * profile.side))
                uv.append(CGPoint(x: sample.u, y: 1 - y / height))
            }
        }
        for row in 0..<(heights.count - 1) {
            for i in 0..<(ring.count - 1) {
                let a = UInt16(row * ring.count + i)
                let b = a + UInt16(ring.count)
                indices += [a, a + 1, b, a + 1, b + 1, b]
            }
        }
        return geometry(vertices, normals, uv: uv, indices: indices, material: material)
    }

    static func caps(_ material: SCNMaterial) -> SCNGeometry {
        let ring = perimeterSamples()
        var vertices: [SCNVector3] = []
        var normals: [SCNVector3] = []
        var indices: [UInt16] = []
        for (y, up) in [(0.0, -1.0), (height, 1.0)] {
            let profile = profile(at: y)
            let center = UInt16(vertices.count)
            vertices.append(v3(0, y, 0))
            normals.append(v3(0, up, 0))
            for sample in ring {
                vertices.append(v3(sample.x - sample.normalX * profile.shrink, y, sample.z - sample.normalZ * profile.shrink))
                normals.append(v3(0, up, 0))
            }
            for i in 1..<ring.count {
                let a = center + UInt16(i)
                indices += up > 0 ? [center, a, a + 1] : [center, a + 1, a]
            }
        }
        return geometry(vertices, normals, indices: indices, material: material)
    }

    private static func geometry(_ vertices: [SCNVector3], _ normals: [SCNVector3],
                                 uv: [CGPoint] = [], indices: [UInt16], material: SCNMaterial) -> SCNGeometry {
        var sources = [SCNGeometrySource(vertices: vertices), SCNGeometrySource(normals: normals)]
        if !uv.isEmpty { sources.append(SCNGeometrySource(textureCoordinates: uv)) }
        let element = SCNGeometryElement(indices: indices, primitiveType: .triangles)
        let result = SCNGeometry(sources: sources, elements: [element])
        result.materials = [material]
        return result
    }

    static func material(color: Any, roughness: CGFloat, metal: CGFloat = 0) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .physicallyBased
        material.diffuse.contents = color
        material.roughness.contents = roughness
        material.metalness.contents = metal
        return material
    }

    static func addHardware(to root: SCNNode, plastic: SCNMaterial) {
        let steel = material(color: platformGray(0.72), roughness: 0.29, metal: 0.62)
        let wheelMetal = material(color: platformGray(0.34), roughness: 0.39, metal: 0.56)
        let dark = material(color: platformGray(0.09), roughness: 0.55)
        func add(_ geometry: SCNGeometry, _ material: SCNMaterial, at position: SCNVector3) -> SCNNode {
            geometry.materials = [material]
            let node = SCNNode(geometry: geometry)
            node.position = position
            root.addChildNode(node)
            return node
        }
        let top = height
        _ = add(SCNBox(width: 0.86, height: 0.085, length: 0.46, chamferRadius: 0.04), dark, at: v3(0, top + 0.034, 0))
        _ = add(SCNBox(width: 0.52, height: 0.44, length: 0.51, chamferRadius: 0.105), steel, at: v3(-0.174, top + 0.26, 0))
        for side in [-1.0, 1.0] {
            for step in 0..<3 {
                _ = add(SCNBox(width: 0.049, height: 0.12, length: 0.008, chamferRadius: 0.003),
                        dark, at: v3(-0.29 + Double(step) * 0.11, top + 0.30, side * 0.255))
            }
            _ = add(SCNBox(width: 0.22, height: 0.095, length: 0.105, chamferRadius: 0.025),
                    plastic, at: v3(0.20, top + 0.23, side * 0.13))
        }
        _ = add(SCNBox(width: 0.14, height: 0.11, length: 0.36, chamferRadius: 0.035), plastic, at: v3(0.35, top + 0.21, 0))
        let wheel = SCNCylinder(radius: 0.125, height: 0.205)
        wheel.radialSegmentCount = 40
        let axle = add(wheel, wheelMetal, at: v3(0.13, top + 0.41, 0))
        #if os(macOS)
        axle.eulerAngles.z = .pi / 2
        #else
        axle.eulerAngles.z = Float.pi / 2
        #endif
        for step in 0..<20 {
            let theta = Double(step) * 2 * .pi / 20
            let tooth = add(SCNBox(width: 0.202, height: 0.016, length: 0.025, chamferRadius: 0.002),
                            steel, at: v3(0.13, top + 0.41 + 0.125 * cos(theta), 0.125 * sin(theta)))
            #if os(macOS)
            tooth.eulerAngles.x = CGFloat(theta)
            #else
            tooth.eulerAngles.x = Float(theta)
            #endif
        }
    }
}

private struct LightrInspector: View {
    @Binding var design: Lightr.Design
    @Binding var layerID: UUID?
    @Binding var message: String
    var onCommit: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("Vinyl & Shell").font(.headline)
                Picker("Vinyl", selection: $design.vinyl) {
                    ForEach(Lightr.Vinyl.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .onChange(of: design.vinyl) { _, _ in onCommit() }
                Picker("Shell Color", selection: $design.bodyColor) {
                    ForEach(Lightr.Shell.allCases) { Text($0.title).tag($0) }
                }
                .onChange(of: design.bodyColor) { _, _ in onCommit() }
                Divider()
                Text("Layers").font(.headline)
                if design.layers.isEmpty {
                    Text("Copy an image, then paste it here to start.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                ForEach(design.layers.reversed()) { layer in
                    Button(layer.name) { layerID = layer.id }
                        .buttonStyle(.plain)
                        .fontWeight(layerID == layer.id ? .bold : .regular)
                }
                if let index = design.layers.firstIndex(where: { $0.id == layerID }) {
                    Slider(value: $design.layers[index].scale, in: 0.03...20) { Text("Scale") }
                    Slider(value: $design.layers[index].angle, in: -.pi * 2 ... .pi * 2) { Text("Rotation") }
                    Toggle("Die-Cut Outline", isOn: $design.layers[index].outline.enabled)
                    Button("Solid Color") { remove(index, subject: false) }
                    Button("Subject") { remove(index, subject: true) }
                    if design.layers[index].maskPNG != nil {
                        Button("Restore Background") { design.layers[index].maskPNG = nil; onCommit() }
                    }
                    Button("Duplicate") { duplicate(index) }
                    Button("Delete Layer", role: .destructive) {
                        design.layers.remove(at: index)
                        layerID = design.layers.last?.id
                        onCommit()
                    }
                    Button("Apply") { onCommit() }
                }
            }
            .padding(12)
        }
        .background(themeBackground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var themeBackground: Color { Color.primary.opacity(0.04) }

    private func duplicate(_ index: Int) {
        var copy = design.layers[index]
        copy.id = UUID()
        copy.name += " Copy"
        copy.center.x += 18
        copy.center.y += 18
        design.layers.insert(copy, at: index + 1)
        layerID = copy.id
        onCommit()
    }

    private func remove(_ index: Int, subject: Bool) {
        let source = design.layers[index].sourcePNG
        Task.detached {
            let mask = subject ? visionMask(source) : solidMask(source)
            await MainActor.run {
                if let mask { design.layers[index].maskPNG = mask; onCommit() }
                else { message = subject ? "Vision did not find a foreground subject." : "No removable solid background was found." }
            }
        }
    }
}

private struct LightrSheet: View {
    let design: Lightr.Design
    let notes: [Note]
    let store: NoteStore
    @State private var slots = Array(repeating: "active", count: 6)

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Text("US Letter · Full Bleed").font(.headline)
                sheetPreview
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityLabel("Six-slot Letter sheet preview")
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            VStack(alignment: .leading, spacing: 8) {
                Text("Sheet Slots").font(.headline)
                Text("Two columns × three rows, with ⅛ in bleed and printed cut guides.")
                    .font(.callout).foregroundStyle(.secondary)
                HStack {
                    Button("Fill with Active") { slots = Array(repeating: "active", count: 6) }
                    Button("Clear Slots") { slots = Array(repeating: "", count: 6) }
                }
                ForEach(0..<6, id: \.self) { index in
                    Picker("Slot \(index + 1)", selection: $slots[index]) {
                        Text("Empty").tag("")
                        Text("Active Wrap").tag("active")
                        ForEach(notes) { note in
                            Text(Lightr.read(title: note.title, body: store.currentBody(note.id)).0).tag(note.id.uuidString)
                        }
                    }
                }
                Text("Cut along the inner edge of the black outline. Print at 100% on US Letter.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(12)
            .frame(width: 280)
        }
    }

    private var sheetPreview: some View {
        Canvas { context, size in
            let scale = min(size.width / Lightr.letter.width, size.height / Lightr.letter.height)
            context.translateBy(x: (size.width - Lightr.letter.width * scale) / 2, y: (size.height - Lightr.letter.height * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            context.fill(Path(CGRect(origin: .zero, size: Lightr.letter)), with: .color(.white))
            for (index, slot) in sheetSlots().enumerated() {
                if let wrap = resolved(slots[index]) {
                    context.drawLayer { layer in
                        layer.clip(to: Path(slot.bleed))
                        layer.translateBy(x: slot.trim.minX, y: slot.trim.minY)
                        layer.scaleBy(x: slot.trim.width / Lightr.trim.width, y: slot.trim.height / Lightr.trim.height)
                        drawWrap(wrap, simulate: false, in: &layer)
                    }
                    context.stroke(Path(slot.trim), with: .color(.black), lineWidth: 0.7)
                } else {
                    context.stroke(Path(slot.bleed), with: .color(.gray), style: StrokeStyle(lineWidth: 0.6, dash: [4, 4]))
                }
            }
        }
        .background(Color(white: 0.86))
    }

    private func resolved(_ slot: String) -> Lightr.Design? {
        if slot.isEmpty { return nil }
        if slot == "active" { return design }
        guard let id = UUID(uuidString: slot), let note = notes.first(where: { $0.id == id }) else { return nil }
        return Lightr.read(title: note.title, body: store.currentBody(note.id)).1
    }
}

private struct SheetSlot {
    var bleed: CGRect
    var trim: CGRect
}

private func sheetSlots() -> [SheetSlot] {
    let unit = 72.0 / 300.0
    let width = (Lightr.trim.width + Lightr.bleed * 2) * unit
    let height = (Lightr.trim.height + Lightr.bleed * 2) * unit
    let inset = Lightr.bleed * unit
    let gutter = 18.0
    let totalWidth = 2 * width + gutter
    let totalHeight = 3 * height + 2 * gutter
    return (0..<6).map { index in
        let x = (Lightr.letter.width - totalWidth) / 2 + CGFloat(index % 2) * (width + gutter)
        let y = (Lightr.letter.height - totalHeight) / 2 + CGFloat(index / 2) * (height + gutter)
        let bleed = CGRect(x: x, y: y, width: width, height: height)
        return SheetSlot(bleed: bleed, trim: bleed.insetBy(dx: inset, dy: inset))
    }
}

#if os(macOS)
private struct LightrPasteCatcher: NSViewRepresentable {
    var onPaste: () -> Void

    func makeNSView(context: Context) -> LightrPasteView {
        let view = LightrPasteView()
        view.onPaste = onPaste
        return view
    }

    func updateNSView(_ view: LightrPasteView, context: Context) {
        view.onPaste = onPaste
        DispatchQueue.main.async {
            guard let window = view.window, !(window.firstResponder is NSTextView) else { return }
            window.makeFirstResponder(view)
        }
    }
}

private final class LightrPasteView: NSView {
    var onPaste: (() -> Void)?
    override var acceptsFirstResponder: Bool { true }
    @objc func paste(_ sender: Any?) { onPaste?() }
}

extension LightrScene: NSViewRepresentable {
    func makeNSView(context: Context) -> LightrSceneView { make() }
    func updateNSView(_ view: LightrSceneView, context: Context) { update(view) }
}
#else
extension LightrScene: UIViewRepresentable {
    func makeUIView(context: Context) -> LightrSceneView { make() }
    func updateUIView(_ view: LightrSceneView, context: Context) { update(view) }
}
#endif

private func layerCorners(_ layer: Lightr.Layer) -> [CGPoint] {
    let hw = layer.size.width * layer.scale / 2
    let hh = layer.size.height * layer.scale / 2
    return [CGPoint(x: -hw, y: -hh), CGPoint(x: hw, y: -hh), CGPoint(x: hw, y: hh), CGPoint(x: -hw, y: hh)].map { point in
        let cosA = cos(layer.angle), sinA = sin(layer.angle)
        return CGPoint(x: layer.center.x + point.x * cosA - point.y * sinA, y: layer.center.y + point.x * sinA + point.y * cosA)
    }
}

private func drawWrap(_ design: Lightr.Design, simulate: Bool, in context: inout GraphicsContext) {
    if design.vinyl == .white || simulate {
        let fill = design.vinyl == .white ? Color.white : design.bodyColor.color
        context.fill(Path(CGRect(x: -Lightr.bleed, y: -Lightr.bleed, width: Lightr.trim.width + Lightr.bleed * 2, height: Lightr.trim.height + Lightr.bleed * 2)), with: .color(fill))
    }
    for layer in design.layers {
        guard let image = maskedImage(layer) else { continue }
        let width = layer.size.width * layer.scale
        let height = layer.size.height * layer.scale
        context.drawLayer { layerContext in
            layerContext.translateBy(x: layer.center.x, y: layer.center.y)
            layerContext.rotate(by: .radians(layer.angle))
            layerContext.draw(Image(decorative: image, scale: 1), in: CGRect(x: -width / 2, y: -height / 2, width: width, height: height))
        }
    }
}

private func maskedImage(_ layer: Lightr.Layer) -> CGImage? {
    guard let image = platformImage(layer.sourcePNG) else { return nil }
    guard let maskData = layer.maskPNG, let mask = platformImage(maskData) else { return image }
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return image }
    ctx.clip(to: CGRect(x: 0, y: 0, width: image.width, height: image.height), mask: mask)
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    return ctx.makeImage()
}

private func platformImage(_ data: Data) -> CGImage? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(source, 0, nil)
}

private func pngData(_ data: Data) -> Data? {
    guard let image = platformImage(data) else { return nil }
    return pngData(from: image)
}

private func clipboardImage() -> Data? {
    #if os(macOS)
    let pasteboard = NSPasteboard.general
    if let png = pasteboard.data(forType: .png), png.count > 8 { return png }
    if let jpeg = pasteboard.data(forType: NSPasteboard.PasteboardType("public.jpeg")), jpeg.count > 8 {
        return pngData(jpeg) ?? jpeg
    }
    if let tiff = pasteboard.data(forType: .tiff), let rep = NSBitmapImageRep(data: tiff),
       let png = rep.representation(using: .png, properties: [:]), png.count > 8 {
        return png
    }
    guard let image = pasteboard.readObjects(forClasses: [NSImage.self], options: nil)?.first as? NSImage,
          let tiff = image.tiffRepresentation else { return nil }
    return pngData(tiff)
    #else
    if let png = UIPasteboard.general.data(forPasteboardType: UTType.png.identifier), png.count > 8 { return png }
    return UIPasteboard.general.image?.pngData()
    #endif
}

private func renderWrap(_ design: Lightr.Design, simulate: Bool) -> CGImage? {
    let width = 396, height = 406
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    if design.vinyl == .white || simulate {
        ctx.setFillColor(design.vinyl == .white ? CGColor(gray: 1, alpha: 1) : platformCG(design.bodyColor))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    }
    for layer in design.layers {
        guard let image = maskedImage(layer) else { continue }
        let w = layer.size.width * layer.scale * 0.5
        let h = layer.size.height * layer.scale * 0.5
        ctx.saveGState()
        ctx.translateBy(x: layer.center.x * 0.5, y: CGFloat(height) - layer.center.y * 0.5)
        ctx.rotate(by: -layer.angle)
        ctx.draw(image, in: CGRect(x: -w / 2, y: -h / 2, width: w, height: h))
        ctx.restoreGState()
    }
    return ctx.makeImage()
}

private func platformCG(_ shell: Lightr.Shell) -> CGColor {
    switch shell {
    case .red: CGColor(red: 0.827, green: 0.129, blue: 0.208, alpha: 1)
    case .blue: CGColor(red: 0.129, green: 0.318, blue: 0.655, alpha: 1)
    case .yellow: CGColor(red: 0.961, green: 0.796, blue: 0.224, alpha: 1)
    case .black: CGColor(red: 0.137, green: 0.145, blue: 0.165, alpha: 1)
    case .white: CGColor(red: 0.941, green: 0.937, blue: 0.918, alpha: 1)
    case .pink: CGColor(red: 0.925, green: 0.459, blue: 0.659, alpha: 1)
    case .forestGreen: CGColor(red: 0.141, green: 0.380, blue: 0.271, alpha: 1)
    }
}

private func platformPaint(_ shell: Lightr.Shell) -> Any {
    #if os(macOS)
    NSColor(cgColor: platformCG(shell)) ?? NSColor.red
    #else
    UIColor(cgColor: platformCG(shell))
    #endif
}

private func platformGray(_ white: CGFloat) -> Any {
    #if os(macOS)
    NSColor(white: white, alpha: 1)
    #else
    UIColor(white: white, alpha: 1)
    #endif
}

private func v3(_ x: Double, _ y: Double, _ z: Double) -> SCNVector3 {
    #if os(macOS)
    SCNVector3(x, y, z)
    #else
    SCNVector3(Float(x), Float(y), Float(z))
    #endif
}

private func visionMask(_ data: Data) -> Data? {
    guard let image = platformImage(data) else { return nil }
    let request = VNGenerateForegroundInstanceMaskRequest()
    let handler = VNImageRequestHandler(cgImage: image, orientation: .up)
    try? handler.perform([request])
    guard let result = request.results?.first, !result.allInstances.isEmpty,
          let buffer = try? result.generateScaledMaskForImage(forInstances: result.allInstances, from: handler) else { return nil }
    let ci = CIImage(cvPixelBuffer: buffer)
    guard let mask = CIContext().createCGImage(ci, from: ci.extent) else { return nil }
    return pngData(from: mask)
}

private func pngData(from image: CGImage) -> Data? {
    let output = NSMutableData()
    guard let dest = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil) else { return nil }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else { return nil }
    return output as Data
}

private func solidMask(_ data: Data) -> Data? {
    guard let image = platformImage(data) else { return nil }
    let width = image.width, height = image.height
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
          let raw = ctx.data else { return nil }
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    let pixels = raw.bindMemory(to: UInt8.self, capacity: width * height * 4)
    var edge: [Int] = []
    for x in 0..<width { edge.append(x); edge.append((height - 1) * width + x) }
    let opaque = edge.filter { pixels[$0 * 4 + 3] > 250 }
    guard !opaque.isEmpty else { return nil }
    func median(_ channel: Int) -> Int {
        let values = opaque.map { Int(pixels[$0 * 4 + channel]) }.sorted()
        return values[values.count / 2]
    }
    let target = [median(0), median(1), median(2)]
    var keep = [UInt8](repeating: 255, count: width * height)
    var queue: [Int] = []
    func visit(_ index: Int) {
        guard keep[index] != 0 else { return }
        let close = abs(Int(pixels[index * 4]) - target[0]) <= 20 && abs(Int(pixels[index * 4 + 1]) - target[1]) <= 20 && abs(Int(pixels[index * 4 + 2]) - target[2]) <= 20
        guard pixels[index * 4 + 3] < 8 || close else { return }
        keep[index] = 0
        queue.append(index)
    }
    edge.forEach(visit)
    var head = 0
    while head < queue.count {
        let index = queue[head]; head += 1
        let x = index % width
        if x > 0 { visit(index - 1) }
        if x + 1 < width { visit(index + 1) }
        if index >= width { visit(index - width) }
        if index + width < keep.count { visit(index + width) }
    }
    guard let provider = CGDataProvider(data: Data(keep) as CFData),
          let mask = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue), provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return nil }
    return pngData(from: mask)
}
