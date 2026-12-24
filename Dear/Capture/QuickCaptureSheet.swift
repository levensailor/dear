import SwiftUI

/// A blank note that saves to Inbox: opened by the Control Center and Lock Screen controls, widgets, and Shortcuts.
struct QuickCaptureSheet: View {
    @Environment(\.dearTheme) private var theme
    let save: (String) -> Void
    let cancel: () -> Void
    @State private var draft = ""
    @State private var saved = false
    @State private var recorder = VoiceRecorder()
    @FocusState private var focused: Bool

    private var text: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func submit() {
        guard !saved, !text.isEmpty, !recorder.isRecording, !recorder.isTranscribing else { return }
        saved = true
        save(draft)
    }

    private func toggleRecording() {
        if recorder.isRecording {
            Task {
                if let transcript = await recorder.stopAndTranscribe() {
                    if draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        draft = transcript
                    } else {
                        draft += "\n\n" + transcript
                    }
                }
            }
        } else {
            Task { await recorder.start() }
        }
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
            if let error = recorder.errorMessage {
                Text(error)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(.red)
            }
            HStack {
                Button("Cancel") {
                    recorder.cancel()
                    cancel()
                }
                .keyboardShortcut(.cancelAction)
                Button {
                    toggleRecording()
                } label: {
                    HStack(spacing: 6) {
                        if recorder.isTranscribing {
                            ProgressView()
                                .controlSize(.small)
                            Text("Transcribing…")
                        } else if recorder.isRecording {
                            Image(systemName: "stop.circle.fill")
                                .foregroundStyle(.red)
                            Text("Stop \(recorder.formattedElapsed)")
                        } else {
                            Image(systemName: "mic.fill")
                            Text("Record")
                        }
                    }
                }
                .disabled(recorder.isTranscribing || saved)
                Spacer()
                Button("Save note") { submit() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(text.isEmpty || saved || recorder.isRecording || recorder.isTranscribing)
            }
        }
        .padding(24)
        #if os(macOS)
        .frame(minWidth: 460)
        #endif
        .background(theme.backgroundColor)
        .onAppear { focused = true }
        .onDisappear { recorder.cancel() }
    }
}
