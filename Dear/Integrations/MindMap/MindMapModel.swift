import CryptoKit
import Foundation

/// A mind map is one note that holds its name, plus one MindMapNode record per node. The web mirrors this file in
/// `web/src/mindmap/model.ts`; `shared/mindmap-fixtures.json` holds outputs both must produce exactly.
enum MindMap {
    static let boardMarker = "<!-- dear-mindmap "
    private static let markerEnd = " -->"
    static let defaultMapName = "Mind Map"
    static let newNodeTitle = "Idea"
    static let rootID = "root"
    static let trashRetention: Int64 = 30 * 24 * 60 * 60 * 1000
    static let starterResource = "mindmap-starter"
    private static let namespace = UUID(uuidString: "6D1F4A2B-8C3E-4B5A-9F60-7A8B9C0D1E2F")!

    struct Doc: Equatable, Sendable {
        var name: String
        var version: Int
    }

    /// One MindMapNode record. `parent` is empty for a main branch; `trashed` is 0 or the removal time in ms.
    struct Node: Equatable, Identifiable, Codable, Sendable {
        var id: String
        var board: String
        var parent: String
        var rank: String
        var title: String
        var collapsed: Bool
        var color: String
        var rev: Int
        var trashed: Int64
        var modified: Int64
    }

    enum Field: String, CaseIterable, Codable, Sendable {
        case placement, title, collapsed, color, trashed
    }

    struct Spec: Equatable, Codable, Sendable {
        var nodeHeight: Double, rootHeight: Double, charWidth: Double, rootCharWidth: Double, paddingX: Double
        var minWidth: Double, maxWidth: Double, rootMaxWidth: Double, levelGap: Double, siblingGap: Double
    }

    static let layout = Spec(nodeHeight: 34, rootHeight: 48, charWidth: 8, rootCharWidth: 10, paddingX: 28,
                             minWidth: 72, maxWidth: 240, rootMaxWidth: 280, levelGap: 56, siblingGap: 14)

    /// Main-branch colors, in branch order. A node's own `color` overrides it for that node and its subtree.
    static let palette = ["#E8590C", "#1C7ED6", "#2F9E44", "#AE3EC9", "#F08C00", "#0C8599", "#D6336C", "#5C7CFA"]

    // MARK: Map note

    private static func nameID(_ name: String) -> UUID {
        var data = withUnsafeBytes(of: namespace.uuid) { Data($0) }
        data.append(Data(name.utf8))
        var digest = Array(Insecure.SHA1.hash(data: data).prefix(16))
        digest[6] = (digest[6] & 0x0F) | 0x50
        digest[8] = (digest[8] & 0x3F) | 0x80
        return UUID(uuid: (digest[0], digest[1], digest[2], digest[3], digest[4], digest[5], digest[6], digest[7], digest[8], digest[9], digest[10], digest[11], digest[12], digest[13], digest[14], digest[15]))
    }

    /// The same CloudKit note id on every client for one map folder.
    static func noteID(folder: String) -> UUID {
        nameID("mindmap\u{0}\(folder.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())")
    }

    /// A starter node's id, fixed per map, so two clients seeding the same map write the same records.
    static func starterNodeID(board: String, key: String) -> String {
        nameID("mindmap-node\u{0}\(board.uppercased())\u{0}\(key)").uuidString
    }

    static func fresh(name: String) -> Doc {
        Doc(name: Kanban.clean(name).isEmpty ? defaultMapName : Kanban.clean(name), version: 1)
    }

    private static func isBlank(_ scalar: Unicode.Scalar) -> Bool { scalar.properties.isWhitespace || scalar.value == 0xFEFF }

    private static func heading(_ body: String) -> String {
        for line in body.unicodeScalars.split(separator: "\n", omittingEmptySubsequences: false) {
            guard line.first == "#" else { continue }
            var rest = line.dropFirst()
            if rest.last == "\r" { rest = rest.dropLast() }
            guard let first = rest.first, isBlank(first), rest.contains(where: { !isBlank($0) }) else { continue }
            let label = Kanban.clean(String(String.UnicodeScalarView(rest.drop(while: isBlank))))
            return label.isEmpty ? defaultMapName : label
        }
        return defaultMapName
    }

    static func parse(_ body: String) -> Doc? {
        guard let start = body.range(of: boardMarker),
              let end = body.range(of: markerEnd, range: start.upperBound..<body.endIndex),
              let data = String(body[start.upperBound..<end.lowerBound]).data(using: .utf8),
              let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        var version = 1
        if let number = raw["v"] as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() {
            let value = number.doubleValue
            if value.isFinite, value >= 1, value < 9e15 { version = Int(value.rounded(.down)) }
        }
        return Doc(name: heading(body), version: version)
    }

    /// The one canonical text for a map note, the same bytes on every client.
    static func body(_ doc: Doc) -> String {
        let name = Kanban.clean(doc.name)
        return "# \(name.isEmpty ? defaultMapName : name)\n\n\(boardMarker){\"v\":\(max(1, doc.version))}\(markerEnd)\n"
    }

    static func rename(_ body: String, to name: String) -> String? {
        let label = Kanban.clean(name)
        guard let doc = parse(body), !label.isEmpty, label != doc.name else { return nil }
        return Self.body(Doc(name: label, version: doc.version))
    }

    static func isMap(_ body: String) -> Bool { body.contains(boardMarker) && parse(body) != nil }

    /// A map note is a board, not a note, so the note collections leave it out. A substring check keeps lists fast.
    static func looksLikeMap(_ body: String) -> Bool { body.contains(boardMarker) }

    // MARK: Nodes

    static func cleanColor(_ value: String) -> String {
        let scalars = Array(value.unicodeScalars)
        guard scalars.count == 7, scalars[0] == "#", scalars.dropFirst().allSatisfy({ $0.isASCII && $0.properties.isASCIIHexDigit }) else { return "" }
        return value.uppercased()
    }

    static func newNode(board: String, parent: String, rank: String, title: String, now: Int64, id: String = Kanban.newID()) -> Node {
        let label = Kanban.clean(title)
        return Node(id: id, board: board.uppercased(), parent: parent, rank: rank, title: label.isEmpty ? newNodeTitle : label,
                    collapsed: false, color: "", rev: 1, trashed: 0, modified: now)
    }

    struct StarterEntry: Codable, Equatable, Sendable {
        var key: String
        var parent: String
        var title: String
    }

    private struct StarterFile: Decodable { var nodes: [StarterEntry] }

    static func starterEntries(bundle: Bundle = .main) -> [StarterEntry] {
        guard let url = bundle.url(forResource: starterResource, withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(StarterFile.self, from: data) else { return [] }
        return file.nodes
    }

    /// The sample branches a new map starts with. Ranks follow the starter order within each parent.
    static func seed(board: String, now: Int64, entries: [StarterEntry]) -> [Node] {
        var ids: [String: String] = [:]
        for entry in entries { ids[entry.key] = starterNodeID(board: board, key: entry.key) }
        var groups: [String: [StarterEntry]] = [:]
        for entry in entries { groups[entry.parent, default: []].append(entry) }
        var out: [Node] = []
        for entry in entries {
            let siblings = groups[entry.parent] ?? []
            let index = siblings.firstIndex(of: entry) ?? 0
            let keys = Kanban.ranks(siblings.count)
            let parent = entry.parent.isEmpty ? "" : (ids[entry.parent] ?? "")
            out.append(newNode(board: board, parent: parent, rank: keys[index], title: entry.title, now: now, id: ids[entry.key] ?? Kanban.newID()))
        }
        return out
    }

    static func toggled(_ node: Node, now: Int64) -> Node {
        var next = node
        next.collapsed.toggle()
        next.rev += 1
        next.modified = now
        return next
    }

    static func changedFields(_ before: Node?, _ after: Node) -> Set<Field> {
        guard let before else { return Set(Field.allCases) }
        var fields: Set<Field> = []
        if before.board != after.board || before.parent != after.parent || before.rank != after.rank { fields.insert(.placement) }
        if before.title != after.title { fields.insert(.title) }
        if before.collapsed != after.collapsed { fields.insert(.collapsed) }
        if before.color != after.color { fields.insert(.color) }
        if before.trashed != after.trashed { fields.insert(.trashed) }
        return fields
    }

    /// The server node with this device's unsent groups on top, so a fold here and a rename elsewhere both survive.
    static func merge(server: Node, local: Node?, dirty: Set<Field>) -> Node {
        guard let local, !dirty.isEmpty else { return server }
        var next = server
        next.rev = max(server.rev, local.rev)
        next.modified = max(server.modified, local.modified)
        if dirty.contains(.placement) { next.board = local.board; next.parent = local.parent; next.rank = local.rank }
        if dirty.contains(.title) { next.title = local.title }
        if dirty.contains(.collapsed) { next.collapsed = local.collapsed }
        if dirty.contains(.color) { next.color = local.color }
        if dirty.contains(.trashed) { next.trashed = local.trashed }
        return next
    }

    static func expired(_ nodes: some Sequence<Node>, now: Int64) -> [Node] {
        nodes.filter { $0.trashed > 0 && now - $0.trashed > trashRetention }
    }

    // MARK: Layout

    struct Placed: Equatable, Sendable {
        var id: String
        var title: String
        var parent: String
        var x: Double
        var y: Double
        var width: Double
        var height: Double
        var depth: Int
        var side: Int
        var branch: Int
        var color: String
        var collapsed: Bool
        var hidden: Int
        var children: Int
    }

    struct Edge: Equatable, Sendable {
        var from: String
        var to: String
        var color: String
        var side: Int
    }

    struct Bounds: Equatable, Sendable {
        var minX: Double, minY: Double, maxX: Double, maxY: Double
    }

    struct Layout: Equatable, Sendable {
        var nodes: [Placed]
        var edges: [Edge]
        var bounds: Bounds
    }

    /// Width from the title's code points, the same count `for…of` gives on the web.
    static func nodeWidth(_ title: String, root: Bool = false) -> Double {
        let s = layout
        let width = Double(title.unicodeScalars.count) * (root ? s.rootCharWidth : s.charWidth) + s.paddingX
        return min(max(width, s.minWidth), root ? s.rootMaxWidth : s.maxWidth)
    }

    /// Each live node's parent in the drawn tree. A node whose parent is missing or trashed becomes a main branch,
    /// and a cycle is broken at its lowest id, so a bad sync never hides a node.
    static func effectiveParents(_ nodes: [Node]) -> [String: String] {
        let live = nodes.filter { $0.trashed == 0 }
        let ids = Set(live.map(\.id))
        var parent: [String: String] = [:]
        for node in live {
            parent[node.id] = !node.parent.isEmpty && node.parent != node.id && ids.contains(node.parent) ? node.parent : ""
        }
        var reached: Set<String> = []
        func walk(_ start: String) {
            var queue = [start]
            while !queue.isEmpty {
                let id = queue.removeFirst()
                for (child, up) in parent where up == id && !reached.contains(child) {
                    reached.insert(child)
                    queue.append(child)
                }
            }
        }
        walk("")
        while true {
            let left = live.map(\.id).filter { !reached.contains($0) }
            guard let pick = left.min(by: Kanban.less) else { break }
            parent[pick] = ""
            reached.insert(pick)
            walk(pick)
        }
        return parent
    }

    static func layoutMap(title: String, nodes: [Node]) -> Layout {
        let s = layout
        let live = nodes.filter { $0.trashed == 0 }
        let parents = effectiveParents(live)
        var kids: [String: [Node]] = [:]
        for node in live { kids[parents[node.id] ?? "", default: []].append(node) }
        for key in kids.keys { kids[key]?.sort { Kanban.byRank(($0.rank, $0.id), ($1.rank, $1.id)) } }
        func childrenOf(_ id: String) -> [Node] { kids[id] ?? [] }
        func descendants(_ id: String) -> Int { childrenOf(id).reduce(0) { $0 + 1 + descendants($1.id) } }
        func open(_ node: Node) -> Bool { !node.collapsed || childrenOf(node.id).isEmpty }
        var extent: [String: Double] = [:]
        func measure(_ node: Node) -> Double {
            let shown = open(node) ? childrenOf(node.id) : []
            let block = shown.reduce(0.0) { $0 + measure($1) } + s.siblingGap * Double(max(0, shown.count - 1))
            let size = max(s.nodeHeight, block)
            extent[node.id] = size
            return size
        }
        let mains = childrenOf("")
        for node in mains { _ = measure(node) }
        let cleaned = Kanban.clean(title)
        let label = cleaned.isEmpty ? defaultMapName : cleaned
        let rootWidth = nodeWidth(label, root: true)
        var out = [Placed(id: rootID, title: label, parent: "", x: 0, y: 0, width: rootWidth, height: s.rootHeight, depth: 0, side: 0,
                          branch: -1, color: "", collapsed: false, hidden: 0, children: mains.count)]
        var edges: [Edge] = []
        func place(_ node: Node, parentID: String, parentX: Double, parentWidth: Double, y: Double, side: Int, depth: Int, branch: Int, inherited: String) {
            let width = nodeWidth(node.title)
            let x = parentX + Double(side) * (parentWidth / 2 + s.levelGap + width / 2)
            let own = cleanColor(node.color)
            let color = own.isEmpty ? inherited : own
            let all = childrenOf(node.id)
            let folded = !open(node)
            out.append(Placed(id: node.id, title: node.title, parent: parentID, x: x, y: y, width: width, height: s.nodeHeight, depth: depth,
                              side: side, branch: branch, color: color, collapsed: folded, hidden: folded ? descendants(node.id) : 0, children: all.count))
            edges.append(Edge(from: parentID, to: node.id, color: color, side: side))
            if folded { return }
            stack(all, parentID: node.id, parentX: x, parentWidth: width, centerY: y, side: side, depth: depth + 1, branch: branch, inherited: color)
        }
        func stack(_ list: [Node], parentID: String, parentX: Double, parentWidth: Double, centerY: Double, side: Int, depth: Int, branch: Int, inherited: String) {
            let total = list.reduce(0.0) { $0 + (extent[$1.id] ?? 0) } + s.siblingGap * Double(max(0, list.count - 1))
            var cursor = centerY - total / 2
            for node in list {
                let size = extent[node.id] ?? 0
                place(node, parentID: parentID, parentX: parentX, parentWidth: parentWidth, y: cursor + size / 2, side: side, depth: depth, branch: branch, inherited: inherited)
                cursor += size + s.siblingGap
            }
        }
        let rightCount = (mains.count + 1) / 2
        let sides: [([Node], Int, Int)] = [(Array(mains.prefix(rightCount)), 1, 0), (Array(mains.dropFirst(rightCount)), -1, rightCount)]
        for (list, side, offset) in sides {
            let total = list.reduce(0.0) { $0 + (extent[$1.id] ?? 0) } + s.siblingGap * Double(max(0, list.count - 1))
            var cursor = -total / 2
            for (index, node) in list.enumerated() {
                let size = extent[node.id] ?? 0
                let branch = offset + index
                place(node, parentID: rootID, parentX: 0, parentWidth: rootWidth, y: cursor + size / 2, side: side, depth: 1, branch: branch,
                      inherited: palette[branch % palette.count])
                cursor += size + s.siblingGap
            }
        }
        var bounds = Bounds(minX: .infinity, minY: .infinity, maxX: -.infinity, maxY: -.infinity)
        for node in out {
            bounds.minX = min(bounds.minX, node.x - node.width / 2)
            bounds.minY = min(bounds.minY, node.y - node.height / 2)
            bounds.maxX = max(bounds.maxX, node.x + node.width / 2)
            bounds.maxY = max(bounds.maxY, node.y + node.height / 2)
        }
        return Layout(nodes: out, edges: edges, bounds: bounds)
    }
}
