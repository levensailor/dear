import SwiftUI

enum WelcomeDoc {
    enum Device: String, CaseIterable, Identifiable {
        case macos, ios, web
        var id: String { rawValue }
        var title: String {
            switch self {
            case .macos: "macOS"
            case .ios: "iOS"
            case .web: "Web"
            }
        }
        static var current: Device {
            #if os(macOS)
            .macos
            #else
            .ios
            #endif
        }
    }

    static let markdown: String = load()

    /// Shared introduction plus one device. The other device sections stay in the note.
    static func slice(_ markdown: String, device: Device) -> String {
        let marker = "<!-- device: "
        var intro: [String] = []
        var sections: [String: [String]] = [:]
        var current: String?
        markdown.enumerateLines { line, _ in
            if line.hasPrefix(marker), line.hasSuffix(" -->") {
                let name = line.dropFirst(marker.count).dropLast(4).trimmingCharacters(in: .whitespaces)
                current = String(name)
                sections[String(name)] = []
                return
            }
            if let current {
                sections[current, default: []].append(line)
            } else {
                intro.append(line)
            }
        }
        let body = sections[device.rawValue] ?? []
        return (intro + body).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func load() -> String {
        let candidates = [
            Bundle.main.url(forResource: "welcome", withExtension: "md"),
            Bundle.main.url(forResource: "welcome", withExtension: "md", subdirectory: "shared"),
        ]
        for url in candidates.compactMap({ $0 }) {
            if let text = try? String(contentsOf: url, encoding: .utf8), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return text
            }
        }
        return "# Welcome to Dear\n\nThe welcome document was not in this build.\n"
    }
}

struct WelcomeGuide: View {
    @Environment(\.dearTheme) private var theme
    let markdown: String
    var onShowSource: (() -> Void)? = nil
    @State private var device = WelcomeDoc.Device.current

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Picker("Device", selection: $device) {
                    ForEach(WelcomeDoc.Device.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityLabel("Device")
                if let onShowSource {
                    Button("Show Markdown", action: onShowSource)
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(theme.sidebarColor)
            ScrollView {
                Text(attributed)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
                    .textSelection(.enabled)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(theme.backgroundColor)
    }

    private var attributed: AttributedString {
        let text = WelcomeDoc.slice(markdown, device: device)
        var options = AttributedString.MarkdownParsingOptions()
        options.interpretedSyntax = .full
        options.failurePolicy = .returnPartiallyParsedIfPossible
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}
