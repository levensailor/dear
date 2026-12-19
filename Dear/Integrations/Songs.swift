import SwiftUI
import UniformTypeIdentifiers

/// Songs kept as notes in a Songs folder. The editor matches the lyrics manager:
/// cues, page breaks, and chord pills placed on an iPhone stage view.
enum Songs {
    static let notes = ["A", "A#", "B", "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "Am", "A#m", "Bm", "Cm", "C#m", "Dm", "D#m", "Em", "Fm", "F#m", "Gm", "G#m"]

    struct Placement: Codable, Identifiable, Equatable {
        var id: String
        var note: String
        var x: Double
        var y: Double
    }

    struct Page: Codable, Equatable {
        var pageIndex: Int
        var notes: [Placement]
    }

    struct Tabs: Codable, Equatable {
        var version: Int = 1
        var pages: [Page] = []
    }

    struct Fields: Equatable {
        var startsOn = ""
        var hidden = false
        var sort = 0
        var tabs = Tabs()
    }

    struct Draft: Equatable {
        var title: String
        var lyrics: String
        var fields: Fields
    }

    static func isRoot(_ folder: String) -> Bool {
        folder.range(of: #"^Songs(?: \d+)?$"#, options: .regularExpression) != nil
    }

    static func isTree(_ folder: String) -> Bool {
        guard let top = folder.split(separator: "/").first else { return false }
        return isRoot(String(top))
    }

    static func body(_ draft: Draft) -> String {
        let name = draft.title.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        let title = name.isEmpty ? "Untitled song" : name
        let meta = Meta(v: 1, startsOn: draft.fields.startsOn, hidden: draft.fields.hidden, sort: draft.fields.sort, tabs: draft.fields.tabs)
        let json = (try? JSONEncoder().encode(meta)).flatMap { String(data: $0, encoding: .utf8) } ?? #"{"v":1,"startsOn":"","hidden":false,"sort":0,"tabs":{"version":1,"pages":[]}}"#
        return "# \(title)\n\n<!-- dear-song \(json) -->\n\(draft.lyrics.replacingOccurrences(of: "\r\n", with: "\n"))"
    }

    static func draft(title: String, body: String) -> Draft {
        var name = title == "Untitled" ? "" : title
        var fields = Fields()
        var lyrics: [String] = []
        var skippedTitle = false
        for line in body.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false) {
            let text = String(line)
            if let meta = marker(text) {
                fields = meta
                continue
            }
            let trimmed = text.trimmingCharacters(in: .whitespaces)
            if !skippedTitle, trimmed.range(of: #"^#{1,6}\s+"#, options: .regularExpression) != nil {
                let heading = trimmed.replacingOccurrences(of: #"^#{1,6}\s+"#, with: "", options: .regularExpression)
                if !heading.isEmpty { name = heading }
                skippedTitle = true
                continue
            }
            lyrics.append(text)
        }
        while lyrics.first?.isEmpty == true { lyrics.removeFirst() }
        return Draft(title: name.isEmpty ? "Untitled song" : name, lyrics: lyrics.joined(separator: "\n"), fields: fields)
    }

    static func pages(_ lyrics: String) -> [String] {
        let text = lyrics.replacingOccurrences(of: "\\n", with: "\n")
        if text.isEmpty { return [""] }
        var pages: [String] = []
        var current: [String] = []
        for line in text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == "#####" || trimmed.hasPrefix("#####") || trimmed.hasSuffix("#####") {
                if !current.isEmpty {
                    pages.append(current.joined(separator: "\n"))
                    current = []
                }
                continue
            }
            current.append(line)
        }
        if !current.isEmpty { pages.append(current.joined(separator: "\n")) }
        return pages.isEmpty ? [text] : pages
    }

    static func autoBreak(_ lyrics: String) -> String {
        let source = lyrics.replacingOccurrences(of: "\\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false).map(String.init).filter { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return !(trimmed == "#####" || trimmed.hasPrefix("#####") || trimmed.hasSuffix("#####"))
        }
        var pages: [[String]] = []
        var current: [String] = []
        var characters = 0
        for line in source {
            let projectedLines = current.count + 1
            let projectedCharacters = characters + line.count + (current.isEmpty ? 0 : 1)
            if !current.isEmpty && (projectedLines > 28 || projectedCharacters > 850) {
                pages.append(trim(current))
                current = []
                characters = 0
            }
            current.append(line)
            characters += line.count + (current.count > 1 ? 1 : 0)
        }
        if !current.isEmpty { pages.append(trim(current)) }
        return pages.filter { !$0.isEmpty }.map { $0.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines) }.joined(separator: "\n#####\n")
    }

    static func styled(_ page: String) -> AttributedString {
        var result = AttributedString()
        let lines = page.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        for (index, line) in lines.enumerated() {
            result += cues(line)
            if index < lines.count - 1 { result += AttributedString("\n") }
        }
        return result
    }

    private struct Meta: Codable {
        var v: Int
        var startsOn: String
        var hidden: Bool
        var sort: Int
        var tabs: Tabs
    }

    private static func marker(_ line: String) -> Fields? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("<!-- dear-song "), trimmed.hasSuffix(" -->") else { return nil }
        let json = trimmed.dropFirst("<!-- dear-song ".count).dropLast(" -->".count)
        guard let data = String(json).data(using: .utf8), let meta = try? JSONDecoder().decode(Meta.self, from: data) else { return nil }
        let allowed = Set(notes)
        let pages = meta.tabs.pages.compactMap { page -> Page? in
            guard page.pageIndex >= 0 else { return nil }
            let pills = page.notes.filter { allowed.contains($0.note) && (0...1).contains($0.x) && (0...1).contains($0.y) }
            return pills.isEmpty ? nil : Page(pageIndex: page.pageIndex, notes: pills)
        }
        return Fields(startsOn: meta.startsOn, hidden: meta.hidden, sort: meta.sort, tabs: Tabs(version: 1, pages: pages))
    }

    private static func trim(_ lines: [String]) -> [String] {
        var next = lines
        while next.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { next.removeLast() }
        return next
    }

    private static func cues(_ line: String) -> AttributedString {
        var result = AttributedString()
        var rest = line[...]
        while let match = rest.range(of: #"\*\*[^*]+\*\*|~~[^~]+~~"#, options: .regularExpression) {
            if match.lowerBound > rest.startIndex { result += AttributedString(String(rest[..<match.lowerBound])) }
            let token = String(rest[match])
            let pink = token.hasPrefix("**")
            let inner = String(token.dropFirst(2).dropLast(2))
            var mark = AttributedString(inner)
            mark.backgroundColor = pink ? Color(red: 1, green: 45 / 255, blue: 130 / 255).opacity(0.28) : Color(red: 52 / 255, green: 199 / 255, blue: 89 / 255).opacity(0.28)
            result += mark
            rest = rest[match.upperBound...]
        }
        result += AttributedString(String(rest))
        return result
    }
}

struct SongsBoard: View {
    @Environment(NoteStore.self) private var store
    let folder: String
    @State private var selected: UUID?
    @State private var title = ""
    @State private var lyrics = ""
    @State private var fields = Songs.Fields()
    @State private var page = 0
    @State private var loaded: UUID?
    @State private var phone = CGRect.zero
    @State private var ghost: (note: String, point: CGPoint)?
    @State private var draggingSong: UUID?

    private var notes: [Note] {
        store.ordered.filter { !$0.isTrashed && ($0.folder == folder || $0.folder.hasPrefix(folder + "/")) }
            .sorted { Songs.draft(title: $0.title, body: store.currentBody($0.id)).fields.sort < Songs.draft(title: $1.title, body: store.currentBody($1.id)).fields.sort }
    }

    private var pages: [String] { Songs.pages(lyrics) }
    private var safePage: Int { min(page, max(pages.count - 1, 0)) }
    private var currentPage: String { pages.indices.contains(safePage) ? pages[safePage] : "" }
    private var lineCount: Int { currentPage.isEmpty ? 0 : currentPage.split(separator: "\n", omittingEmptySubsequences: false).count }
    private var dense: Bool { lineCount > 28 || currentPage.count > 850 }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 14) { list.frame(width: 220); editor; stage.frame(width: 320) }
            ScrollView { VStack(alignment: .leading, spacing: 14) { list; editor; stage } }
        }
        .padding(16)
        .coordinateSpace(.named("songs"))
        .overlay { dragGhost }
        .onAppear(perform: loadSelected)
        .onChange(of: selected) { _, _ in loadSelected() }
        .onChange(of: notes.map(\.id)) { _, ids in
            if selected == nil || !ids.contains(selected!) { selected = ids.first }
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("SONGS").font(.caption.weight(.heavy))
                Spacer()
                Button("New song") { create() }.buttonStyle(.borderedProminent)
            }
            if notes.isEmpty {
                Text("No songs yet. Create the first one to shape pages for the iPhone.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(notes.enumerated()), id: \.element.id) { index, note in
                    SongRow(index: index + 1, title: songTitle(note), selected: selected == note.id) {
                        selected = note.id
                    } onDrag: {
                        draggingSong = note.id
                        return NSItemProvider(object: note.id.uuidString as NSString)
                    } drop: {
                        moveSong(onto: note.id)
                    }
                }
            }
        }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Untitled song", text: $title).font(.title.weight(.bold)).textFieldStyle(.plain).accessibilityLabel("Song title")
            HStack(alignment: .top, spacing: 12) {
                HStack {
                    Button("Pink cue") { wrap("**") }
                    Button("Green cue") { wrap("~~") }
                    Button("Auto add page breaks") { lyrics = Songs.autoBreak(lyrics); page = 0 }
                }
                Spacer(minLength: 8)
                notePalette
            }
            .padding(.bottom, 8)
            TextEditor(text: $lyrics).font(.system(.body, design: .monospaced)).frame(maxHeight: .infinity).accessibilityLabel("Lyrics")
            HStack {
                Spacer()
                if let selected {
                    Button("Delete song", role: .destructive) { store.trash(selected); self.selected = nil }
                }
                Button("Save lyrics") { save() }.buttonStyle(.borderedProminent).disabled(selected == nil)
            }
        }
    }

    private var notePalette: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 36), spacing: 6)], spacing: 6) {
            ForEach(Songs.notes, id: \.self) { note in
                Text(note)
                    .font(.system(size: 10, weight: .bold))
                    .frame(minWidth: 32, minHeight: 18)
                    .background(Color(red: 1, green: 0.98, blue: 0.95), in: Capsule())
                    .overlay(Capsule().stroke(Color.black, lineWidth: 1))
                    .foregroundStyle(.black)
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("songs"))
                        .onChanged { ghost = (note, $0.location) }
                        .onEnded { value in
                            if phone.contains(value.location) { add(note, at: value.location) }
                            ghost = nil
                        })
                    .accessibilityLabel("Add \(note) to page \(safePage + 1)")
            }
        }
        .frame(maxWidth: 220)
    }

    @ViewBuilder private var dragGhost: some View {
        if let ghost {
            Text(ghost.note)
                .font(.system(size: 10, weight: .bold))
                .padding(.horizontal, 6)
                .frame(height: 18)
                .background(Color(red: 1, green: 0.98, blue: 0.95), in: Capsule())
                .overlay(Capsule().stroke(Color.black, lineWidth: 1))
                .position(ghost.point)
                .allowsHitTesting(false)
        }
    }

    private var stage: some View {
        VStack(alignment: .leading, spacing: 8) {
            phoneFrame.frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack {
                Button("Previous") { page = max(0, safePage - 1) }.disabled(safePage == 0)
                Spacer()
                Button("Next") { page = min(pages.count - 1, safePage + 1) }.disabled(safePage >= pages.count - 1)
            }
            Text("\(lineCount) lines on this page\(dense ? ". This may be too dense for the iPhone stage view." : ". This should be readable if the lines stay short.")")
                .font(.caption.weight(dense ? .heavy : .regular))
                .foregroundStyle(dense ? Color.red : Color.secondary)
        }
    }

    private var phoneFrame: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 36).fill(Color.black)
            GeometryReader { geo in
                let screen = geo.frame(in: .named("songs")).insetBy(dx: 12, dy: 12)
                ZStack(alignment: .topLeading) {
                    Text(Songs.styled(currentPage))
                        .font(.system(size: 13, weight: .heavy))
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .padding(12)
                    ForEach(fields.tabs.pages.first { $0.pageIndex == safePage }?.notes ?? []) { pill in
                        Text(pill.note)
                            .font(.system(size: 10, weight: .bold))
                            .frame(width: 32, height: 18)
                            .background(Color(red: 1, green: 0.98, blue: 0.95), in: Capsule())
                            .overlay(Capsule().stroke(Color.black, lineWidth: 1))
                            .foregroundStyle(.black)
                            .position(x: 16 + pill.x * max(screen.width, 1), y: 9 + pill.y * max(screen.height, 1))
                            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("songs"))
                                .onChanged { value in move(pill, to: value.location, screen: screen) }
                                .onEnded { value in
                                    if !screen.contains(value.location) { remove(pill.id) }
                                })
                            .accessibilityLabel("\(pill.note) pill, drag to move or off-screen to remove")
                    }
                    Text("Page \(min(safePage + 1, pages.count)) / \(pages.count)")
                        .font(.caption.weight(.heavy))
                        .foregroundStyle(.black.opacity(0.45))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                        .padding(10)
                }
                .background(Color.white, in: RoundedRectangle(cornerRadius: 26))
                .padding(12)
                .preference(key: PhoneFrameKey.self, value: screen)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onPreferenceChange(PhoneFrameKey.self) { phone = $0 }
    }

    private func songTitle(_ note: Note) -> String {
        Songs.draft(title: note.title, body: store.currentBody(note.id)).title
    }

    private func loadSelected() {
        let id = selected ?? notes.first?.id
        selected = id
        guard let id, loaded != id, let note = store.note(id) else { return }
        let draft = Songs.draft(title: note.title, body: store.currentBody(id))
        loaded = id
        title = draft.title
        lyrics = draft.lyrics
        fields = draft.fields
        page = 0
    }

    private func save() {
        guard let selected else { return }
        let draft = Songs.Draft(title: title, lyrics: lyrics, fields: fields)
        store.replaceBody(selected, with: Songs.body(draft))
    }

    private func create() {
        let sort = (notes.map { Songs.draft(title: $0.title, body: store.currentBody($0.id)).fields.sort }.max() ?? -1) + 1
        let draft = Songs.Draft(title: "Untitled song", lyrics: "", fields: Songs.Fields(sort: sort))
        guard let id = store.createNamed(in: folder, body: Songs.body(draft), name: "Untitled song") else { return }
        loaded = nil
        selected = id
    }

    private func moveSong(onto target: UUID) {
        guard let draggingSong, draggingSong != target else { return }
        var rows = notes
        guard let from = rows.firstIndex(where: { $0.id == draggingSong }), let to = rows.firstIndex(where: { $0.id == target }) else { return }
        let row = rows.remove(at: from)
        rows.insert(row, at: to)
        for (index, note) in rows.enumerated() {
            var draft = Songs.draft(title: note.title, body: store.currentBody(note.id))
            guard draft.fields.sort != index else { continue }
            draft.fields.sort = index
            if note.id == selected { fields.sort = index }
            store.replaceBody(note.id, with: Songs.body(draft))
        }
        self.draggingSong = nil
    }

    private func wrap(_ marker: String) {
        lyrics += lyrics.isEmpty ? "\(marker)cue\(marker)" : " \(marker)cue\(marker)"
    }

    private func add(_ note: String, at point: CGPoint) {
        let local = CGPoint(x: point.x - phone.minX, y: point.y - phone.minY)
        let x = min(1, max(0, (local.x - 16) / max(phone.width, 1)))
        let y = min(1, max(0, (local.y - 9) / max(phone.height, 1)))
        var tabs = fields.tabs
        let placement = Songs.Placement(id: UUID().uuidString, note: note, x: x, y: y)
        if let index = tabs.pages.firstIndex(where: { $0.pageIndex == safePage }) {
            tabs.pages[index].notes.append(placement)
        } else {
            tabs.pages.append(Songs.Page(pageIndex: safePage, notes: [placement]))
            tabs.pages.sort { $0.pageIndex < $1.pageIndex }
        }
        fields.tabs = tabs
    }

    private func move(_ pill: Songs.Placement, to point: CGPoint, screen: CGRect) {
        let x = min(1, max(0, (point.x - screen.minX - 16) / max(screen.width, 1)))
        let y = min(1, max(0, (point.y - screen.minY - 9) / max(screen.height, 1)))
        guard let pageIndex = fields.tabs.pages.firstIndex(where: { $0.pageIndex == safePage }),
              let noteIndex = fields.tabs.pages[pageIndex].notes.firstIndex(where: { $0.id == pill.id }) else { return }
        fields.tabs.pages[pageIndex].notes[noteIndex].x = x
        fields.tabs.pages[pageIndex].notes[noteIndex].y = y
    }

    private func remove(_ id: String) {
        guard let pageIndex = fields.tabs.pages.firstIndex(where: { $0.pageIndex == safePage }) else { return }
        fields.tabs.pages[pageIndex].notes.removeAll { $0.id == id }
    }
}

private struct SongRow: View {
    let index: Int
    let title: String
    let selected: Bool
    let onSelect: () -> Void
    let onDrag: () -> NSItemProvider
    let drop: () -> Void

    /// Song names fill the row: as large as its 36-point height allows, shrunk until they fit its width.
    @ScaledMetric(relativeTo: .title2) private var titleMax: CGFloat = 24
    private static let titleMin: CGFloat = 9

    var body: some View {
        HStack(spacing: 8) {
            Text("\(index)")
                .frame(width: 36, height: 36)
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [3])))
                .onDrag(onDrag)
            Button(action: onSelect) {
                Text(title)
                    .font(.system(size: titleMax, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(min(1, Self.titleMin / titleMax))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
        }
        .padding(6)
        .background(selected ? Color.primary.opacity(0.08) : Color.clear, in: RoundedRectangle(cornerRadius: 12))
        .onDrop(of: [UTType.text], isTargeted: nil) { providers in
            guard !providers.isEmpty else { return false }
            drop()
            return true
        }
    }
}

private struct PhoneFrameKey: PreferenceKey {
    static var defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) { value = nextValue() }
}
