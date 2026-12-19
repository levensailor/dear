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
    let folder: String
    @State private var selected: UUID?
    @State private var title = "Untitled wrap"
    @State private var design = Lightr.Design()
    @State private var layerID: UUID?
    @State private var sheet = false
    @State private var yaw = 0.42
    @State private var message = ""
    @State private var loaded: UUID?

    private var notes: [Note] {
        store.ordered.filter { !$0.isTrashed && ($0.folder == folder || $0.folder.hasPrefix(folder + "/")) }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            designList.frame(width: 180)
            VStack(alignment: .leading, spacing: 8) {
                toolbar
                if !message.isEmpty { Text(message).foregroundStyle(.red).font(.caption) }
                if sheet { LightrSheet(design: design, notes: notes, store: store) }
                else { studio }
            }
        }
        .padding(12)
        .onAppear(perform: load)
        .onChange(of: selected) { _, _ in load() }
    }

    private var designList: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("LIGHTR").font(.caption.weight(.heavy))
                Spacer()
                Button("New wrap") { create() }
            }
            ForEach(notes) { note in
                Button(Lightr.read(title: note.title, body: store.currentBody(note.id)).0) { selected = note.id }
                    .buttonStyle(.plain)
                    .fontWeight(selected == note.id ? .bold : .regular)
            }
            if let selected {
                Button("Delete wrap", role: .destructive) { store.trash(selected); self.selected = nil }
            }
        }
    }

    private var toolbar: some View {
        HStack {
            TextField("Wrap name", text: $title).textFieldStyle(.roundedBorder).frame(maxWidth: 180)
                .onSubmit(save)
            Button(sheet ? "Wrap Studio" : "Print Sheet") { sheet.toggle() }
            Button("Paste Image") { paste() }
            Button("Save") { save() }
        }
    }

    private var studio: some View {
        HStack(alignment: .top, spacing: 12) {
            LightrCanvas(design: $design, layerID: $layerID, onCommit: save)
                .frame(minWidth: 280, minHeight: 360)
            LightrPreview(design: design, yaw: $yaw)
                .frame(minWidth: 220, minHeight: 320)
            LightrInspector(design: $design, layerID: $layerID, message: $message, onCommit: save)
                .frame(width: 220)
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
        #if os(macOS)
        guard let image = NSPasteboard.general.readObjects(forClasses: [NSImage.self], options: nil)?.first as? NSImage,
              let tiff = image.tiffRepresentation, let data = pngData(tiff) else {
            message = "Copy an image, then paste it into the studio."
            return
        }
        #else
        guard let image = UIPasteboard.general.image, let data = image.pngData() else {
            message = "Copy an image, then paste it into the studio."
            return
        }
        #endif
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
    var onCommit: () -> Void
    @State private var dragStart: CGPoint?

    var body: some View {
        GeometryReader { geo in
            let zoom = min((geo.size.width - 24) / (Lightr.trim.width + Lightr.bleed * 2), (geo.size.height - 24) / (Lightr.trim.height + Lightr.bleed * 2))
            Canvas { context, size in
                let origin = CGPoint(x: size.width / 2, y: size.height / 2)
                context.translateBy(x: origin.x, y: origin.y)
                context.scaleBy(x: zoom, y: zoom)
                context.fill(Path(CGRect(x: -Lightr.bleed, y: -Lightr.bleed, width: Lightr.trim.width + Lightr.bleed * 2, height: Lightr.trim.height + Lightr.bleed * 2)), with: .color(design.vinyl == .white ? .white : design.bodyColor.color))
                for layer in design.layers {
                    draw(layer, in: &context)
                }
                context.stroke(Path(CGRect(x: -Lightr.trim.width / 2, y: -Lightr.trim.height / 2, width: Lightr.trim.width, height: Lightr.trim.height)), with: .color(.black), style: StrokeStyle(lineWidth: 1 / zoom, dash: [5, 4]))
            }
            .gesture(DragGesture().onChanged { value in
                let point = canvasPoint(value.location, in: geo.size, zoom: zoom)
                if dragStart == nil {
                    dragStart = point
                    layerID = design.layers.reversed().first { contains($0, point) }?.id
                }
                guard let layerID, let index = design.layers.firstIndex(where: { $0.id == layerID }), let start = dragStart else { return }
                design.layers[index].center.x += point.x - start.x
                design.layers[index].center.y += point.y - start.y
                dragStart = point
            }.onEnded { _ in
                dragStart = nil
                onCommit()
            })
        }
        .background(Color(white: 0.93))
        .accessibilityLabel("Wrap artboard")
    }

    private func draw(_ layer: Lightr.Layer, in context: inout GraphicsContext) {
        guard let image = platformImage(layer.sourcePNG) else { return }
        let width = layer.size.width * layer.scale
        let height = layer.size.height * layer.scale
        context.drawLayer { layerContext in
            layerContext.translateBy(x: layer.center.x - Lightr.trim.width / 2, y: layer.center.y - Lightr.trim.height / 2)
            layerContext.rotate(by: .radians(layer.angle))
            layerContext.draw(Image(decorative: image, scale: 1), in: CGRect(x: -width / 2, y: -height / 2, width: width, height: height))
        }
    }

    private func canvasPoint(_ location: CGPoint, in size: CGSize, zoom: CGFloat) -> CGPoint {
        CGPoint(x: (location.x - size.width / 2) / zoom + Lightr.trim.width / 2, y: (location.y - size.height / 2) / zoom + Lightr.trim.height / 2)
    }

    private func contains(_ layer: Lightr.Layer, _ point: CGPoint) -> Bool {
        let dx = point.x - layer.center.x
        let dy = point.y - layer.center.y
        return abs(dx) <= layer.size.width * layer.scale / 2 && abs(dy) <= layer.size.height * layer.scale / 2
    }
}

private struct LightrPreview: View {
    let design: Lightr.Design
    @Binding var yaw: Double

    var body: some View {
        VStack {
            Text("Lighter Studio").font(.headline)
            LightrScene(design: design, yaw: yaw)
                .gesture(DragGesture().onChanged { yaw -= $0.translation.width * 0.002 })
            HStack {
                Button("Front") { yaw = 0 }
                Button("Left") { yaw = -.pi / 2 }
                Button("Right") { yaw = .pi / 2 }
                Button("Back Seam") { yaw = .pi }
                Button("Reset View") { yaw = 0.42 }
            }
        }
    }
}

private struct LightrScene {
    let design: Lightr.Design
    let yaw: Double

    func make() -> SCNView {
        let view = SCNView()
        let scene = SCNScene()
        scene.background.contents = platformColor(white: 0.1)
        let body = SCNNode(geometry: SCNBox(width: 1.1, height: 2.4, length: 0.55, chamferRadius: 0.22))
        body.name = "body"
        scene.rootNode.addChildNode(body)
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.position = SCNVector3(0, 0.2, 6.3)
        scene.rootNode.addChildNode(camera)
        view.scene = scene
        view.pointOfView = camera
        view.autoenablesDefaultLighting = true
        return view
    }

    func update(_ view: SCNView) {
        guard let body = view.scene?.rootNode.childNode(withName: "body", recursively: false) else { return }
        body.geometry?.firstMaterial?.diffuse.contents = renderWrap(design)
        #if os(macOS)
        body.eulerAngles.y = CGFloat(yaw)
        #else
        body.eulerAngles.y = Float(yaw)
        #endif
    }
}

private struct LightrInspector: View {
    @Binding var design: Lightr.Design
    @Binding var layerID: UUID?
    @Binding var message: String
    var onCommit: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Picker("Vinyl", selection: $design.vinyl) {
                    ForEach(Lightr.Vinyl.allCases) { Text($0.title).tag($0) }
                }
                .onChange(of: design.vinyl) { _, _ in onCommit() }
                Picker("Shell Color", selection: $design.bodyColor) {
                    ForEach(Lightr.Shell.allCases) { Text($0.title).tag($0) }
                }
                .onChange(of: design.bodyColor) { _, _ in onCommit() }
                ForEach(design.layers.reversed()) { layer in
                    Button(layer.name) { layerID = layer.id }.buttonStyle(.plain)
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
        }
    }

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
        VStack(alignment: .leading) {
            Text("US Letter · six wraps").font(.headline)
            HStack {
                Button("Fill with Active") { slots = Array(repeating: "active", count: 6) }
                Button("Clear Slots") { slots = Array(repeating: "", count: 6) }
            }
            ForEach(0..<6, id: \.self) { index in
                Picker("Slot \(index + 1)", selection: $slots[index]) {
                    Text("Empty").tag("")
                    Text("Active Wrap").tag("active")
                    ForEach(notes) { note in
                        Text(note.title).tag(note.id.uuidString)
                    }
                }
            }
            Text("Cut along the inner edge of the black outline. Print at 100% on US Letter.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

#if os(macOS)
extension LightrScene: NSViewRepresentable {
    func makeNSView(context: Context) -> SCNView { make() }
    func updateNSView(_ view: SCNView, context: Context) { update(view) }
}
#else
extension LightrScene: UIViewRepresentable {
    func makeUIView(context: Context) -> SCNView { make() }
    func updateUIView(_ view: SCNView, context: Context) { update(view) }
}
#endif

private func platformImage(_ data: Data) -> CGImage? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(source, 0, nil)
}

private func pngData(_ data: Data) -> Data? {
    guard let image = platformImage(data) else { return nil }
    let output = NSMutableData()
    guard let dest = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil) else { return nil }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else { return nil }
    return output as Data
}

private func renderWrap(_ design: Lightr.Design) -> CGImage? {
    let width = 396, height = 406
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    ctx.setFillColor(platformCG(design.bodyColor))
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    for layer in design.layers {
        guard let image = platformImage(layer.sourcePNG) else { continue }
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

private func platformColor(white: CGFloat) -> Any {
    #if os(macOS)
    NSColor(white: white, alpha: 1)
    #else
    UIColor(white: white, alpha: 1)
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
