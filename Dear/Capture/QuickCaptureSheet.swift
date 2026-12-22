import SwiftUI

/// A blank note that saves to Inbox: opened by the Control Center and Lock Screen controls, widgets, and Shortcuts.
struct QuickCaptureSheet: View {
    @Environment(\.dearTheme) private var theme
    let save: (String) -> Void
    let cancel: () -> Void
    @State private var draft = ""
    @State private var saved = false
    @FocusState private var focused: Bool

    private var text: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func submit() {
        guard !saved, !text.isEmpty else { return }
        saved = true
        save(draft)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Quick capture")
                .font(.system(size: 32, weight: .black))
                .tracking(-1)
                .textCase(.uppercase)
            Text("Saves to \(NoteActions.inboxFolder). \(CaptureTitler.isAvailable ? "Apple Intelligence names the note." : "The first line names the note.")")
                .font(.system(size: 13, weight: .medium, design: .monospaced))
                .foregroundStyle(theme.secondaryColor)
            TextEditor(text: $draft)
                .scrollContentBackground(.hidden)
                .font(.system(size: 16, weight: .medium, design: .monospaced))
                .frame(minHeight: 160)
                .padding(8)
                .overlay(Rectangle().stroke(theme.textColor, lineWidth: 1))
                .focused($focused)
            HStack {
                Button("Cancel", action: cancel)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Save note") { submit() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(text.isEmpty || saved)
            }
        }
        .padding(24)
        #if os(macOS)
        .frame(minWidth: 460)
        #endif
        .background(theme.backgroundColor)
        .onAppear { focused = true }
    }
}
