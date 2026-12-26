import SwiftUI

/// Earlier versions of a note, with a preview and Restore.
struct VersionHistoryView: View {
    @Environment(NoteStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dearTheme) private var theme
    let noteID: UUID
    @State private var versions: [NoteHistory.Version] = []
    @State private var selected: NoteHistory.Version?
    @State private var preview = ""
    @State private var confirmRestore = false

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Version History")
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                    #if os(macOS)
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Restore This Version") { confirmRestore = true }.disabled(selected == nil)
                    }
                    #endif
                }
        }
        .onAppear {
            versions = store.history.versions(noteID)
            #if os(macOS)
            select(versions.first)
            #endif
        }
        .confirmationDialog("Restore this version?", isPresented: $confirmRestore) {
            Button("Restore") {
                guard selected != nil else { return }
                store.restoreVersion(noteID, text: preview)
                dismiss()
            }
        } message: {
            Text("The note's current text is saved as a version first, so you can switch back.")
        }
        #if os(macOS)
        .frame(width: 780, height: 540)
        #endif
    }

    @ViewBuilder private var content: some View {
        if versions.isEmpty {
            ContentUnavailableView("No Earlier Versions", systemImage: "clock.arrow.circlepath",
                                   description: Text("Dear keeps a version when you edit a note, at most every few minutes while you type, and before anything else changes it."))
        } else {
            #if os(macOS)
            HStack(spacing: 0) {
                List(versions, selection: Binding(get: { selected }, set: { select($0) })) { v in
                    row(v).tag(v)
                }
                .frame(width: 240)
                Divider()
                previewPane
            }
            #else
            List(versions) { v in
                NavigationLink {
                    previewPane
                        .onAppear { select(v) }
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Restore") { select(v); confirmRestore = true } } }
                } label: { row(v) }
            }
            #endif
        }
    }

    private func row(_ v: NoteHistory.Version) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(v.date.formatted(date: .abbreviated, time: .shortened))
            Text(v.date.formatted(.relative(presentation: .named))).font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }

    private var previewPane: some View {
        ScrollView {
            Text(preview)
                .font(.system(.body, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
        }
        .dearSectionBackground(theme.backgroundColor, pane: .editor)
    }

    private func select(_ v: NoteHistory.Version?) {
        selected = v
        preview = v.map(store.history.text) ?? ""
    }
}
