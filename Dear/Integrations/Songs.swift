import SwiftUI
import UniformTypeIdentifiers

/// Songs kept as notes in a Songs folder, with cues, page breaks, and chord pills placed on an iPhone stage view.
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

extension Songs {
    /// The web board's chord pill, ink, and warning colors.
    static let paper = Color(hex: "FFFAF2")
    static let ink = Color(hex: "111111")
    static let danger = Color(hex: "9D1717")
    static let pink = Color(red: 1, green: 45 / 255, blue: 130 / 255)
    static let green = Color(red: 52 / 255, green: 199 / 255, blue: 89 / 255)
    static let pill = CGSize(width: 32, height: 18)
}

/// The Songs board, laid out like the web: a song list, the lyrics editor, and the iPhone stage.
struct SongsBoard: View {
    @Environment(NoteStore.self) private var store
    @Environment(\.dearTheme) private var theme
    @Environment(\.dearChrome) private var chrome
    let folder: String
    @State private var selected: UUID?
    @State private var title = ""
    @State private var lyrics = ""
    @State private var selection: TextSelection?
    @State private var fields = Songs.Fields()
    @State private var page = 0
    @State private var loaded: UUID?
    @State private var loadedBody = ""
    @State private var screen = CGRect.zero
    @State private var ghost: (note: String, point: CGPoint)?
    @State private var moving: PillDrag?
    @State private var draggingSong: UUID?
    @State private var memo = NoteMemo<Songs.Draft>()

    private struct PillDrag { var id: String; var start: CGPoint; var off: Bool }

    private struct Song: Identifiable {
        let note: Note
        let draft: Songs.Draft
        var id: UUID { note.id }
    }

    /// Three columns once the editor keeps 240 points, as the web does above its 1100-pixel breakpoint.
    private static let wideWidth: CGFloat = 220 + 240 + 320 + 2 * 14 + 2 * 16
    /// The web stage's phone proportions, used when the board stacks.
    private static let phoneAspect: CGFloat = 286 / 658

    /// In song order, then by name, as the web lists them. Each song is decoded once per version of its note, because every
    /// letter typed in the lyrics redraws the board.
    private var songs: [Song] {
        let inFolder = store.ordered.filter { !$0.isTrashed && ($0.folder == folder || $0.folder.hasPrefix(folder + "/")) }
        let read = inFolder.map { note -> Song in
            let body = store.currentBody(note.id)
            return Song(note: note, draft: memo.value(for: note, body: body) { Songs.draft(title: note.title, body: body) })
        }
        return read.sorted { a, b in
            if a.draft.fields.sort != b.draft.fields.sort { return a.draft.fields.sort < b.draft.fields.sort }
            return a.draft.title.localizedCompare(b.draft.title) == .orderedAscending
        }
    }

    private var pages: [String] { Songs.pages(lyrics) }
    private var safePage: Int { min(page, max(pages.count - 1, 0)) }
    private var currentPage: String { pages.indices.contains(safePage) ? pages[safePage] : "" }
    private var lineCount: Int { currentPage.isEmpty ? 0 : currentPage.split(separator: "\n", omittingEmptySubsequences: false).count }
    private var dense: Bool { lineCount > 28 || currentPage.count > 850 }
    private var placements: [Songs.Placement] { fields.tabs.pages.first { $0.pageIndex == safePage }?.notes ?? [] }
    private var selectedBody: String { selected.map { store.currentBody($0) } ?? "" }
    private var line: Color { theme.textColor.opacity(0.22) }
    private var muted: Color { theme.textColor.opacity(0.72) }

    var body: some View {
        let all = songs
        GeometryReader { geo in
            if geo.size.width >= Self.wideWidth {
                HStack(alignment: .top, spacing: 14) {
                    panel(fill: true) { list(all, scrolls: true) }.frame(width: 220)
                    panel(fill: true) { editor(lyricsHeight: nil) }
                    panel(fill: true) { stage(phoneWidth: nil) }.frame(width: 320)
                }
                .padding(16)
            } else {
                ScrollView {
                    VStack(spacing: 14) {
                        panel(fill: false) { list(all, scrolls: false) }
                        panel(fill: false) { editor(lyricsHeight: 280) }
                        panel(fill: false) { stage(phoneWidth: min(max(geo.size.width - 64, 160), 300)) }
                    }
                    .padding(16)
                }
            }
        }
        .foregroundStyle(theme.textColor)
        .dearSectionBackground(theme.backgroundColor, pane: .editor)
        .coordinateSpace(.named("songs"))
        .overlay { dragGhost }
        .onAppear(perform: loadSelected)
        .onChange(of: selected) { _, _ in loadSelected() }
        .onChange(of: selectedBody) { _, body in
            guard body != loadedBody else { return }
            loaded = nil
            loadSelected()
        }
        .onChange(of: all.map(\.id)) { _, ids in
            if selected == nil || !ids.contains(selected!) { selected = ids.first }
        }
    }

    private func panel<Content: View>(fill: Bool, @ViewBuilder _ content: () -> Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return content()
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: fill ? .infinity : nil, alignment: .topLeading)
            .background {
                if chrome.flat { Color.clear.designTile() }
                else { shape.fill(theme.backgroundColor).overlay(shape.strokeBorder(line, lineWidth: 1)) }
            }
    }

    // MARK: Song list

    @ViewBuilder private func list(_ songs: [Song], scrolls: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("SONGS").font(.system(size: 12, weight: .heavy)).tracking(0.96)
                Spacer()
                Button("New song", action: create).buttonStyle(SongsButtonStyle())
            }
            if songs.isEmpty {
                Text("No songs yet. Create the first one to shape pages for the iPhone.")
                    .font(.system(size: 13))
                    .foregroundStyle(muted)
                    .padding(.top, 8)
            } else if scrolls {
                ScrollView { rows(songs) }.scrollIndicators(.never)
            } else {
                rows(songs)
            }
        }
    }

    private func rows(_ songs: [Song]) -> some View {
        VStack(spacing: 8) {
            ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                SongRow(index: index + 1, title: song.draft.title, selected: selected == song.id) {
                    selected = song.id
                } onDrag: {
                    draggingSong = song.id
                    return NSItemProvider(object: song.id.uuidString as NSString)
                } drop: {
                    moveSong(onto: song.id)
                }
            }
        }
    }

    // MARK: Editor

    private func editor(lyricsHeight: CGFloat?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            TextField("Untitled song", text: $title)
                .font(.system(size: 28, weight: .heavy))
                .textFieldStyle(.plain)
                .padding(.top, 4)
                .padding(.bottom, 8)
                .overlay(alignment: .bottom) { Rectangle().fill(line).frame(height: 2) }
                .padding(.bottom, 12)
                .accessibilityLabel("Song title")
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 8) {
                    cues.fixedSize()
                    Spacer(minLength: 0)
                    notePalette.frame(width: 211)
                }
                VStack(alignment: .leading, spacing: 8) {
                    SongsWrap(spacing: 8) { cueButtons }
                    notePalette.frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .padding(.bottom, 16)
            TextEditor(text: $lyrics, selection: $selection)
                .font(.system(size: 15, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(12)
                .frame(height: lyricsHeight)
                .frame(maxHeight: lyricsHeight == nil ? .infinity : nil)
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(line, lineWidth: 1))
                .accessibilityLabel("Lyrics")
            HStack {
                if let selected {
                    Button("Delete song", role: .destructive) { store.trash(selected); self.selected = nil }
                        .buttonStyle(SongsButtonStyle(tint: .danger))
                }
                Spacer()
                Button("Save lyrics", action: save).buttonStyle(SongsButtonStyle(primary: true)).disabled(selected == nil)
            }
            .padding(.top, 10)
        }
    }

    private var cues: some View { HStack(spacing: 8) { cueButtons } }

    @ViewBuilder private var cueButtons: some View {
        Button("Pink cue") { wrap("**") }.buttonStyle(SongsButtonStyle(tint: .pink))
        Button("Green cue") { wrap("~~") }.buttonStyle(SongsButtonStyle(tint: .green))
        Button("Auto add page breaks") { lyrics = Songs.autoBreak(lyrics); page = 0 }.buttonStyle(SongsButtonStyle())
    }

    private var notePalette: some View {
        SongsWrap(spacing: 6, alignment: .trailing) {
            ForEach(Songs.notes, id: \.self) { note in
                SongPill(note: note)
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("songs"))
                        .onChanged { ghost = (note, $0.location) }
                        .onEnded { value in
                            if screen.contains(value.location) { add(note, at: value.location) }
                            ghost = nil
                        })
                    .accessibilityLabel("Add \(note) to page \(safePage + 1)")
            }
        }
    }

    @ViewBuilder private var dragGhost: some View {
        if let ghost {
            SongPill(note: ghost.note).position(ghost.point).allowsHitTesting(false)
        }
    }

    // MARK: Stage

    private func stage(phoneWidth: CGFloat?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            phone
                .frame(width: phoneWidth, height: phoneWidth.map { $0 / Self.phoneAspect })
                .frame(maxWidth: .infinity, maxHeight: phoneWidth == nil ? .infinity : nil)
            HStack {
                Button("Previous") { page = max(0, safePage - 1) }.disabled(safePage == 0)
                Spacer()
                Button("Next") { page = min(pages.count - 1, safePage + 1) }.disabled(safePage >= pages.count - 1)
            }
            .buttonStyle(SongsButtonStyle())
            .padding(.top, 10)
            Text("\(lineCount) lines on this page\(dense ? ". This may be too dense for the iPhone stage view." : ". This should be readable if the lines stay short.")")
                .font(.system(size: 13, weight: dense ? .heavy : .regular))
                .foregroundStyle(dense ? Songs.danger : muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
        }
    }

    private var phone: some View {
        let shell = RoundedRectangle(cornerRadius: 36, style: .continuous)
        let glass = RoundedRectangle(cornerRadius: 26, style: .continuous)
        return GeometryReader { geo in
            let frame = geo.frame(in: .named("songs"))
            ZStack(alignment: .topLeading) {
                Text(Songs.styled(currentPage))
                    .font(.system(size: 13, weight: .heavy))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(12)
                ForEach(placements) { pill in placed(pill, in: geo.size) }
                Text("Page \(min(safePage + 1, pages.count)) / \(pages.count)")
                    .font(.system(size: 12, weight: .heavy))
                    .foregroundStyle(.black.opacity(0.45))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(.trailing, 12)
                    .padding(.bottom, 8)
            }
            .onAppear { screen = frame }
            .onChange(of: frame) { _, next in screen = next }
        }
        .background(Color.white, in: glass)
        .clipShape(glass)
        .padding(12)
        .background(Songs.ink, in: shell)
        .overlay(shell.strokeBorder(Color(hex: "050505"), lineWidth: 10))
    }

    private func placed(_ pill: Songs.Placement, in size: CGSize) -> some View {
        let look: SongPill.Look = moving?.id == pill.id ? (moving?.off == true ? .removing : .dragging) : .idle
        return SongPill(note: pill.note, look: look)
            .position(x: pill.x * size.width + Songs.pill.width / 2, y: pill.y * size.height + Songs.pill.height / 2)
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("songs"))
                .onChanged { value in
                    if moving?.id != pill.id {
                        moving = PillDrag(id: pill.id, start: CGPoint(x: screen.minX + pill.x * screen.width + Songs.pill.width / 2,
                                                                      y: screen.minY + pill.y * screen.height + Songs.pill.height / 2), off: false)
                    }
                    guard let start = moving?.start else { return }
                    let over = screen.contains(value.location)
                    moving?.off = !over
                    if over { move(pill.id, to: CGPoint(x: start.x + value.translation.width, y: start.y + value.translation.height)) }
                }
                .onEnded { value in
                    if !screen.contains(value.location) { remove(pill.id) }
                    moving = nil
                })
            .accessibilityLabel("\(pill.note) pill, drag to move or off-screen to remove")
    }

    // MARK: Actions

    private func loadSelected() {
        let id = selected ?? songs.first?.id
        selected = id
        guard let id, loaded != id, let note = store.note(id) else { return }
        let body = store.currentBody(id)
        let draft = Songs.draft(title: note.title, body: body)
        loaded = id
        loadedBody = body
        title = draft.title
        lyrics = draft.lyrics
        fields = draft.fields
        selection = nil
        page = 0
    }

    private func save() {
        guard let selected else { return }
        fields.tabs.pages.removeAll { $0.pageIndex >= pages.count }
        let body = Songs.body(Songs.Draft(title: title, lyrics: lyrics, fields: fields))
        loadedBody = body
        store.replaceBody(selected, with: body)
    }

    private func create() {
        let sort = (songs.map { $0.draft.fields.sort }.max() ?? -1) + 1
        let draft = Songs.Draft(title: "Untitled song", lyrics: "", fields: Songs.Fields(sort: sort))
        guard let id = store.createNamed(in: folder, body: Songs.body(draft), name: "Untitled song") else { return }
        loaded = nil
        selected = id
    }

    private func moveSong(onto target: UUID) {
        guard let draggingSong, draggingSong != target else { return }
        var rows = songs
        guard let from = rows.firstIndex(where: { $0.id == draggingSong }), let to = rows.firstIndex(where: { $0.id == target }) else { return }
        let row = rows.remove(at: from)
        rows.insert(row, at: to)
        for (index, song) in rows.enumerated() {
            var draft = song.draft
            guard draft.fields.sort != index else { continue }
            draft.fields.sort = index
            if song.id == selected { fields.sort = index }
            store.replaceBody(song.id, with: Songs.body(draft))
        }
        self.draggingSong = nil
    }

    /// Wraps the selected lyrics in a cue marker, or unwraps them when they already carry it.
    private func wrap(_ marker: String) {
        guard case .selection(let range)? = selection?.indices, !range.isEmpty,
              range.lowerBound >= lyrics.startIndex, range.upperBound <= lyrics.endIndex else { return }
        let picked = String(lyrics[range])
        let wrapped = picked.count >= marker.count * 2 && picked.hasPrefix(marker) && picked.hasSuffix(marker)
        let replacement = wrapped ? String(picked.dropFirst(marker.count).dropLast(marker.count)) : marker + picked + marker
        let start = lyrics.distance(from: lyrics.startIndex, to: range.lowerBound)
        lyrics.replaceSubrange(range, with: replacement)
        let lower = lyrics.index(lyrics.startIndex, offsetBy: start)
        selection = TextSelection(range: lower..<lyrics.index(lower, offsetBy: replacement.count))
    }

    /// A pill's top-left corner as a fraction of the screen, kept fully on the screen.
    private func normalized(_ center: CGPoint) -> (x: Double, y: Double) {
        let maxX = max(screen.width - Songs.pill.width, 1)
        let maxY = max(screen.height - Songs.pill.height, 1)
        let x = min(maxX, max(0, center.x - screen.minX - Songs.pill.width / 2))
        let y = min(maxY, max(0, center.y - screen.minY - Songs.pill.height / 2))
        return (x / max(screen.width, 1), y / max(screen.height, 1))
    }

    private func add(_ note: String, at point: CGPoint) {
        let spot = normalized(point)
        let placement = Songs.Placement(id: UUID().uuidString, note: note, x: spot.x, y: spot.y)
        if let index = fields.tabs.pages.firstIndex(where: { $0.pageIndex == safePage }) {
            fields.tabs.pages[index].notes.append(placement)
        } else {
            fields.tabs.pages.append(Songs.Page(pageIndex: safePage, notes: [placement]))
            fields.tabs.pages.sort { $0.pageIndex < $1.pageIndex }
        }
    }

    private func move(_ id: String, to center: CGPoint) {
        let spot = normalized(center)
        guard let pageIndex = fields.tabs.pages.firstIndex(where: { $0.pageIndex == safePage }),
              let noteIndex = fields.tabs.pages[pageIndex].notes.firstIndex(where: { $0.id == id }) else { return }
        fields.tabs.pages[pageIndex].notes[noteIndex].x = spot.x
        fields.tabs.pages[pageIndex].notes[noteIndex].y = spot.y
    }

    private func remove(_ id: String) {
        guard let pageIndex = fields.tabs.pages.firstIndex(where: { $0.pageIndex == safePage }) else { return }
        fields.tabs.pages[pageIndex].notes.removeAll { $0.id == id }
    }
}

/// The web board's capsule buttons.
private struct SongsButtonStyle: ButtonStyle {
    enum Tint { case plain, pink, green, danger }
    var tint: Tint = .plain
    var primary = false
    @Environment(\.dearChrome) private var chrome
    @Environment(\.dearTheme) private var theme
    @Environment(\.isEnabled) private var enabled

    @ViewBuilder func makeBody(configuration: Configuration) -> some View {
        if chrome.flat && tint == .plain {
            configuration.label
                .font(.system(size: 12.3, weight: .semibold))
                .designButtonFace(primary: primary, pressed: configuration.isPressed)
        } else {
            capsule(configuration)
        }
    }

    private func capsule(_ configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.3, weight: .semibold))
            .foregroundStyle(tint == .danger ? Color.white : theme.textColor)
            .padding(.horizontal, 11.25)
            .padding(.vertical, 5.7)
            .frame(minHeight: 30)
            .background(fill, in: Capsule())
            .overlay(Capsule().strokeBorder(tint == .danger ? Songs.danger : theme.textColor.opacity(0.14), lineWidth: 1))
            .contentShape(Capsule())
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.45)
    }

    private var fill: Color {
        switch tint {
        case .plain: theme.backgroundColor.opacity(0.72)
        case .pink: Songs.pink.opacity(0.16)
        case .green: Songs.green.opacity(0.18)
        case .danger: Songs.danger
        }
    }
}

/// A chord pill: in the palette, on the stage, and under the pointer while it is dragged.
private struct SongPill: View {
    enum Look { case idle, dragging, removing }
    let note: String
    var look: Look = .idle

    var body: some View {
        let removing = look == .removing
        Text(note)
            .font(.system(size: 10, weight: .heavy))
            .foregroundStyle(removing ? Songs.danger : Songs.ink)
            .padding(.horizontal, 6)
            .frame(minWidth: Songs.pill.width, minHeight: Songs.pill.height, maxHeight: Songs.pill.height)
            .background(removing ? Songs.danger.opacity(0.18) : Songs.paper, in: Capsule())
            .overlay(Capsule().strokeBorder(removing ? Songs.danger : Songs.ink, lineWidth: 1.25))
            .shadow(color: .black.opacity(look == .dragging ? 0.18 : 0), radius: 8, y: 6)
            .fixedSize()
    }
}

/// Lays children out in rows, wrapping at the offered width, aligned to the leading or trailing edge.
private struct SongsWrap: Layout {
    var spacing: CGFloat = 8
    var alignment: HorizontalAlignment = .leading

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let lines = rows(subviews, width: proposal.width ?? .infinity)
        let width = lines.map(\.width).max() ?? 0
        let height = lines.map(\.height).reduce(0, +) + spacing * CGFloat(max(lines.count - 1, 0))
        return CGSize(width: proposal.width.map { min($0, width) } ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(subviews, width: bounds.width) {
            var x = alignment == .trailing ? bounds.maxX - row.width : bounds.minX
            for index in row.items {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private func rows(_ subviews: Subviews, width: CGFloat) -> [(items: [Int], width: CGFloat, height: CGFloat)] {
        var rows: [(items: [Int], width: CGFloat, height: CGFloat)] = []
        var current: (items: [Int], width: CGFloat, height: CGFloat) = ([], 0, 0)
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let next = current.items.isEmpty ? size.width : current.width + spacing + size.width
            if !current.items.isEmpty && next > width {
                rows.append(current)
                current = ([index], size.width, size.height)
            } else {
                current = (current.items + [index], next, max(current.height, size.height))
            }
        }
        if !current.items.isEmpty { rows.append(current) }
        return rows
    }
}

/// A numbered row to drag by, and the song's name centered in a slightly rounded row that it fills.
private struct SongRow: View {
    @Environment(\.dearTheme) private var theme
    @Environment(\.dearChrome) private var chrome
    let index: Int
    let title: String
    let selected: Bool
    let onSelect: () -> Void
    let onDrag: () -> NSItemProvider
    let drop: () -> Void

    /// Same as the web row: 30 points tall, names as large as 20 points and shrunk until they fit its width.
    @ScaledMetric(relativeTo: .title3) private var titleMax: CGFloat = 20
    private static let titleMin: CGFloat = 9
    /// Matches the rest of the app: Liquid Glass rows use 8 points, and each design system keeps its own row radius.
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: chrome.geometry.row, style: .continuous) }

    var body: some View {
        HStack(spacing: 8) {
            Text("\(index)")
                .font(.system(size: 12.3, weight: .semibold))
                .frame(width: 42, height: 30)
                .background(theme.backgroundColor.opacity(0.72), in: shape)
                .overlay(shape.strokeBorder(theme.textColor.opacity(0.14), lineWidth: 1))
                .contentShape(shape)
                .onDrag(onDrag)
                .accessibilityLabel("Drag \(title) to reorder")
            Button(action: onSelect) {
                Text(title)
                    .font(.system(size: titleMax, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(min(1, Self.titleMin / titleMax))
                    .padding(.horizontal, 11.25)
                    .frame(maxWidth: .infinity, minHeight: 30, maxHeight: 30)
                    .background(theme.backgroundColor.opacity(0.72), in: shape)
                    .overlay(shape.strokeBorder(selected ? theme.textColor : theme.textColor.opacity(0.14), lineWidth: selected ? 2 : 1))
                    .contentShape(shape)
            }
            .buttonStyle(.plain)
        }
        .onDrop(of: [UTType.text], isTargeted: nil) { providers in
            guard !providers.isEmpty else { return false }
            drop()
            return true
        }
    }
}
