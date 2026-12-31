import SwiftUI
#if canImport(AppKit)
import AppKit
#endif
#if canImport(UIKit)
import UIKit
#endif

/// One skill: the file editor on top and the skill folder at the bottom, the same layout as a repository.
struct SkillBrowserView: View {
    @Environment(NoteStore.self) private var store
    @Environment(IntegrationStore.self) private var integrations
    @Environment(\.dearTheme) private var theme
    let noteID: UUID
    @State private var folder = ""
    @State private var relative = "SKILL.md"
    @State private var fileID: UUID?

    var body: some View {
        GeometryReader { geo in
            let folderHeight = min(300, max(150, geo.size.height * 0.36))
            VStack(spacing: 0) {
                HStack {
                    Text(title)
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .lineLimit(1)
                    Spacer()
                    Text(relative)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(theme.secondaryColor)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
                if relative == "SKILL.md" {
                    let card = SkillCheck.card(id: noteID, title: store.note(noteID)?.title ?? "", body: store.currentBody(noteID), linkName: integrations.links[noteID]?.externalID)
                    SkillReviewPanel(lines: card.lines)
                }
                editor
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                files
                    .frame(height: folderHeight)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
        }
        .dearSectionBackground(theme.backgroundColor, pane: .editor)
        .task(id: noteID) {
            folder = ""
            relative = "SKILL.md"
            fileID = noteID
        }
    }

    private var title: String {
        let body = store.currentBody(noteID)
        return SkillsSync.field("name", in: body) ?? store.note(noteID)?.title ?? "Skill"
    }

    private var skill: Note? { store.note(noteID) }

    private var companions: [Note] {
        guard let skill else { return [] }
        return SkillFiles.companions(of: skill, body: store.currentBody(skill.id), in: store.notes).filter { !$0.isTrashed }
    }

    private var listed: [String] {
        ["SKILL.md"] + companions.map(SkillFiles.relativePath).filter { !$0.isEmpty }
    }

    @ViewBuilder private var editor: some View {
        let id = fileID ?? noteID
        let body = store.currentBody(id)
        if SkillFiles.isBinary(body) {
            if SkillFiles.isImage(relative), let data = SkillFiles.binaryData(body), let picture = fileImage(data) {
                ScrollView { picture.resizable().scaledToFit().padding(20).frame(maxWidth: .infinity) }
            } else {
                Text("This file can't be edited as text.")
                    .foregroundStyle(theme.secondaryColor)
                    .padding(20)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        } else {
            TextEditor(text: Binding(
                get: { store.currentBody(id) },
                set: { store.update(id, body: $0) }
            ))
            .font(.system(size: 15, design: .monospaced))
            .scrollContentBackground(.hidden)
            .padding(.horizontal, 14)
            .accessibilityLabel(relative == "SKILL.md" ? "Skill source" : "Skill file")
        }
    }

    private var files: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if !folder.isEmpty {
                    HStack(spacing: 6) {
                        Button("Root") { folder = "" }.buttonStyle(.plain)
                        ForEach(Array(folder.split(separator: "/").enumerated()), id: \.offset) { index, part in
                            Text("/").foregroundStyle(theme.secondaryColor)
                            Button(String(part)) { folder = folder.split(separator: "/").prefix(index + 1).joined(separator: "/") }
                                .buttonStyle(.plain)
                        }
                    }
                    .font(.system(size: 13, weight: .medium))
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 96, maximum: 140), spacing: 12)], spacing: 16) {
                    ForEach(SkillFiles.entries(files: listed, folder: folder), id: \.path) { entry in
                        Button { open(entry) } label: {
                            VStack(spacing: 6) {
                                Image(systemName: entry.directory ? "folder.fill" : "doc")
                                    .font(.system(size: 28))
                                    .foregroundStyle(entry.directory ? Color(hex: "4A90E2") : theme.secondaryColor)
                                Text(entry.name).font(.system(size: 12)).foregroundStyle(theme.textColor).lineLimit(2).multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(4)
                            .background(entry.path == relative ? theme.accentColor.opacity(0.14) : Color.clear)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .overlay(alignment: .top) { Rectangle().fill(theme.secondaryColor.opacity(0.35)).frame(height: 1) }
    }

    private func open(_ entry: (name: String, path: String, directory: Bool)) {
        if entry.directory { folder = entry.path; return }
        relative = entry.path
        let parent = (entry.path as NSString).deletingLastPathComponent
        folder = parent == "." ? "" : parent
        if entry.path == "SKILL.md" { fileID = noteID; return }
        fileID = companions.first { SkillFiles.relativePath($0) == entry.path }?.id
    }

    private func fileImage(_ data: Data) -> Image? {
        #if os(macOS)
        guard let image = NSImage(data: data) else { return nil }
        return Image(nsImage: image)
        #else
        guard let image = UIImage(data: data) else { return nil }
        return Image(uiImage: image)
        #endif
    }
}
