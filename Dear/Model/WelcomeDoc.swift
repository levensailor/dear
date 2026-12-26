import SwiftUI
import WebKit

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
            .dearSectionBackground(theme.sidebarColor, pane: .editor)
            WelcomeHTML(html: page, background: theme.background)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .dearSectionBackground(theme.backgroundColor, pane: .editor)
    }

    private var page: String {
        let fragment = MarkdownHTML.fragment(WelcomeDoc.slice(markdown, device: device))
        func css(_ hex: String, _ fallback: String) -> String {
            hex.range(of: "^#[0-9A-Fa-f]{3,8}$", options: .regularExpression) != nil ? hex : fallback
        }
        return """
        <!DOCTYPE html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'">
        <style>
        html, body { margin: 0; background: \(css(theme.background, "#F4F4F0")); color: \(css(theme.text, "#111111")); }
        body { padding: 8px 22px 48px; font: 17px/1.45 -apple-system, system-ui, sans-serif; -webkit-font-smoothing: antialiased; }
        h1, h2, h3 { color: \(css(theme.heading, "#111111")); line-height: 1.15; }
        body > :first-child { margin-top: 0; }
        h1 { font-size: 2.2em; font-weight: 800; letter-spacing: -0.04em; margin: 0.15em 0 0.45em; }
        h2 { font-size: 1.35em; font-weight: 750; letter-spacing: -0.03em; margin: 1.4em 0 0.4em; }
        h3 { font-size: 1.12em; font-weight: 700; margin: 1.2em 0 0.3em; }
        p { margin: 0.55em 0 0.85em; }
        a { color: \(css(theme.link, "#9E0E0E")); }
        code { font-family: ui-monospace, Menlo, monospace; font-size: .92em; background: \(css(theme.codeBackground, "#E4E2DC")); color: \(css(theme.code, "#111111")); padding: .1em .3em; }
        </style></head><body>\(fragment)</body></html>
        """
    }
}

private struct WelcomeHTML: View {
    var html: String
    var background: String

    var body: some View {
        #if os(macOS)
        WelcomeWeb(html: html, background: background)
        #else
        WelcomeWeb(html: html, background: background)
        #endif
    }
}

#if os(macOS)
private struct WelcomeWeb: NSViewRepresentable {
    var html: String
    var background: String

    func makeCoordinator() -> WelcomeWebCoordinator { WelcomeWebCoordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let view = configured(context.coordinator)
        context.coordinator.html = html
        view.loadHTMLString(html, baseURL: nil)
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        view.underPageBackgroundColor = PlatformColor(hex: background)
        guard context.coordinator.html != html else { return }
        context.coordinator.html = html
        view.loadHTMLString(html, baseURL: nil)
    }

    private func configured(_ coordinator: WelcomeWebCoordinator) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = coordinator
        view.underPageBackgroundColor = PlatformColor(hex: background)
        return view
    }
}
#else
private struct WelcomeWeb: UIViewRepresentable {
    var html: String
    var background: String

    func makeCoordinator() -> WelcomeWebCoordinator { WelcomeWebCoordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.underPageBackgroundColor = PlatformColor(hex: background)
        view.isOpaque = true
        context.coordinator.html = html
        view.loadHTMLString(html, baseURL: nil)
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        view.underPageBackgroundColor = PlatformColor(hex: background)
        guard context.coordinator.html != html else { return }
        context.coordinator.html = html
        view.loadHTMLString(html, baseURL: nil)
    }
}
#endif

private final class WelcomeWebCoordinator: NSObject, WKNavigationDelegate {
    var html = ""

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        guard action.navigationType == .linkActivated, let url = action.request.url,
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" || scheme == "mailto" else {
            decisionHandler(action.navigationType == .other ? .allow : .cancel)
            return
        }
        decisionHandler(.cancel)
        #if os(macOS)
        NSWorkspace.shared.open(url)
        #else
        UIApplication.shared.open(url)
        #endif
    }
}
