import SwiftUI

/// A Mind Map integration fills the middle and right panes. Its maps are browser-style tabs above the canvas, each
/// titled by its map name, so the middle column never lists them.
struct MindMapTabsView: View {
    @Environment(NoteStore.self) private var store
    @Environment(\.dearTheme) private var theme
    @Environment(\.dearChrome) private var chrome
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let folder: String

    @State private var selectedID: UUID?
    /// A map just added with +, whose name opens for typing once it shows.
    @State private var editRootID: UUID?
    @State private var closing: MindMap.Tab?
    @State private var renamingID: UUID?
    @State private var renameDraft = ""
    @State private var hoveredID: UUID?
    @State private var dropTargetID: UUID?
    @State private var undoTab: MindMap.Tab?
    @State private var undoTask: Task<Void, Never>?
    @FocusState private var renameFocused: Bool

    private static let tabWidth: CGFloat = 168
    private static let fade: CGFloat = 14
    private static let undoSeconds = 6

    private var top: String { MindMap.topFolder(folder) }
    private var selectionKey: String { "MindMapTab.\(top)" }

    var body: some View {
        let tabs = MindMap.tabs(in: folder, store: store)
        let closed = MindMap.closedTabs(in: folder, store: store)
        let current = currentTab(tabs)
        VStack(spacing: 0) {
            tabBar(tabs, closed: closed, current: current)
            if let current {
                MindMapBoardView(noteID: current.id, editRoot: editRootID == current.id, onEditRoot: { editRootID = nil })
                    .id(current.id)
            } else {
                emptyState(closed)
            }
        }
        .dearSectionBackground(theme.backgroundColor, pane: .editor)
        .background { shortcuts(tabs, closed: closed, current: current) }
        .overlay(alignment: .bottom) { undoToast }
        .confirmationDialog(closing.map { "Close “\($0.doc.name)”?" } ?? "", isPresented: Binding(get: { closing != nil }, set: { if !$0 { closing = nil } }),
                            titleVisibility: .visible, presenting: closing) { tab in
            Button("Close Map", role: .destructive) { close(tab, in: tabs) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("The map and its branches move to the Trash on every device. Reopen it from the tab bar or restore it from the Trash.")
        }
        .onAppear { selectedID = UserDefaults.standard.string(forKey: selectionKey).flatMap(UUID.init(uuidString:)) }
        .onChange(of: folder) { _, _ in
            selectedID = UserDefaults.standard.string(forKey: selectionKey).flatMap(UUID.init(uuidString:))
            renamingID = nil
            editRootID = nil
        }
    }

    /// The remembered tab while it is open, otherwise the first one.
    private func currentTab(_ tabs: [MindMap.Tab]) -> MindMap.Tab? {
        tabs.first { $0.id == selectedID } ?? tabs.first
    }

    // MARK: Tab Bar

    private func tabBar(_ tabs: [MindMap.Tab], closed: [MindMap.Tab], current: MindMap.Tab?) -> some View {
        HStack(spacing: 4) {
            ScrollViewReader { reader in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 2) {
                        ForEach(Array(tabs.enumerated()), id: \.element.id) { index, tab in
                            tabView(tab, index: index, tabs: tabs, selected: tab.id == current?.id).id(tab.id)
                        }
                    }
                    .padding(.horizontal, Self.fade)
                }
                .mask {
                    HStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing).frame(width: Self.fade)
                        Rectangle()
                        LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: Self.fade)
                    }
                }
                .onChange(of: current?.id) { _, id in
                    guard let id else { return }
                    if reduceMotion { reader.scrollTo(id) } else { withAnimation(.easeOut(duration: 0.2)) { reader.scrollTo(id) } }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Mind maps")
            #if os(iOS)
            .accessibilityAddTraits(.isTabBar)
            #endif
            Button { newTab(tabs) } label: {
                Image(systemName: "plus").font(.system(size: 13, weight: .semibold)).frame(width: 28, height: 28).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(theme.textColor)
            .help("New Map (⌘T)")
            .accessibilityLabel("New map")
            .dropDestination(for: String.self) { items, _ in
                move(items.first, to: tabs.count, in: tabs)
            }
            if !closed.isEmpty {
                Menu {
                    ForEach(closed) { tab in
                        Button(tab.doc.name) { reopen(tab) }
                    }
                } label: {
                    Image(systemName: "clock.arrow.circlepath")
                }
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Reopen Closed Map (⇧⌘T)")
                .accessibilityLabel("Reopen closed map")
            }
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 8)
        .padding(.top, 8)
        .overlay(alignment: .bottom) { Rectangle().fill(theme.textColor.opacity(0.12)).frame(height: 1) }
    }

    private func tabView(_ tab: MindMap.Tab, index: Int, tabs: [MindMap.Tab], selected: Bool) -> some View {
        let radius = chrome.geometry.row
        let shape = UnevenRoundedRectangle(topLeadingRadius: radius, topTrailingRadius: radius)
        let fill = selected ? theme.backgroundColor : theme.textColor.opacity(dropTargetID == tab.id ? 0.14 : 0.05)
        return tabContent(tab, selected: selected)
            .padding(.leading, 12)
            .padding(.trailing, 6)
            .frame(width: Self.tabWidth, height: 30)
            .background(shape.fill(fill))
            .overlay(shape.stroke(theme.textColor.opacity(selected ? 0.16 : 0.08), lineWidth: 1))
            .designTab(active: selected)
            .overlay(alignment: .leading) {
                if dropTargetID == tab.id { Rectangle().fill(theme.accentInk).frame(width: 2) }
            }
            #if os(macOS)
            .onHover { hovering in
                if hovering { hoveredID = tab.id } else if hoveredID == tab.id { hoveredID = nil }
            }
            #endif
            .draggable(tab.id.uuidString) { dragPreview(tab.doc.name) }
            .dropDestination(for: String.self) { items, _ in
                move(items.first, to: index, in: tabs)
            } isTargeted: { targeted in
                if targeted { dropTargetID = tab.id } else if dropTargetID == tab.id { dropTargetID = nil }
            }
            .contextMenu { tabMenu(tab, index: index, tabs: tabs) }
            .modifier(TabAccessibility(name: tab.doc.name, index: index, count: tabs.count, selected: selected,
                                       select: { select(tab.id) }, rename: { startRename(tab) },
                                       moveLeft: { reorder(tab.id, to: index - 1, in: tabs) },
                                       moveRight: { reorder(tab.id, to: index + 1, in: tabs) },
                                       close: { closing = tab }))
    }

    private func dragPreview(_ name: String) -> some View {
        Text(name).font(.system(size: 12, weight: .semibold)).padding(.horizontal, 12).padding(.vertical, 6)
            .background(theme.backgroundColor, in: RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder private func tabMenu(_ tab: MindMap.Tab, index: Int, tabs: [MindMap.Tab]) -> some View {
        Button("Rename") { startRename(tab) }
        Button("Move Left") { reorder(tab.id, to: index - 1, in: tabs) }.disabled(index == 0)
        Button("Move Right") { reorder(tab.id, to: index + 1, in: tabs) }.disabled(index == tabs.count - 1)
        Divider()
        Button("Close Map…", role: .destructive) { closing = tab }
    }

    private func tabContent(_ tab: MindMap.Tab, selected: Bool) -> some View {
        let name = tab.doc.name
        #if os(macOS)
        let showClose = hoveredID == tab.id
        #else
        let showClose = selected
        #endif
        return HStack(spacing: 4) {
            if renamingID == tab.id {
                TextField("Map name", text: $renameDraft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.textColor)
                    .focused($renameFocused)
                    .onSubmit { commitRename(tab) }
                    .onKeyPress(.escape) { renamingID = nil; return .handled }
                    .onChange(of: renameFocused) { _, focused in if !focused && renamingID == tab.id { commitRename(tab) } }
                    .onAppear { renameFocused = true }
            } else {
                Button { select(tab.id) } label: {
                    Text(name)
                        .font(.system(size: 12, weight: selected ? .semibold : .medium))
                        .foregroundStyle(selected ? theme.textColor : theme.secondaryColor)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .simultaneousGesture(TapGesture(count: 2).onEnded { startRename(tab) })
                .help(name)
            }
            Button { closing = tab } label: {
                Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).frame(width: 16, height: 16).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(theme.secondaryColor)
            .opacity(showClose ? 1 : 0)
            .disabled(!showClose)
            .accessibilityLabel("Close \(name)")
        }
    }

    private func emptyState(_ closed: [MindMap.Tab]) -> some View {
        VStack(spacing: 14) {
            FolderIconView(iconID: IntegrationKind.mindmap.icon, size: 34, lineWidth: 1.75)
                .foregroundStyle(theme.secondaryColor)
            Text("No maps open")
                .font(.headline)
                .foregroundStyle(theme.textColor)
            Button { newTab([]) } label: { Label("New Map", systemImage: "plus") }
                .designPrimaryButton()
            if let last = closed.first {
                Button("Reopen “\(last.doc.name)”") { reopen(last) }
                    .buttonStyle(.borderless)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private var undoToast: some View {
        if let tab = undoTab {
            HStack(spacing: 12) {
                Text("Closed “\(tab.doc.name)”").font(.callout).foregroundStyle(theme.textColor).lineLimit(1)
                Button("Undo") { reopen(tab) }.buttonStyle(.borderless)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(theme.backgroundColor, in: Capsule())
            .overlay(Capsule().stroke(theme.textColor.opacity(0.15), lineWidth: 1))
            .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
            .padding(.bottom, 60)
            .accessibilityElement(children: .contain)
        }
    }

    /// Menu-less keyboard commands while a map is showing. ⌘W closes the window, so closing a tab is ⇧⌘W.
    private func shortcuts(_ tabs: [MindMap.Tab], closed: [MindMap.Tab], current: MindMap.Tab?) -> some View {
        Group {
            Button("New Map") { newTab(tabs) }.keyboardShortcut("t", modifiers: .command)
            Button("Reopen Closed Map") { if let last = closed.first { reopen(last) } }.keyboardShortcut("t", modifiers: [.command, .shift])
            Button("Close Map") { closing = current }.keyboardShortcut("w", modifiers: [.command, .shift])
            Button("Next Map") { step(1, tabs: tabs, current: current) }.keyboardShortcut(.tab, modifiers: .control)
            Button("Previous Map") { step(-1, tabs: tabs, current: current) }.keyboardShortcut(.tab, modifiers: [.control, .shift])
            Button("Next Map") { step(1, tabs: tabs, current: current) }.keyboardShortcut("]", modifiers: [.command, .shift])
            Button("Previous Map") { step(-1, tabs: tabs, current: current) }.keyboardShortcut("[", modifiers: [.command, .shift])
            ForEach(1...9, id: \.self) { number in
                Button("Map \(number)") { jump(number, tabs: tabs) }
                    .keyboardShortcut(KeyEquivalent(Character(String(number))), modifiers: .command)
            }
        }
        .buttonStyle(.plain)
        .opacity(0)
        .frame(width: 0, height: 0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: Actions

    private func select(_ id: UUID) {
        selectedID = id
        UserDefaults.standard.set(id.uuidString, forKey: selectionKey)
    }

    private func step(_ direction: Int, tabs: [MindMap.Tab], current: MindMap.Tab?) {
        guard tabs.count > 1, let at = tabs.firstIndex(where: { $0.id == current?.id }) else { return }
        select(tabs[(at + direction + tabs.count) % tabs.count].id)
    }

    /// ⌘1 to ⌘8 pick that tab; ⌘9 picks the last, as browsers do.
    private func jump(_ number: Int, tabs: [MindMap.Tab]) {
        guard !tabs.isEmpty else { return }
        select(number == 9 ? tabs[tabs.count - 1].id : tabs[min(number, tabs.count) - 1].id)
    }

    /// A new map at the end, named Mind Map or the next free number, with its name open for typing.
    private func newTab(_ tabs: [MindMap.Tab]) {
        let name = MindMap.newMapName(taken: tabs.map(\.doc.name))
        let rank = MindMap.newTabRank(tabs.map { MindMap.TabEntry(id: $0.id.uuidString, rank: $0.doc.rank) })
        let body = MindMap.body(MindMap.Doc(name: name, version: 1, rank: rank))
        guard let id = store.createNamed(in: top, body: body, name: name) else { return }
        editRootID = id
        select(id)
    }

    private func startRename(_ tab: MindMap.Tab) {
        select(tab.id)
        renameDraft = tab.doc.name
        renamingID = tab.id
    }

    private func commitRename(_ tab: MindMap.Tab) {
        guard renamingID == tab.id else { return }
        renamingID = nil
        if let next = MindMap.rename(store.currentBody(tab.id), to: renameDraft) { store.replaceBody(tab.id, with: next) }
    }

    @discardableResult
    private func move(_ dropped: String?, to index: Int, in tabs: [MindMap.Tab]) -> Bool {
        dropTargetID = nil
        guard let dropped, let id = UUID(uuidString: dropped), let from = tabs.firstIndex(where: { $0.id == id }) else { return false }
        reorder(id, to: from < index ? index - 1 : index, in: tabs)
        return true
    }

    /// Saves the ranks that put the tab at `index`, so every device shows the new order.
    private func reorder(_ id: UUID, to index: Int, in tabs: [MindMap.Tab]) {
        let entries = tabs.map { MindMap.TabEntry(id: $0.id.uuidString, rank: $0.doc.rank) }
        for change in MindMap.reorderedTabs(entries, primary: MindMap.noteID(folder: top).uuidString, moving: id.uuidString, to: index) {
            guard let target = UUID(uuidString: change.id), let next = MindMap.reranked(store.currentBody(target), rank: change.rank) else { continue }
            store.replaceBody(target, with: next)
        }
    }

    /// Moves the map, and with it its nodes and connections, to the Trash, remembering this folder so it can come back.
    private func close(_ tab: MindMap.Tab, in tabs: [MindMap.Tab]) {
        closing = nil
        if tab.id == currentTab(tabs)?.id, let at = tabs.firstIndex(where: { $0.id == tab.id }) {
            let rest = tabs.filter { $0.id != tab.id }
            if !rest.isEmpty { select(rest[min(at, rest.count - 1)].id) }
        }
        if let body = MindMap.closed(store.currentBody(tab.id), home: top) { store.replaceBody(tab.id, with: body) }
        store.trash(tab.id)
        undoTask?.cancel()
        undoTab = tab
        undoTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(Self.undoSeconds))
            if !Task.isCancelled { undoTab = nil }
        }
    }

    private func reopen(_ tab: MindMap.Tab) {
        undoTask?.cancel()
        undoTab = nil
        store.restore(tab.id)
        select(tab.id)
    }
}

/// VoiceOver reads a tab as one selectable button with its place in the row, and offers every tab action by name.
private struct TabAccessibility: ViewModifier {
    let name: String
    let index: Int
    let count: Int
    let selected: Bool
    let select: () -> Void
    let rename: () -> Void
    let moveLeft: () -> Void
    let moveRight: () -> Void
    let close: () -> Void

    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(name)
            .accessibilityValue("Map \(index + 1) of \(count)")
            .accessibilityAddTraits(selected ? AccessibilityTraits([.isButton, .isSelected]) : AccessibilityTraits.isButton)
            .accessibilityAction(.default, select)
            .accessibilityAction(named: "Rename", rename)
            .accessibilityAction(named: "Move Left", moveLeft)
            .accessibilityAction(named: "Move Right", moveRight)
            .accessibilityAction(named: "Close Map", close)
    }
}
