import SwiftUI

/// Cmd-O: type part of a title, arrows to choose, Return to open, Cmd-Return to create a note with that title.
struct QuickOpenView: View {
    @Environment(NoteStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dearTheme) private var theme
    @Environment(\.dearChrome) private var chrome
    let open: (UUID) -> Void
    let create: (String) -> Void
    /// Text already typed when Quick Open appears, from a `dear://v1/search` link.
    var initialQuery = ""
    @State private var query = ""
    @State private var index = 0
    @FocusState private var focused: Bool

    private var results: [Note] {
        if query.trimmingCharacters(in: .whitespaces).isEmpty {
            let recent = store.recentlyOpened(limit: 20)
            return recent.isEmpty ? store.titleMatches("", limit: 20) : recent
        }
        return store.titleMatches(query, limit: 40)
    }

    var body: some View {
        let items = results
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(theme.secondaryColor)
                TextField("Open a note", text: $query, prompt: Text("Open a note by title"))
                    .font(.system(size: 22, weight: .bold))
                    .designField(focus: $focused, native: .plain)
                    .autocorrectionDisabled()
                    .onSubmit { choose(items) }
                    .onKeyPress(.downArrow) { index = min(index + 1, max(items.count - 1, 0)); return .handled }
                    .onKeyPress(.upArrow) { index = max(index - 1, 0); return .handled }
                    .onKeyPress(.escape) { dismiss(); return .handled }
                    .onKeyPress(.return, phases: .down) { press in
                        guard press.modifiers.contains(.command), !trimmed.isEmpty else { return .ignored }
                        dismiss(); create(trimmed); return .handled
                    }
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
            }
            .padding(14)
            Divider()
            ScrollViewReader { proxy in
                List {
                    if query.isEmpty && !items.isEmpty {
                        Text("[ RECENT ]").font(.system(size: 11, weight: .bold, design: .monospaced)).tracking(1.4).foregroundStyle(theme.accentInk)
                    }
                    ForEach(Array(items.enumerated()), id: \.element.id) { i, n in
                        let muted = chrome.inverseRows && i == index ? theme.backgroundColor : theme.secondaryColor
                        Button { dismiss(); open(n.id) } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(n.title).lineLimit(1)
                                    if !n.folder.isEmpty { Text(Gifts.displayPath(n.folder)).font(.caption).foregroundStyle(muted).lineLimit(1) }
                                }
                                Spacer()
                                if i == index { Image(systemName: "return").font(.caption).foregroundStyle(muted) }
                            }
                            .designRow(selected: i == index)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(!chrome.flat && i == index ? theme.accentColor.opacity(0.18) : Color.clear)
                        .id(n.id)
                    }
                    if !trimmed.isEmpty {
                        Button { dismiss(); create(trimmed) } label: {
                            Label("Create “\(trimmed)”", systemImage: "square.and.pencil")
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(theme.accentInk)
                        .help("⌘Return")
                    }
                }
                .scrollContentBackground(.hidden)
                .onChange(of: index) { _, i in if items.indices.contains(i) { proxy.scrollTo(items[i].id) } }
            }
        }
        .background(theme.backgroundColor)
        .onChange(of: query) { _, _ in index = 0 }
        .onAppear {
            if query.isEmpty { query = initialQuery }
            focused = true
        }
        #if os(macOS)
        .frame(width: 520, height: 420)
        #endif
    }

    private func choose(_ items: [Note]) {
        if items.indices.contains(index) {
            dismiss()
            open(items[index].id)
        } else if !query.trimmingCharacters(in: .whitespaces).isEmpty {
            dismiss()
            create(query.trimmingCharacters(in: .whitespaces))
        }
    }
}
