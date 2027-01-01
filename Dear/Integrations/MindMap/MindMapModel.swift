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

    /// `rank` orders the map among its integration's tabs and is empty for a map saved before tabs. `home` is the folder a
    /// closed map came from, so restoring it from the Trash brings its tab back; it is empty while the map is open. `label`
    /// is the name as the map's center shows it, when that has styles or line breaks the plain name cannot hold.
    struct Doc: Equatable, Sendable {
        var name: String
        var version: Int
        var rank: String = ""
        var home: String = ""
        var label: String = ""
    }

    /// One MindMapNode record. `title` is in the form `MindMapText.swift` reads, with line breaks and styles. `parent` is
    /// empty for a main branch; `trashed` is 0 or the removal time in ms.
    /// `dx` and `dy` move a node and its subtree away from its automatic slot; zero means automatic layout. A `floating`
    /// node with no parent is a main node of its own beside the map name, and its `dx` and `dy` are where it sits.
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
        var dx: Double = 0
        var dy: Double = 0
        var floating: Bool = false
    }

    enum Field: String, CaseIterable, Codable, Sendable {
        case placement, title, collapsed, color, trashed, position
    }

    /// A new main node sits this far below the map.
    static let mainNodeGap: Double = 48
    /// A drag this close to the edge of the view scrolls it, up to `edgeScrollSpeed` points a frame, as React Flow does.
    static let edgeScrollMargin: Double = 40
    static let edgeScrollSpeed: Double = 15
    /// Bringing a node into view leaves this much room around it, zooming out no further than `minZoom`.
    static let revealPadding: Double = 40
    static let minZoom: Double = 0.2

    struct Spec: Equatable, Codable, Sendable {
        var nodeHeight: Double, rootHeight: Double, lineHeight: Double, rootLineHeight: Double
        var charWidth: Double, rootCharWidth: Double, paddingX: Double
        var minWidth: Double, maxWidth: Double, rootMaxWidth: Double, levelGap: Double, siblingGap: Double
        var wrapAt: Int
    }

    /// A one-line node is `nodeHeight` tall and each more line adds `lineHeight`. The widest line holds `wrapAt` characters.
    static let layout = Spec(nodeHeight: 34, rootHeight: 48, lineHeight: 16, rootLineHeight: 20, charWidth: 8, rootCharWidth: 10, paddingX: 28,
                             minWidth: 72, maxWidth: 348, rootMaxWidth: 428, levelGap: 56, siblingGap: 14, wrapAt: wrapAt)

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

    /// The map name a label stands for: its text on one line.
    static func labelName(_ label: String) -> String { Kanban.clean(plainTitle(label)) }

    /// A label worth keeping beside `name`: one that reads as that name and has something the name cannot hold.
    private static func keptLabel(_ label: String, name: String) -> String {
        let shown = cleanTitle(label)
        return !shown.isEmpty && labelName(shown) == name && shown != plainSource(name) ? shown : ""
    }

    /// What the map's center shows, in the form a node title has.
    static func label(_ doc: Doc) -> String { doc.label.isEmpty ? plainSource(doc.name) : doc.label }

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
        let rank = (raw["rank"] as? String).flatMap { Kanban.validRank($0) ? $0 : nil } ?? ""
        let home = (raw["home"] as? String).map(Kanban.clean) ?? ""
        let name = heading(body)
        return Doc(name: name, version: version, rank: rank, home: home, label: keptLabel(raw["label"] as? String ?? "", name: name))
    }

    /// A JSON string that cannot end the marker: quotes, backslashes, and line breaks are escaped, and so is every `>`.
    private static func jsonString(_ value: String) -> String {
        var out = "\""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case ">": out += "\\u003e"
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out + "\""
    }

    /// The one canonical text for a map note, the same bytes on every client.
    static func body(_ doc: Doc) -> String {
        let cleaned = Kanban.clean(doc.name)
        let name = cleaned.isEmpty ? defaultMapName : cleaned
        var fields = "\"v\":\(max(1, doc.version))"
        if Kanban.validRank(doc.rank) { fields += ",\"rank\":\"\(doc.rank)\"" }
        let home = Kanban.clean(doc.home)
        if !home.isEmpty { fields += ",\"home\":\(jsonString(home))" }
        let label = keptLabel(doc.label, name: name)
        if !label.isEmpty { fields += ",\"label\":\(jsonString(label))" }
        return "# \(name)\n\n\(boardMarker){\(fields)}\(markerEnd)\n"
    }

    static func rename(_ body: String, to name: String) -> String? {
        let label = Kanban.clean(name)
        guard var doc = parse(body), !label.isEmpty, label != doc.name else { return nil }
        doc.name = label
        return Self.body(doc)
    }

    /// The map note with a new center: the text with its styles and line breaks, and the plain name that goes with it.
    static func relabeled(_ body: String, to source: String) -> String? {
        let next = cleanTitle(source)
        let name = labelName(next)
        guard var doc = parse(body), !name.isEmpty, next != label(doc) else { return nil }
        doc.name = name
        doc.label = next
        return Self.body(doc)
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
        let label = cleanTitle(title)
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

    static func hasPosition(_ node: Node) -> Bool { node.dx != 0 || node.dy != 0 || node.floating }

    private static func samePosition(_ a: Node, _ b: Node) -> Bool { a.dx == b.dx && a.dy == b.dy && a.floating == b.floating }

    /// The node with this position. A value that is not finite counts as automatic.
    static func positioned(_ node: Node, dx: Double, dy: Double, floating: Bool) -> Node {
        var next = node
        next.dx = dx.isFinite ? dx : 0
        next.dy = dy.isFinite ? dy : 0
        next.floating = floating
        return next
    }

    /// The groups a save sends. A new record leaves out an automatic position, so a map that never moves a node writes
    /// no position fields and keeps saving where those fields are not deployed yet.
    static func changedFields(_ before: Node?, _ after: Node) -> Set<Field> {
        guard let before else { return Set(Field.allCases.filter { $0 != .position || hasPosition(after) }) }
        var fields: Set<Field> = []
        if before.board != after.board || before.parent != after.parent || before.rank != after.rank { fields.insert(.placement) }
        if before.title != after.title { fields.insert(.title) }
        if before.collapsed != after.collapsed { fields.insert(.collapsed) }
        if before.color != after.color { fields.insert(.color) }
        if before.trashed != after.trashed { fields.insert(.trashed) }
        if !samePosition(before, after) { fields.insert(.position) }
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
        if dirty.contains(.position) { next = positioned(next, dx: local.dx, dy: local.dy, floating: local.floating) }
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

    /// A node's frame: as wide as its longest line, counted in code points as `for…of` does on the web, and taller by a line
    /// height for each line after the first.
    static func nodeSize(_ title: String, root: Bool = false) -> (width: Double, height: Double) {
        let s = layout
        let size = titleSize(title)
        let width = Double(size.columns) * (root ? s.rootCharWidth : s.charWidth) + s.paddingX
        return (min(max(width, s.minWidth), root ? s.rootMaxWidth : s.maxWidth),
                (root ? s.rootHeight : s.nodeHeight) + Double(size.lines - 1) * (root ? s.rootLineHeight : s.lineHeight))
    }

    /// Each live node's parent in the drawn tree. A node whose parent is missing or trashed becomes a main branch,
    /// and a cycle is broken at its lowest id, so a bad sync never hides a node. Every frame of a pan or zoom asks for this,
    /// so each node is visited once.
    static func effectiveParents(_ nodes: [Node]) -> [String: String] {
        let live = nodes.filter { $0.trashed == 0 }
        let ids = Set(live.map(\.id))
        var parent: [String: String] = [:]
        for node in live {
            parent[node.id] = !node.parent.isEmpty && node.parent != node.id && ids.contains(node.parent) ? node.parent : ""
        }
        var kids: [String: [String]] = [:]
        for (child, up) in parent { kids[up, default: []].append(child) }
        var reached: Set<String> = []
        func walk(_ start: String) {
            var stack = kids[start] ?? []
            while let id = stack.popLast() {
                guard reached.insert(id).inserted else { continue }
                stack.append(contentsOf: kids[id] ?? [])
            }
        }
        walk("")
        // What is left hangs from cycles. The lowest id of each becomes a main branch, and the rest of that cycle follows it.
        for pick in live.map(\.id).filter({ !reached.contains($0) }).sorted(by: Kanban.less) where !reached.contains(pick) {
            parent[pick] = ""
            reached.insert(pick)
            walk(pick)
        }
        return parent
    }

    /// Lays out a map. `title` is the center's text, in the form a node title has.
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
            let size = max(nodeSize(node.title).height, block)
            extent[node.id] = size
            return size
        }
        let tops = childrenOf("")
        let mains = tops.filter { !$0.floating }
        let floats = tops.filter(\.floating)
        for node in tops { _ = measure(node) }
        let label = plainTitle(title).isEmpty ? defaultMapName : title
        let root = nodeSize(label, root: true)
        var out = [Placed(id: rootID, title: label, parent: "", x: 0, y: 0, width: root.width, height: root.height, depth: 0, side: 0,
                          branch: -1, color: "", collapsed: false, hidden: 0, children: mains.count)]
        var edges: [Edge] = []
        func place(_ node: Node, parentID: String, parentX: Double, parentWidth: Double, slotY: Double, side: Int, depth: Int, branch: Int, inherited: String) {
            let (width, height) = nodeSize(node.title)
            let x = parentX + Double(side) * (parentWidth / 2 + s.levelGap + width / 2) + node.dx
            let y = slotY + node.dy
            let own = cleanColor(node.color)
            let color = own.isEmpty ? inherited : own
            let all = childrenOf(node.id)
            let folded = !open(node)
            out.append(Placed(id: node.id, title: node.title, parent: parentID, x: x, y: y, width: width, height: height, depth: depth,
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
                place(node, parentID: parentID, parentX: parentX, parentWidth: parentWidth, slotY: cursor + size / 2, side: side, depth: depth, branch: branch, inherited: inherited)
                cursor += size + s.siblingGap
            }
        }
        /// A main node's branches, the first half on its right and the rest on its left, each colored by branch order.
        func spread(_ list: [Node], parentID: String, centerX: Double, centerY: Double, parentWidth: Double, own: String) {
            let rightCount = (list.count + 1) / 2
            let sides: [([Node], Int, Int)] = [(Array(list.prefix(rightCount)), 1, 0), (Array(list.dropFirst(rightCount)), -1, rightCount)]
            for (group, side, offset) in sides {
                let total = group.reduce(0.0) { $0 + (extent[$1.id] ?? 0) } + s.siblingGap * Double(max(0, group.count - 1))
                var cursor = centerY - total / 2
                for (index, node) in group.enumerated() {
                    let size = extent[node.id] ?? 0
                    let branch = offset + index
                    place(node, parentID: parentID, parentX: centerX, parentWidth: parentWidth, slotY: cursor + size / 2, side: side, depth: 1, branch: branch,
                          inherited: own.isEmpty ? palette[branch % palette.count] : own)
                    cursor += size + s.siblingGap
                }
            }
        }
        spread(mains, parentID: rootID, centerX: 0, centerY: 0, parentWidth: root.width, own: "")
        for main in floats {
            let (width, height) = nodeSize(main.title, root: true)
            let color = cleanColor(main.color)
            let all = childrenOf(main.id)
            let folded = !open(main)
            out.append(Placed(id: main.id, title: main.title, parent: "", x: main.dx, y: main.dy, width: width, height: height, depth: 0, side: 0,
                              branch: -1, color: color, collapsed: folded, hidden: folded ? descendants(main.id) : 0, children: all.count))
            if !folded { spread(all, parentID: main.id, centerX: main.dx, centerY: main.dy, parentWidth: width, own: color) }
        }
        return Layout(nodes: out, edges: edges, bounds: bounds(of: out))
    }

    static func bounds(of nodes: some Sequence<Placed>) -> Bounds {
        var bounds = Bounds(minX: .infinity, minY: .infinity, maxX: -.infinity, maxY: -.infinity)
        for node in nodes {
            bounds.minX = min(bounds.minX, node.x - node.width / 2)
            bounds.minY = min(bounds.minY, node.y - node.height / 2)
            bounds.maxX = max(bounds.maxX, node.x + node.width / 2)
            bounds.maxY = max(bounds.maxY, node.y + node.height / 2)
        }
        return bounds
    }

    // MARK: Editing

    static func trashed(_ node: Node, now: Int64) -> Node {
        var next = node
        next.trashed = now
        next.rev += 1
        next.modified = now
        return next
    }

    static func renamed(_ node: Node, title: String, now: Int64) -> Node? {
        let label = cleanTitle(title)
        guard !label.isEmpty, label != cleanTitle(node.title) else { return nil }
        var next = node
        next.title = label
        next.rev += 1
        next.modified = now
        return next
    }

    /// Switches a style on the whole text of the chosen nodes, and of the map's center when `label` is given: on for all of
    /// them, or off when every one already has it. Only what changed comes back.
    static func styled(_ ids: [String], with mark: Marks, in nodes: [Node], label: String? = nil, now: Int64) -> (nodes: [Node], label: String?) {
        let wanted = Set(ids)
        let chosen = nodes.filter { $0.trashed == 0 && wanted.contains($0.id) }
        let titles = toggleTitles(chosen.map(\.title) + (label.map { [$0] } ?? []), mark)
        let changed = zip(chosen, titles).compactMap { node, title -> Node? in
            title == node.title ? nil : bumped(node, now: now) { $0.title = title }
        }
        let next = label == nil ? nil : titles.last
        return (changed, next == label ? nil : next)
    }

    /// A node's children in rank order. The map name's children leave out floating main nodes.
    static func children(of parentID: String, in nodes: [Node]) -> [Node] {
        let target = parentID == rootID ? "" : parentID
        let live = nodes.filter { $0.trashed == 0 }
        let parents = effectiveParents(live)
        return live
            .filter { (parents[$0.id] ?? "") == target && !(target.isEmpty && $0.floating) }
            .sorted { Kanban.byRank(($0.rank, $0.id), ($1.rank, $1.id)) }
    }

    /// Whether a node is drawn as a main node of its own rather than under a parent or the map name.
    static func isFloating(_ id: String, in nodes: [Node]) -> Bool {
        let live = nodes.filter { $0.trashed == 0 }
        guard let node = live.first(where: { $0.id == id }), node.floating else { return false }
        return (effectiveParents(live)[id] ?? "").isEmpty
    }

    static func descendantIDs(of id: String, in nodes: [Node]) -> Set<String> {
        let live = nodes.filter { $0.trashed == 0 }
        let parents = effectiveParents(live)
        var kids: [String: [String]] = [:]
        for (child, up) in parents { kids[up, default: []].append(child) }
        var out: Set<String> = []
        var queue = kids[id] ?? []
        while !queue.isEmpty {
            let next = queue.removeFirst()
            if out.insert(next).inserted { queue.append(contentsOf: kids[next] ?? []) }
        }
        return out
    }

    static func canReparent(_ id: String, to newParent: String, in nodes: [Node]) -> Bool {
        guard !id.isEmpty, id != rootID else { return false }
        let target = newParent == rootID ? "" : newParent
        guard target != id else { return false }
        let live = nodes.filter { $0.trashed == 0 }
        let byID = Dictionary(live.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        guard byID[id] != nil else { return false }
        if !target.isEmpty, byID[target] == nil { return false }
        let parents = effectiveParents(live)
        if (parents[id] ?? "") == target, !(target.isEmpty && byID[id]?.floating == true) { return false }
        if !target.isEmpty, descendantIDs(of: id, in: live).contains(target) { return false }
        return true
    }

    /// Every place `canReparent` allows for a node, with the map name first and then the nodes in their given order. One pass
    /// over the map, for the Move to list.
    static func reparentTargets(_ id: String, in nodes: [Node]) -> [String] {
        guard !id.isEmpty, id != rootID else { return [] }
        let live = nodes.filter { $0.trashed == 0 }
        guard let node = live.first(where: { $0.id == id }) else { return [] }
        let parent = effectiveParents(live)[id] ?? ""
        let below = descendantIDs(of: id, in: live)
        let root = parent.isEmpty && !node.floating ? [] : [rootID]
        return root + live.map(\.id).filter { $0 != id && $0 != parent && !below.contains($0) }
    }

    /// Connects a node to a new parent in its automatic slot. `keepColor` is the color the node shows now; passing it
    /// keeps that color instead of taking on the new branch's.
    static func reparented(_ id: String, to newParent: String, in nodes: [Node], now: Int64, keepColor: String = "") -> Node? {
        guard canReparent(id, to: newParent, in: nodes),
              var node = nodes.first(where: { $0.id == id && $0.trashed == 0 }) else { return nil }
        let target = newParent == rootID ? "" : newParent
        let siblings = children(of: target, in: nodes)
        node.parent = target
        node.rank = Kanban.rankBetween(siblings.last?.rank, nil)
        if cleanColor(node.color).isEmpty { node.color = cleanColor(keepColor) }
        node.rev += 1
        node.modified = now
        return positioned(node, dx: 0, dy: 0, floating: false)
    }

    static func addChild(board: String, nodes: [Node], parentID: String, now: Int64, title: String = newNodeTitle, id: String = Kanban.newID()) -> (node: Node, unfolded: Node?) {
        let target = parentID == rootID ? "" : parentID
        let siblings = children(of: target, in: nodes)
        let rank = Kanban.rankBetween(siblings.last?.rank, nil)
        let created = newNode(board: board, parent: target, rank: rank, title: title, now: now, id: id)
        var unfolded: Node?
        if !target.isEmpty, var parent = nodes.first(where: { $0.id == target && $0.trashed == 0 }), parent.collapsed {
            parent.collapsed = false
            parent.rev += 1
            parent.modified = now
            unfolded = parent
        }
        return (created, unfolded)
    }

    static func addSibling(board: String, nodes: [Node], siblingID: String, now: Int64, title: String = newNodeTitle, id: String = Kanban.newID()) -> Node {
        guard !siblingID.isEmpty, siblingID != rootID else {
            return addChild(board: board, nodes: nodes, parentID: rootID, now: now, title: title, id: id).node
        }
        let live = nodes.filter { $0.trashed == 0 }
        let parents = effectiveParents(live)
        guard let parentID = parents[siblingID] else {
            return addChild(board: board, nodes: nodes, parentID: rootID, now: now, title: title, id: id).node
        }
        let siblings = children(of: parentID, in: live)
        let index = siblings.firstIndex(where: { $0.id == siblingID })
        let before = index.map { siblings[$0].rank } ?? siblings.last?.rank
        let after = index.flatMap { $0 + 1 < siblings.count ? siblings[$0 + 1].rank : nil }
        let rank = Kanban.rankBetween(before, after)
        return newNode(board: board, parent: parentID, rank: rank, title: title, now: now, id: id)
    }

    static func trashedSubtree(of id: String, in nodes: [Node], now: Int64) -> [Node] {
        guard !id.isEmpty, id != rootID else { return [] }
        let live = nodes.filter { $0.trashed == 0 }
        guard let target = live.first(where: { $0.id == id }) else { return [] }
        let desc = descendantIDs(of: id, in: live)
        let victims = [target] + live.filter { desc.contains($0.id) }
        return victims.map { trashed($0, now: now) }
    }

    private static func bumped(_ node: Node, now: Int64, _ change: (inout Node) -> Void) -> Node {
        var next = node
        change(&next)
        next.rev += 1
        next.modified = now
        return next
    }

    /// The siblings a node moves among: its parent's children, or for a main branch only the ones on its side of the root.
    private static func sideSiblings(_ live: [Node], parentID: String, id: String) -> [Node] {
        let siblings = children(of: parentID, in: live)
        guard parentID.isEmpty else { return siblings }
        let right = (siblings.count + 1) / 2
        let index = siblings.firstIndex(where: { $0.id == id }) ?? 0
        return index < right ? Array(siblings.prefix(right)) : Array(siblings.dropFirst(right))
    }

    /// A new sibling ranked just above `siblingID`.
    static func addSiblingAbove(board: String, nodes: [Node], siblingID: String, now: Int64, title: String = newNodeTitle, id: String = Kanban.newID()) -> Node {
        let live = nodes.filter { $0.trashed == 0 }
        let parents = effectiveParents(live)
        guard !siblingID.isEmpty, siblingID != rootID, let parentID = parents[siblingID] else {
            return addChild(board: board, nodes: nodes, parentID: rootID, now: now, title: title, id: id).node
        }
        let siblings = children(of: parentID, in: live)
        let index = siblings.firstIndex(where: { $0.id == siblingID }) ?? 0
        let before = index > 0 ? siblings[index - 1].rank : nil
        return newNode(board: board, parent: parentID, rank: Kanban.rankBetween(before, siblings[index].rank), title: title, now: now, id: id)
    }

    /// A new node takes `id`'s place, and `id` becomes its only child.
    static func insertParent(board: String, nodes: [Node], of id: String, now: Int64, title: String = newNodeTitle, newID: String = Kanban.newID()) -> (node: Node, moved: Node)? {
        guard !id.isEmpty, id != rootID else { return nil }
        let live = nodes.filter { $0.trashed == 0 }
        guard let target = live.first(where: { $0.id == id }) else { return nil }
        let parentID = effectiveParents(live)[id] ?? ""
        let created = newNode(board: board, parent: parentID, rank: target.rank, title: title, now: now, id: newID)
        let moved = bumped(target, now: now) { $0.parent = created.id; $0.rank = Kanban.rankBetween(nil, nil) }
        guard hasPosition(target) else { return (created, moved) }
        return (positioned(created, dx: target.dx, dy: target.dy, floating: isFloating(id, in: live)), positioned(moved, dx: 0, dy: 0, floating: false))
    }

    /// Moves a node one place up (-1) or down (1) among its siblings. A main branch stays on its side of the root.
    static func reordered(_ id: String, direction: Int, in nodes: [Node], now: Int64) -> Node? {
        let live = nodes.filter { $0.trashed == 0 }
        guard let parentID = effectiveParents(live)[id] else { return nil }
        let group = sideSiblings(live, parentID: parentID, id: id)
        guard let index = group.firstIndex(where: { $0.id == id }), group.indices.contains(index + direction) else { return nil }
        let neighbor = group[index + direction]
        let all = children(of: parentID, in: live)
        guard let at = all.firstIndex(where: { $0.id == neighbor.id }) else { return nil }
        let rank = direction < 0
            ? Kanban.rankBetween(at > 0 ? all[at - 1].rank : nil, neighbor.rank)
            : Kanban.rankBetween(neighbor.rank, at + 1 < all.count ? all[at + 1].rank : nil)
        return bumped(group[index], now: now) { $0.rank = rank }
    }

    /// Command-Left or Right. Toward the root, a main branch crosses to the other side and a deeper node moves up a
    /// level, just after its parent. Away from the root, a node becomes the last child of the sibling above it.
    static func shifted(_ id: String, side: Int, direction: Int, in nodes: [Node], now: Int64) -> (node: Node, unfolded: Node?)? {
        let live = nodes.filter { $0.trashed == 0 }
        let parents = effectiveParents(live)
        guard let node = live.first(where: { $0.id == id }), let parentID = parents[id] else { return nil }
        if direction == side {
            let group = sideSiblings(live, parentID: parentID, id: id)
            guard let index = group.firstIndex(where: { $0.id == id }), index > 0 else { return nil }
            let above = group[index - 1]
            let kids = children(of: above.id, in: live)
            let moved = bumped(node, now: now) { $0.parent = above.id; $0.rank = Kanban.rankBetween(kids.last?.rank, nil) }
            let unfolded: Node? = above.collapsed ? bumped(above, now: now, { $0.collapsed = false }) : nil
            return (moved, unfolded)
        }
        if parentID.isEmpty {
            let others = children(of: "", in: live).filter { $0.id != id }
            guard let first = others.first, let last = others.last else { return nil }
            let rank = side > 0 ? Kanban.rankBetween(last.rank, nil) : Kanban.rankBetween(nil, first.rank)
            return (bumped(node, now: now) { $0.rank = rank }, nil)
        }
        let grand = parents[parentID] ?? ""
        let uncles = children(of: grand, in: live)
        guard let at = uncles.firstIndex(where: { $0.id == parentID }) else { return nil }
        let rank = Kanban.rankBetween(uncles[at].rank, at + 1 < uncles.count ? uncles[at + 1].rank : nil)
        return (bumped(node, now: now) { $0.parent = grand; $0.rank = rank }, nil)
    }

    /// Removes only `id`. Its children move up to its parent, in its place and in their order.
    static func trashedSingle(_ id: String, in nodes: [Node], now: Int64) -> [Node] {
        guard !id.isEmpty, id != rootID else { return [] }
        let live = nodes.filter { $0.trashed == 0 }
        let parents = effectiveParents(live)
        guard let target = live.first(where: { $0.id == id }) else { return [] }
        let parentID = parents[id] ?? ""
        let siblings = children(of: parentID, in: live)
        let index = siblings.firstIndex(where: { $0.id == id }) ?? 0
        let after = index + 1 < siblings.count ? siblings[index + 1].rank : nil
        var low = index > 0 ? siblings[index - 1].rank : nil
        let moved = children(of: id, in: live).map { kid -> Node in
            let rank = Kanban.rankBetween(low, after)
            low = rank
            return bumped(kid, now: now) { $0.parent = parentID; $0.rank = rank }
        }
        return [trashed(target, now: now)] + moved
    }

    /// Every selected node and everything under it, each once.
    static func trashedNodes(_ ids: [String], in nodes: [Node], now: Int64) -> [Node] {
        var seen: Set<String> = []
        var out: [Node] = []
        for id in ids {
            for node in trashedSubtree(of: id, in: nodes, now: now) where seen.insert(node.id).inserted { out.append(node) }
        }
        return out
    }

    /// Folds every selected branch when any is open, otherwise unfolds them all. Nodes without children are left alone.
    static func folded(_ ids: [String], in nodes: [Node], now: Int64) -> [Node] {
        let live = nodes.filter { $0.trashed == 0 }
        let parents = Set(effectiveParents(live).values)
        let wanted = Set(ids)
        let targets = live.filter { wanted.contains($0.id) && parents.contains($0.id) }
        guard !targets.isEmpty else { return [] }
        let collapse = targets.contains { !$0.collapsed }
        return targets.filter { $0.collapsed != collapse }.map { bumped($0, now: now) { $0.collapsed = collapse } }
    }

    // MARK: Position

    /// `Math.round` on the web: halves round up, so both clients store the same offset.
    private static func roundHalfUp(_ value: Double) -> Double { (value + 0.5).rounded(.down) }

    /// Where a drawn node sits in automatic layout. A main node has no slot.
    static func slot(of id: String, in nodes: [Node], layout: Layout) -> CGPoint? {
        guard let item = layout.nodes.first(where: { $0.id == id }), item.depth > 0,
              let node = nodes.first(where: { $0.id == id && $0.trashed == 0 }) else { return nil }
        return CGPoint(x: item.x - node.dx, y: item.y - node.dy)
    }

    /// Drops a node with its center exactly at (x, y); its subtree follows. A main node goes wherever it is dropped.
    /// Only Reset Position returns a node to automatic layout.
    static func moved(_ id: String, toX x: Double, y: Double, in nodes: [Node], layout: Layout, now: Int64) -> Node? {
        guard id != rootID, let node = nodes.first(where: { $0.id == id && $0.trashed == 0 }),
              let item = layout.nodes.first(where: { $0.id == id }) else { return nil }
        var next: Node
        if item.depth == 0 {
            next = positioned(node, dx: roundHalfUp(x), dy: roundHalfUp(y), floating: true)
        } else {
            guard let home = slot(of: id, in: nodes, layout: layout) else { return nil }
            next = positioned(node, dx: roundHalfUp(x - Double(home.x)), dy: roundHalfUp(y - Double(home.y)), floating: false)
        }
        guard !samePosition(node, next) else { return nil }
        next.rev = node.rev + 1
        next.modified = now
        return next
    }

    /// Moving the map name by (dx, dy) moves every branch attached to it. The name stays at the origin, so the main
    /// nodes of their own move the other way, and the view shifts by the returned whole-point amount to match.
    static func movedRoot(dx: Double, dy: Double, in nodes: [Node], now: Int64) -> (nodes: [Node], dx: Double, dy: Double) {
        let x = dx.isFinite ? roundHalfUp(dx) : 0
        let y = dy.isFinite ? roundHalfUp(dy) : 0
        guard x != 0 || y != 0 else { return ([], 0, 0) }
        let live = nodes.filter { $0.trashed == 0 }
        let shifted = live.filter { isFloating($0.id, in: live) }.map { node in
            bumped(positioned(node, dx: node.dx - x, dy: node.dy - y, floating: true), now: now) { _ in }
        }
        return (shifted, x, y)
    }

    /// The drawn nodes that move with `id` while it is dragged: the node and everything drawn under it. For the map
    /// name that is every branch attached to it, but not the main nodes of their own.
    static func dragSet(_ layout: Layout, id: String) -> Set<String> {
        var kids: [String: [String]] = [:]
        for node in layout.nodes where node.id != rootID { kids[node.parent, default: []].append(node.id) }
        var out: Set<String> = layout.nodes.contains { $0.id == id } ? [id] : []
        var queue = Array(out)
        while !queue.isEmpty {
            let next = queue.removeFirst()
            for child in kids[next] ?? [] where out.insert(child).inserted { queue.append(child) }
        }
        return out
    }

    /// The layout as it looks mid-drag: `id` and its subtree shifted by (dx, dy), everything else where it was.
    static func dragPreview(_ layout: Layout, id: String, dx: Double, dy: Double) -> Layout {
        let moving = dragSet(layout, id: id)
        let nodes = layout.nodes.map { node -> Placed in
            guard moving.contains(node.id) else { return node }
            var copy = node
            copy.x += dx
            copy.y += dy
            return copy
        }
        return Layout(nodes: nodes, edges: layout.edges, bounds: bounds(of: nodes))
    }

    /// How far a drag at (x, y) in a view this size scrolls it this frame, added to the view's translation: positive
    /// near the left or top edge, negative near the right or bottom. The same curve as React Flow's auto-pan.
    static func edgeScroll(x: Double, y: Double, width: Double, height: Double) -> (dx: Double, dy: Double) {
        func velocity(_ value: Double, _ size: Double) -> Double {
            let margin = edgeScrollMargin
            if value < margin { return min(max(abs(value - margin), 1), margin) / margin }
            if value > size - margin { return -min(max(abs(value - (size - margin)), 1), margin) / margin }
            return 0
        }
        return (velocity(x, width) * edgeScrollSpeed, velocity(y, height) * edgeScrollSpeed)
    }

    /// A view where a canvas point p is drawn at p * zoom + (x, y), as React Flow places it.
    struct Viewport: Equatable, Sendable {
        var x: Double, y: Double, zoom: Double
    }

    /// The frames of these drawn nodes together, or nil when none is drawn.
    static func nodeBounds(_ layout: Layout, ids: [String]) -> Bounds? {
        let found = layout.nodes.filter { ids.contains($0.id) }
        return found.isEmpty ? nil : bounds(of: found)
    }

    /// The smallest change to `view` that shows `rect` whole with `revealPadding` around it: a pan when it fits, and a
    /// zoom out about its center first when it does not. A rect already in view leaves the view as it is.
    static func revealRect(_ rect: Bounds, in view: Viewport, width: Double, height: Double) -> Viewport {
        let pad = revealPadding
        let fitWidth = max(1, width - pad * 2) / max(1, rect.maxX - rect.minX)
        let fitHeight = max(1, height - pad * 2) / max(1, rect.maxY - rect.minY)
        let zoom = max(min(view.zoom, fitWidth, fitHeight), minZoom)
        let centerX = (rect.minX + rect.maxX) / 2
        let centerY = (rect.minY + rect.maxY) / 2
        var x = view.x + centerX * (view.zoom - zoom)
        var y = view.y + centerY * (view.zoom - zoom)
        let left = rect.minX * zoom + x, right = rect.maxX * zoom + x
        if left < pad { x += pad - left } else if right > width - pad { x -= right - (width - pad) }
        let top = rect.minY * zoom + y, bottom = rect.maxY * zoom + y
        if top < pad { y += pad - top } else if bottom > height - pad { y -= bottom - (height - pad) }
        return Viewport(x: x, y: y, zoom: zoom)
    }

    /// Puts every chosen node back in its automatic slot. Main nodes have no slot and stay where they are.
    static func resetPositions(_ ids: [String], in nodes: [Node], now: Int64) -> [Node] {
        let live = nodes.filter { $0.trashed == 0 }
        var seen: Set<String> = []
        var out: [Node] = []
        for id in ids where seen.insert(id).inserted {
            guard let node = live.first(where: { $0.id == id }), !isFloating(id, in: live), hasPosition(node) else { continue }
            out.append(bumped(positioned(node, dx: 0, dy: 0, floating: false), now: now) { _ in })
        }
        return out
    }

    private static func lastTopRank(_ live: [Node]) -> String? {
        let parents = effectiveParents(live)
        return live.filter { (parents[$0.id] ?? "").isEmpty }
            .sorted { Kanban.byRank(($0.rank, $0.id), ($1.rank, $1.id)) }
            .last?.rank
    }

    /// Turns a node and its subtree into a main node of its own, centered at (x, y).
    static func detached(_ id: String, x: Double, y: Double, in nodes: [Node], now: Int64) -> Node? {
        let live = nodes.filter { $0.trashed == 0 }
        guard id != rootID, let node = live.first(where: { $0.id == id }), !isFloating(id, in: live) else { return nil }
        let rank = Kanban.rankBetween(lastTopRank(live), nil)
        let moved = bumped(node, now: now) { $0.parent = ""; $0.rank = rank }
        return positioned(moved, dx: roundHalfUp(x), dy: roundHalfUp(y), floating: true)
    }

    /// A new main node of its own, below everything the map shows.
    static func addMain(board: String, nodes: [Node], layout: Layout, now: Int64, title: String = newNodeTitle, id: String = Kanban.newID()) -> Node {
        let live = nodes.filter { $0.trashed == 0 }
        let bottom = layout.bounds.maxY.isFinite ? layout.bounds.maxY : 0
        let created = newNode(board: board, parent: "", rank: Kanban.rankBetween(lastTopRank(live), nil), title: title, now: now, id: id)
        return positioned(created, dx: 0, dy: roundHalfUp(bottom + mainNodeGap + MindMap.layout.rootHeight / 2), floating: true)
    }

    /// The nodes under `focusID`, with its children as main branches, so focus mode lays out only that subtree.
    static func focusNodes(_ nodes: [Node], focusID: String, color: String = "") -> [Node] {
        let live = nodes.filter { $0.trashed == 0 }
        let parents = effectiveParents(live)
        let inside = descendantIDs(of: focusID, in: live)
        return live.filter { inside.contains($0.id) }.map { node in
            var copy = node
            let up = parents[node.id] ?? ""
            if up == focusID {
                copy.parent = ""
                copy.floating = false
                let own = cleanColor(node.color)
                copy.color = own.isEmpty ? cleanColor(color) : own
            } else {
                copy.parent = up
            }
            return copy
        }
    }

    enum NavDirection: Sendable { case up, down, left, right }

    static func navigate(in layout: Layout, from currentID: String, direction: NavDirection) -> String? {
        guard let current = layout.nodes.first(where: { $0.id == currentID }) else { return layout.nodes.first?.id }
        switch direction {
        case .up, .down:
            if current.depth == 0 {
                let tops = layout.nodes.filter { $0.depth == 0 }.sorted { $0.y != $1.y ? $0.y < $1.y : $0.x < $1.x }
                guard let index = tops.firstIndex(where: { $0.id == current.id }) else { return nil }
                let next = direction == .up ? index - 1 : index + 1
                return tops.indices.contains(next) ? tops[next].id : nil
            }
            let siblings = layout.nodes
                .filter { $0.parent == current.parent && $0.side == current.side }
                .sorted { $0.y < $1.y }
            guard let index = siblings.firstIndex(where: { $0.id == current.id }) else { return nil }
            let next = direction == .up ? index - 1 : index + 1
            return siblings.indices.contains(next) ? siblings[next].id : nil
        case .left, .right:
            let dir = direction == .right ? 1 : -1
            if current.depth == 0 {
                return layout.nodes
                    .filter { $0.parent == current.id && $0.side == dir }
                    .sorted { $0.y < $1.y }
                    .first?.id
            }
            if current.side == dir {
                return layout.nodes
                    .filter { $0.parent == current.id }
                    .sorted { $0.y < $1.y }
                    .first?.id
            }
            return current.parent.isEmpty ? rootID : current.parent
        }
    }

    /// The selection after a click: empty when it missed every node, otherwise that node alone. Shift adds the node or
    /// takes it out, but never empties the selection.
    static func clickSelection(_ selection: [String], hit: String?, extend: Bool) -> [String] {
        guard let hit else { return [] }
        guard extend else { return [hit] }
        guard selection.contains(hit) else { return selection + [hit] }
        return selection.count > 1 ? selection.filter { $0 != hit } : selection
    }

    /// One undo step. Connections ride along, so deleting a node and the connections it trashed undo together. The labels are
    /// the map's center before and after, when the step changed it.
    struct UndoEntry: Equatable, Sendable {
        var before: [Node]
        var after: [Node]
        var selectBefore: String
        var selectAfter: String
        var linksBefore: [Connection] = []
        var linksAfter: [Connection] = []
        var labelBefore: String?
        var labelAfter: String?
    }

    struct History: Sendable {
        private var undoStack: [UndoEntry] = []
        private var redoStack: [UndoEntry] = []
        private let limit: Int

        init(limit: Int = 100) { self.limit = limit }

        var canUndo: Bool { !undoStack.isEmpty }
        var canRedo: Bool { !redoStack.isEmpty }

        mutating func push(_ entry: UndoEntry) {
            undoStack.append(entry)
            if undoStack.count > limit { undoStack.removeFirst() }
            redoStack.removeAll()
        }

        mutating func popUndo() -> UndoEntry? {
            guard let entry = undoStack.popLast() else { return nil }
            redoStack.append(entry)
            return entry
        }

        mutating func popRedo() -> UndoEntry? {
            guard let entry = redoStack.popLast() else { return nil }
            undoStack.append(entry)
            return entry
        }

        mutating func clear() {
            undoStack.removeAll()
            redoStack.removeAll()
        }
    }
}

// MARK: Cross connections

extension MindMap {
    /// One MindMapConnection record: an extra line from one node to another that is not its parent or child. `from` and
    /// `to` are node ids or `rootID`. `curveX` and `curveY` move the line's midpoint off the straight path, bending it.
    struct Connection: Equatable, Identifiable, Codable, Sendable {
        var id: String
        var board: String
        var from: String
        var to: String
        var title: String
        var curveX: Double
        var curveY: Double
        var startMarker: String
        var endMarker: String
        var width: Int
        var dashed: Bool
        /// Empty for the theme accent, `text` for the theme text color, or `#RRGGBB`.
        var color: String
        var rev: Int
        var trashed: Int64
        var modified: Int64
    }

    enum ConnectionField: String, CaseIterable, Codable, Sendable {
        case ends, title, curve, style, trashed
    }

    static let linkMarkers = ["none", "arrow", "dot"]
    static let linkWidths = 1...6
    static let defaultLinkWidth = 2
    static let textLinkColor = "text"
    /// How close, in layout points, a click must land to a line to pick it.
    static let linkHitTolerance: Double = 6
    static let linkHitSteps = 24

    static func cleanMarker(_ value: String, fallback: String) -> String { linkMarkers.contains(value) ? value : fallback }

    static func cleanLinkWidth(_ value: Double) -> Int {
        guard value.isFinite else { return defaultLinkWidth }
        return Int(min(max(value.rounded(), Double(linkWidths.lowerBound)), Double(linkWidths.upperBound)))
    }

    static func cleanLinkColor(_ value: String) -> String { value == textLinkColor ? value : cleanColor(value) }

    static func newConnection(board: String, from: String, to: String, now: Int64, id: String = Kanban.newID()) -> Connection {
        Connection(id: id, board: board.uppercased(), from: from, to: to, title: "", curveX: 0, curveY: 0, startMarker: "none", endMarker: "arrow",
                   width: defaultLinkWidth, dashed: true, color: "", rev: 1, trashed: 0, modified: now)
    }

    /// The drawn parent of a node: its tree parent, the map name for a main branch, or nil for a main node of its own.
    private static func treeParent(_ id: String, live: [Node], parents: [String: String]) -> String? {
        guard id != rootID, let node = live.first(where: { $0.id == id }) else { return nil }
        let up = parents[id] ?? ""
        if !up.isEmpty { return up }
        return node.floating ? nil : rootID
    }

    /// A connection joins two different live nodes (or the map name) that are not parent and child, once per pair.
    static func canConnect(_ from: String, to: String, nodes: [Node], connections: [Connection]) -> Bool {
        guard !from.isEmpty, !to.isEmpty, from != to else { return false }
        let live = nodes.filter { $0.trashed == 0 }
        let ids = Set(live.map(\.id))
        guard from == rootID || ids.contains(from), to == rootID || ids.contains(to) else { return false }
        let parents = effectiveParents(live)
        if treeParent(to, live: live, parents: parents) == from || treeParent(from, live: live, parents: parents) == to { return false }
        return !connections.contains { $0.trashed == 0 && (($0.from == from && $0.to == to) || ($0.from == to && $0.to == from)) }
    }

    private static func bumpedLink(_ link: Connection, now: Int64, _ change: (inout Connection) -> Void) -> Connection {
        var next = link
        change(&next)
        next.rev += 1
        next.modified = now
        return next
    }

    static func trashedLink(_ link: Connection, now: Int64) -> Connection { bumpedLink(link, now: now) { $0.trashed = now } }

    /// The live connections that end at any of these nodes, trashed, for when the nodes are deleted.
    static func trashedLinks(touching ids: Set<String>, in connections: [Connection], now: Int64) -> [Connection] {
        connections.filter { $0.trashed == 0 && (ids.contains($0.from) || ids.contains($0.to)) }.map { trashedLink($0, now: now) }
    }

    /// Bends a line so its midpoint sits (x, y) from the straight midpoint, in whole points. Zero straightens it.
    static func curved(_ link: Connection, x: Double, y: Double, now: Int64) -> Connection? {
        let cx = x.isFinite ? roundHalfUp(x) : 0
        let cy = y.isFinite ? roundHalfUp(y) : 0
        guard cx != link.curveX || cy != link.curveY else { return nil }
        return bumpedLink(link, now: now) { $0.curveX = cx; $0.curveY = cy }
    }

    /// A new title, or an empty one to take it off.
    static func retitled(_ link: Connection, title: String, now: Int64) -> Connection? {
        let label = Kanban.clean(title)
        guard label != link.title else { return nil }
        return bumpedLink(link, now: now) { $0.title = label }
    }

    static func restyled(_ link: Connection, startMarker: String? = nil, endMarker: String? = nil, width: Int? = nil, dashed: Bool? = nil,
                         color: String? = nil, now: Int64) -> Connection? {
        var next = link
        if let startMarker { next.startMarker = cleanMarker(startMarker, fallback: link.startMarker) }
        if let endMarker { next.endMarker = cleanMarker(endMarker, fallback: link.endMarker) }
        if let width { next.width = cleanLinkWidth(Double(width)) }
        if let dashed { next.dashed = dashed }
        if let color { next.color = cleanLinkColor(color) }
        guard next != link else { return nil }
        return bumpedLink(next, now: now) { _ in }
    }

    static func changedLinkFields(_ before: Connection?, _ after: Connection) -> Set<ConnectionField> {
        guard let before else { return Set(ConnectionField.allCases) }
        var fields: Set<ConnectionField> = []
        if before.board != after.board || before.from != after.from || before.to != after.to { fields.insert(.ends) }
        if before.title != after.title { fields.insert(.title) }
        if before.curveX != after.curveX || before.curveY != after.curveY { fields.insert(.curve) }
        if before.startMarker != after.startMarker || before.endMarker != after.endMarker || before.width != after.width
            || before.dashed != after.dashed || before.color != after.color { fields.insert(.style) }
        if before.trashed != after.trashed { fields.insert(.trashed) }
        return fields
    }

    /// The server connection with this device's unsent groups on top.
    static func mergeLink(server: Connection, local: Connection?, dirty: Set<ConnectionField>) -> Connection {
        guard let local, !dirty.isEmpty else { return server }
        var next = server
        next.rev = max(server.rev, local.rev)
        next.modified = max(server.modified, local.modified)
        if dirty.contains(.ends) { next.board = local.board; next.from = local.from; next.to = local.to }
        if dirty.contains(.title) { next.title = local.title }
        if dirty.contains(.curve) { next.curveX = local.curveX; next.curveY = local.curveY }
        if dirty.contains(.style) {
            next.startMarker = local.startMarker; next.endMarker = local.endMarker; next.width = local.width
            next.dashed = local.dashed; next.color = local.color
        }
        if dirty.contains(.trashed) { next.trashed = local.trashed }
        return next
    }

    static func expiredLinks(_ links: some Sequence<Connection>, now: Int64) -> [Connection] {
        links.filter { $0.trashed > 0 && now - $0.trashed > trashRetention }
    }

    /// A connection as drawn: a quadratic curve from the edge of one node to the edge of the other through `mid`.
    struct LinkPath: Equatable, Sendable {
        var id: String
        var startX: Double, startY: Double
        var controlX: Double, controlY: Double
        var endX: Double, endY: Double
        var midX: Double, midY: Double
        var title: String
        var color: String
        var width: Int
        var dashed: Bool
        var startMarker: String
        var endMarker: String
    }

    /// Where a line from the node's center toward (x, y) leaves its frame.
    static func edgePoint(_ node: Placed, towardX x: Double, y: Double) -> (x: Double, y: Double) {
        let dx = x - node.x
        let dy = y - node.y
        if dx == 0 && dy == 0 { return (node.x, node.y) }
        let tx = dx == 0 ? Double.infinity : (node.width / 2) / abs(dx)
        let ty = dy == 0 ? Double.infinity : (node.height / 2) / abs(dy)
        let t = min(tx, ty)
        return (node.x + dx * t, node.y + dy * t)
    }

    /// The curve passes through the straight midpoint moved by the connection's curve, at its own halfway point.
    static func linkPath(_ link: Connection, from: Placed, to: Placed) -> LinkPath {
        let midX = (from.x + to.x) / 2 + link.curveX
        let midY = (from.y + to.y) / 2 + link.curveY
        let start = edgePoint(from, towardX: midX, y: midY)
        let end = edgePoint(to, towardX: midX, y: midY)
        return LinkPath(id: link.id, startX: start.x, startY: start.y, controlX: 2 * midX - (start.x + end.x) / 2,
                        controlY: 2 * midY - (start.y + end.y) / 2, endX: end.x, endY: end.y, midX: midX, midY: midY,
                        title: link.title, color: link.color, width: link.width, dashed: link.dashed,
                        startMarker: link.startMarker, endMarker: link.endMarker)
    }

    /// The live connections whose two ends are both drawn, in id order.
    static func linkPaths(_ layout: Layout, connections: [Connection]) -> [LinkPath] {
        let byID = Dictionary(layout.nodes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return connections
            .filter { $0.trashed == 0 && $0.from != $0.to }
            .sorted { $0.id < $1.id }
            .compactMap { link in
                guard let from = byID[link.from], let to = byID[link.to] else { return nil }
                return linkPath(link, from: from, to: to)
            }
    }

    static func linkPoint(_ path: LinkPath, at t: Double) -> (x: Double, y: Double) {
        let u = 1 - t
        return (u * u * path.startX + 2 * u * t * path.controlX + t * t * path.endX,
                u * u * path.startY + 2 * u * t * path.controlY + t * t * path.endY)
    }

    private static func segmentDistance(_ px: Double, _ py: Double, _ a: (x: Double, y: Double), _ b: (x: Double, y: Double)) -> Double {
        let dx = b.x - a.x, dy = b.y - a.y
        let length = dx * dx + dy * dy
        let t = length == 0 ? 0 : min(max(((px - a.x) * dx + (py - a.y) * dy) / length, 0), 1)
        let x = a.x + t * dx - px, y = a.y + t * dy - py
        return (x * x + y * y).squareRoot()
    }

    /// The topmost line within `tolerance` of (x, y), or nil.
    static func linkHit(_ paths: [LinkPath], x: Double, y: Double, tolerance: Double = linkHitTolerance) -> String? {
        for path in paths.reversed() {
            var last = (x: path.startX, y: path.startY)
            for step in 1...linkHitSteps {
                let next = linkPoint(path, at: Double(step) / Double(linkHitSteps))
                if segmentDistance(x, y, last, next) <= tolerance { return path.id }
                last = next
            }
        }
        return nil
    }

    /// The layout's bounds grown to hold every line's ends and midpoint, so export does not cut a curve off.
    static func bounds(_ layout: Layout, with paths: [LinkPath]) -> Bounds {
        var b = layout.bounds
        for path in paths {
            for (x, y) in [(path.startX, path.startY), (path.midX, path.midY), (path.endX, path.endY)] {
                b.minX = min(b.minX, x); b.minY = min(b.minY, y); b.maxX = max(b.maxX, x); b.maxY = max(b.maxY, y)
            }
        }
        return b
    }
}

/// A node saved before positions existed has no `dx`, `dy`, or `floating`, and loads in automatic layout.
extension MindMap.Node {
    private enum CodingKeys: String, CodingKey {
        case id, board, parent, rank, title, collapsed, color, rev, trashed, modified, dx, dy, floating
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        board = try c.decode(String.self, forKey: .board)
        parent = try c.decode(String.self, forKey: .parent)
        rank = try c.decode(String.self, forKey: .rank)
        title = try c.decode(String.self, forKey: .title)
        collapsed = try c.decode(Bool.self, forKey: .collapsed)
        color = try c.decode(String.self, forKey: .color)
        rev = try c.decode(Int.self, forKey: .rev)
        trashed = try c.decode(Int64.self, forKey: .trashed)
        modified = try c.decode(Int64.self, forKey: .modified)
        dx = try c.decodeIfPresent(Double.self, forKey: .dx) ?? 0
        dy = try c.decodeIfPresent(Double.self, forKey: .dy) ?? 0
        floating = try c.decodeIfPresent(Bool.self, forKey: .floating) ?? false
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(board, forKey: .board)
        try c.encode(parent, forKey: .parent)
        try c.encode(rank, forKey: .rank)
        try c.encode(title, forKey: .title)
        try c.encode(collapsed, forKey: .collapsed)
        try c.encode(color, forKey: .color)
        try c.encode(rev, forKey: .rev)
        try c.encode(trashed, forKey: .trashed)
        try c.encode(modified, forKey: .modified)
        try c.encode(dx, forKey: .dx)
        try c.encode(dy, forKey: .dy)
        try c.encode(floating, forKey: .floating)
    }
}
