import SwiftUI

/// Settings rows for the five Optimize providers: paste a key, or sign in through the provider's own CLI on the Mac.
struct AIProviderSettings: View {
    @State private var drafts: [String: String] = [:]
    @State private var editing: String?
    @State private var note = ""
    @State private var tick = 0

    private let rows: [(id: String, title: String, hint: String, cli: String?)] = [
        ("anthropic", "Anthropic", "Paste a Claude Console API key. Sign in runs the Claude Code CLI.", "claude"),
        ("openai", "OpenAI", "Paste an OpenAI API key. Sign in runs Codex when it is installed.", "codex"),
        ("google", "Google", "Paste a Gemini API key from AI Studio. Sign in runs the Gemini CLI.", "gemini"),
        ("xai", "xAI", "Paste a Grok API key. Sign in runs Grok Build.", "grok"),
        ("cursor", "Cursor", "Paste a Cursor user API key. Sign in runs the Cursor agent CLI.", "agent"),
    ]

    var body: some View {
        ForEach(rows, id: \.id) { row in
            providerRow(row)
        }
        if !note.isEmpty {
            Text(note).font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func providerRow(_ row: (id: String, title: String, hint: String, cli: String?)) -> some View {
        let saved = AICredentialSync.key(row.id)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(row.title).font(.headline)
                Spacer()
                Text(saved.isEmpty ? "Not connected" : "Key saved")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if saved.isEmpty || editing == row.id {
                SecureField("Paste token", text: draft(row.id))
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("\(row.title) token")
                HStack {
                    Button("Save") { save(row.id) }
                        .disabled((drafts[row.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if !saved.isEmpty {
                        Button("Cancel") { editing = nil }
                    }
                    signInButton(row)
                }
            } else {
                HStack {
                    Text("••••••••").foregroundStyle(.secondary)
                    Spacer()
                    Button("Update") { editing = row.id; drafts[row.id] = "" }
                    Button("Revoke") { AICredentialSync.save("", provider: row.id); tick += 1 }
                    signInButton(row)
                }
            }
            Text(row.hint).font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .id("\(row.id)-\(tick)-\(AICredentialSync.revision)")
    }

    @ViewBuilder
    private func signInButton(_ row: (id: String, title: String, hint: String, cli: String?)) -> some View {
        #if os(macOS)
        if let cli = row.cli {
            Button("Sign in") { signIn(cli: cli, title: row.title) }
        }
        #endif
    }

    private func draft(_ id: String) -> Binding<String> {
        Binding(get: { drafts[id] ?? "" }, set: { drafts[id] = $0 })
    }

    private func save(_ id: String) {
        let value = (drafts[id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        AICredentialSync.save(value, provider: id)
        drafts[id] = ""
        editing = nil
        tick += 1
        note = "Saved the \(id) key."
    }

    #if os(macOS)
    private func signIn(cli: String, title: String) {
        guard PromptIdentities.which(cli) != nil else {
            note = "\(title) sign-in needs the \(cli) command on this Mac. Paste a token instead."
            return
        }
        let command: String
        switch cli {
        case "codex": command = "codex login"
        case "grok": command = "grok login"
        case "agent": command = "agent login"
        case "claude": command = "claude auth login"
        default: command = cli
        }
        let script = "tell application \"Terminal\" to do script \"\(command)\""
        var error: NSDictionary?
        NSAppleScript(source: script)?.executeAndReturnError(&error)
        note = error == nil ? "Finish \(title) sign-in in Terminal." : "Could not open Terminal for \(title) sign-in."
    }
    #endif
}
