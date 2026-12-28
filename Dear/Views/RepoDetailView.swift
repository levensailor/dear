import SwiftUI
import WebKit
#if canImport(AppKit)
import AppKit
#endif
#if canImport(UIKit)
import UIKit
#endif

private struct RepositorySurface: ViewModifier {
    @Environment(\.dearTheme) private var theme
    @Environment(\.dearChrome) private var chrome
    let selected: Bool

    func body(content: Content) -> some View {
        if chrome.flat {
            content.designTile(selected: selected)
                .contentShape(RoundedRectangle(cornerRadius: chrome.geometry.tile))
        } else {
            content.background(theme.backgroundColor)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(selected ? theme.accentColor : theme.secondaryColor.opacity(0.35), lineWidth: selected ? 2 : 1))
                .contentShape(RoundedRectangle(cornerRadius: 10))
        }
    }
}

struct RepoCard<MenuContent: View>: View {
    @Environment(\.dearTheme) private var theme
    @Environment(\.dearChrome) private var chrome
    @State private var hovering = false
    let title: String
    let detail: String
    let language: String?
    let stars: Int?
    let forks: Int?
    let visibility: String?
    let selected: Bool
    let open: () -> Void
    @ViewBuilder var menu: () -> MenuContent

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                Image(systemName: "book.closed")
                    .font(.system(size: 14))
                    .foregroundStyle(theme.secondaryColor)
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(chrome.flat ? theme.accentInk : link)
                    .underline(chrome == .brutalism || (chrome == .huggingface && hovering))
                    .lineLimit(1)
                Spacer(minLength: 8)
                if let visibility {
                    Text(visibility)
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .overlay(Capsule().stroke(theme.secondaryColor.opacity(0.6), lineWidth: 1))
                }
                menu()
            }
            if !detail.isEmpty {
                Text(detail)
                    .font(.system(size: 13))
                    .foregroundStyle(theme.secondaryColor)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 14) {
                if let language, !language.isEmpty {
                    HStack(spacing: 6) {
                        Circle().fill(Self.languageColor(language)).frame(width: 10, height: 10)
                        Text(language)
                    }
                }
                if let stars {
                    HStack(spacing: 4) {
                        Image(systemName: "star")
                        Text("\(stars)")
                    }
                }
                if let forks {
                    HStack(spacing: 4) {
                        Image(systemName: "tuningfork")
                        Text("\(forks)")
                    }
                }
            }
            .font(.system(size: 12))
            .foregroundStyle(theme.secondaryColor)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(RepositorySurface(selected: selected))
        .onHover { hovering = $0 }
        .onTapGesture(perform: open)
        .accessibilityAction(named: "Open \(title)", open)
    }

    private var link: Color { theme.isDark ? Color(hex: "58A6FF") : Color(hex: "0969DA") }

    private static func languageColor(_ name: String) -> Color {
        let hex: [String: String] = [
            "Python": "3572A5", "Swift": "F05138", "TypeScript": "3178C6", "JavaScript": "F1E05A",
            "Go": "00ADD8", "Rust": "DEA584", "Ruby": "701516", "Java": "B07219", "Kotlin": "A97BFF",
            "C": "555555", "C++": "F34B7D", "C#": "178600", "PHP": "4F5D95", "HTML": "E34C26",
            "CSS": "563D7C", "Shell": "89E051", "Dart": "00B4AB", "Vue": "41B883", "Scala": "C22D40",
            "Objective-C": "438EFF", "Jupyter Notebook": "DA5B0B", "Elixir": "6E4A7E", "Haskell": "5E5086",
        ]
        return Color(hex: hex[name] ?? "8B949E")
    }
}

struct RepoDetailView: View {
    @Environment(IntegrationStore.self) private var integrations
    @Environment(NoteStore.self) private var store
    @Environment(AppSettings.self) private var settings
    @Environment(\.dearTheme) private var theme
    @Environment(\.openURL) private var openURL
    let noteID: UUID
    @State private var overview: RepoOverview?
    @State private var entries: [RepoEntry] = []
    @State private var path = ""
    @State private var overviewError: String?
    @State private var entriesError: String?
    @State private var loadingOverview = true
    @State private var loadingEntries = true
    @State private var shownPath = ""
    @State private var shownName = ""
    @State private var shownText = ""
    @State private var shownImage: Data?
    @State private var shownKind: RepoFileKind = .empty
    @State private var shownMessage = "Choose a file."
    @State private var loadingFile = false
    @State private var fileToken = 0

    private enum RepoFileKind { case empty, markdown, text, image, binary }

    var body: some View {
        GeometryReader { geo in
            let folderHeight = min(300, max(150, geo.size.height * 0.36))
            VStack(spacing: 0) {
                if loadingOverview && overview == nil {
                    ProgressView("Opening repository…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                } else if let overviewError, overview == nil {
                    Text(overviewError).foregroundStyle(theme.secondaryColor).padding(32)
                } else if let overview {
                    header(overview)
                        .padding(.horizontal, 20)
                        .padding(.top, 16)
                        .padding(.bottom, 8)
                    editor
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    files
                        .frame(height: folderHeight)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
        }
        .dearSectionBackground(theme.backgroundColor, pane: .editor)
        .task(id: noteID) { await loadOverview() }
        .task(id: path) { await loadEntries() }
        .onAppear { store.editorNoteID = noteID }
        .onDisappear { if store.editorNoteID == noteID { store.editorNoteID = nil } }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !shownName.isEmpty {
                Text(shownName)
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundStyle(theme.secondaryColor)
                    .lineLimit(1)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 6)
            }
            ZStack {
                if loadingFile {
                    ProgressView("Opening \(shownName)…")
                } else if shownKind == .image, let shownImage, let image = fileImage(shownImage) {
                    ScrollView {
                        image.resizable().scaledToFit().padding(20).frame(maxWidth: .infinity)
                    }
                } else if let html = shownHTML {
                    RepoHTMLView(html: html, background: theme.background, onNavigate: followLink)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(shownMessage).foregroundStyle(theme.secondaryColor)
                        if shownKind == .binary, let url = githubBlobURL {
                            Button(overview?.blobPrefix.contains("/-/blob/") == true ? "Open on GitLab" : "Open on GitHub") { openURL(url) }.buttonStyle(.plain)
                                .foregroundStyle(theme.isDark ? Color(hex: "58A6FF") : Color(hex: "0969DA"))
                        }
                    }
                    .padding(.horizontal, 20)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func header(_ overview: RepoOverview) -> some View {
        let site = siteLink(homepage: overview.homepage, fallback: overview.htmlURL)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 16) {
                if let url = site.url {
                    Button { openURL(url) } label: {
                        Label(site.label, systemImage: "link")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(theme.isDark ? Color(hex: "58A6FF") : Color(hex: "0969DA"))
                }
                Label(count(overview.branchCount, "Branch", "Branches"), systemImage: "arrow.triangle.branch")
                Label(count(overview.tagCount, "Tag", "Tags"), systemImage: "tag")
                Spacer(minLength: 8)
                if !overview.releaseName.isEmpty {
                    Button { if let url = URL(string: overview.releaseURL) { openURL(url) } } label: {
                        HStack(spacing: 8) {
                            Text(overview.releaseName).lineLimit(1)
                            Text("Latest")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color(hex: "0969DA")))
                                .foregroundStyle(.white)
                            if let releaseDate = overview.releaseDate {
                                Text(Self.relative.localizedString(for: releaseDate, relativeTo: Date()))
                                    .foregroundStyle(theme.secondaryColor)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(theme.textColor)
            Rectangle().fill(theme.secondaryColor.opacity(0.35)).frame(height: 1)
        }
    }

    private var shownHTML: String? {
        guard !loadingFile else { return nil }
        let fragment: String
        switch shownKind {
        case .markdown:
            let directory = (shownPath as NSString).deletingLastPathComponent
            let folder = directory == "." ? "" : directory
            let rewritten = RepoSources.rewriteRepoMarkdown(shownText, directory: folder, rawBase: overview?.rawBase ?? "")
            fragment = inflateImages(MarkdownHTML.fragment(rewritten))
        case .text:
            fragment = MarkdownHTML.fragment(fenced(shownText))
        default:
            return nil
        }
        return page(fragment)
    }

    private func inflateImages(_ html: String) -> String {
        html.replacingOccurrences(of: #"<a href="([^"]+)" class="remote-image"[^>]*>(.*?)</a>"#, with: #"<img src="$1" alt="$2">"#, options: .regularExpression)
    }

    private func fenced(_ text: String) -> String {
        var longest = 0, count = 0
        for character in text {
            if character == "`" { count += 1; longest = max(longest, count) }
            else { count = 0 }
        }
        let fence = String(repeating: "`", count: max(3, longest + 1))
        return "\(fence)\n\(text)\n\(fence)\n"
    }

    private func page(_ fragment: String) -> String {
        let family: String
        switch settings.fontName {
        case "System", "": family = "-apple-system, system-ui, sans-serif"
        case "Mono": family = "ui-monospace, Menlo, monospace"
        case "Serif": family = "ui-serif, Georgia, serif"
        default:
            let cleaned = settings.fontName.filter { !"\'\"\\;{}<>".contains($0) }
            family = cleaned.isEmpty ? "-apple-system, system-ui, sans-serif" : "'\(cleaned)', -apple-system, system-ui, sans-serif"
        }
        let size = Int(settings.fontSize)
        let spacing = Int(settings.lineSpacing)
        return """
        <!DOCTYPE html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src https: data:; style-src 'unsafe-inline'">
        <style>
        html, body { margin: 0; background: transparent; color: \(css(theme.text, "#111111")); }
        body { padding: 4px 20px 40px; font-family: \(family); font-size: \(size)px; line-height: calc(1.35em + \(spacing)px); -webkit-font-smoothing: antialiased; }
        h1, h2, h3, h4, h5, h6 { color: \(css(theme.heading, "#111111")); line-height: 1.15; letter-spacing: -0.03em; margin: 1.1em 0 .45em; }
        body > :first-child { margin-top: 0; }
        h1 { font-size: 2em; } h2 { font-size: 1.45em; } h3 { font-size: 1.2em; }
        p, ul, ol, pre, table, blockquote { margin: 0 0 .9em; }
        a { color: \(css(theme.link, "#9E0E0E")); }
        code { font-family: ui-monospace, Menlo, monospace; font-size: .92em; background: \(css(theme.codeBackground, "#E4E2DC")); padding: .1em .3em; }
        pre { background: \(css(theme.codeBackground, "#E4E2DC")); padding: 12px 14px; overflow-x: auto; line-height: 1.45; }
        pre code { padding: 0; background: none; }
        blockquote { padding: 0 1em; border-left: 3px solid \(css(theme.accent, "#E61919")); color: \(css(theme.quote, "#3A3935")); }
        img { max-width: 100%; }
        table { border-collapse: collapse; }
        th, td { border: 1px solid \(css(theme.secondary, "#4A4844")); padding: 4px 10px; vertical-align: top; }
        ul, ol { padding-left: 1.6em; }
        </style></head><body>\(fragment)</body></html>
        """
    }

    private func css(_ hex: String, _ fallback: String) -> String {
        hex.range(of: "^#[0-9A-Fa-f]{3,8}$", options: .regularExpression) != nil ? hex : fallback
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

    private var githubBlobURL: URL? {
        guard let overview, !shownPath.isEmpty else { return nil }
        let encoded = shownPath.split(separator: "/").map { $0.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String($0) }.joined(separator: "/")
        return URL(string: overview.blobPrefix + "/" + encoded)
    }

    private var files: some View {
        ScrollView {
        VStack(alignment: .leading, spacing: 12) {
            if !path.isEmpty {
                HStack(spacing: 6) {
                    Button("Root") { path = "" }.buttonStyle(.plain)
                    ForEach(Array(path.split(separator: "/").enumerated()), id: \.offset) { index, part in
                        Text("/").foregroundStyle(theme.secondaryColor)
                        Button(String(part)) {
                            path = path.split(separator: "/").prefix(index + 1).joined(separator: "/")
                        }
                        .buttonStyle(.plain)
                    }
                }
                .font(.system(size: 13, weight: .medium))
            }
            if loadingEntries && entries.isEmpty {
                ProgressView()
            } else if let entriesError {
                Text(entriesError).foregroundStyle(theme.secondaryColor)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 96, maximum: 140), spacing: 12)], spacing: 16) {
                    ForEach(entries) { entry in
                        Button { open(entry) } label: {
                            VStack(spacing: 6) {
                                RepoFileIcon(entry: entry)
                                Text(entry.name)
                                    .font(.system(size: 12))
                                    .foregroundStyle(theme.textColor)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(4)
                            .background(entry.path == shownPath ? theme.accentColor.opacity(0.14) : Color.clear)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(entry.path == shownPath ? .isSelected : [])
                    }
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        }
        .overlay(alignment: .top) { Rectangle().fill(theme.secondaryColor.opacity(0.35)).frame(height: 1) }
    }

    private func open(_ entry: RepoEntry) {
        if entry.isDirectory { path = entry.path; return }
        openFile(entry.path, name: entry.name)
    }

    private func followLink(_ url: URL) {
        if url.host == "repo-file.dear" {
            let raw = String(url.path.dropFirst())
            let file = raw.removingPercentEncoding ?? raw
            if !file.isEmpty { openFile(file, name: (file as NSString).lastPathComponent) }
            return
        }
        if let scheme = url.scheme?.lowercased(), ["http", "https", "mailto"].contains(scheme) { openURL(url) }
    }

    private func openFile(_ filePath: String, name: String) {
        shownPath = filePath
        shownName = name
        shownImage = nil
        let parent = (filePath as NSString).deletingLastPathComponent
        let folder = parent == "." ? "" : parent
        if folder != path { path = folder }
        fileToken += 1
        let token = fileToken
        loadingFile = true
        Task {
            do {
                let blob = try await integrations.repoFile(for: noteID, path: filePath)
                guard token == fileToken else { return }
                apply(blob, name: name)
            } catch {
                guard token == fileToken else { return }
                shownKind = .empty
                shownText = ""
                shownMessage = error.localizedDescription
                loadingFile = false
            }
        }
    }

    private func apply(_ blob: RepoBlob, name: String) {
        loadingFile = false
        if let image = blob.image {
            shownImage = image
            shownText = ""
            shownKind = .image
            return
        }
        guard let text = blob.text else {
            shownKind = .binary
            shownText = ""
            shownMessage = "This file can't be shown here."
            return
        }
        shownText = text
        shownImage = nil
        let ext = (name as NSString).pathExtension.lowercased()
        shownKind = ["md", "markdown", "mdown", "mkd"].contains(ext) ? .markdown : .text
    }

    private func loadOverview() async {
        loadingOverview = true
        overviewError = nil
        path = ""
        shownPath = ""
        shownName = ""
        shownText = ""
        shownImage = nil
        shownKind = .empty
        fileToken += 1
        do {
            let loaded = try await integrations.repoOverview(for: noteID)
            overview = loaded
            if !loaded.readme.isEmpty {
                shownText = loaded.readme
                shownKind = .markdown
                shownName = "README"
            } else {
                shownMessage = "Choose a file."
            }
        } catch {
            overviewError = error.localizedDescription
        }
        loadingOverview = false
    }

    private func loadEntries() async {
        loadingEntries = true
        entriesError = nil
        do {
            let loaded = try await integrations.repoEntries(for: noteID, path: path)
            entries = loaded
            if path.isEmpty, shownPath.isEmpty, let readme = loaded.first(where: { !$0.isDirectory && $0.name.range(of: #"^readme(\.|$)"#, options: [.regularExpression, .caseInsensitive]) != nil }) {
                shownPath = readme.path
                shownName = readme.name
            }
        } catch {
            entriesError = error.localizedDescription
        }
        loadingEntries = false
    }

    private func count(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }

    private func siteLink(homepage: String, fallback: String) -> (label: String, url: URL?) {
        let raw = homepage.isEmpty ? fallback : homepage
        guard !raw.isEmpty else { return ("", nil) }
        let url = URL(string: raw.contains("://") ? raw : "https://\(raw)")
        var label = raw.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: "")
        if label.hasSuffix("/") { label.removeLast() }
        return (label, url)
    }

    private static let relative: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter
    }()
}

struct GitLabProjectRow<MenuContent: View>: View {
    @Environment(\.dearTheme) private var theme
    @Environment(\.dearChrome) private var chrome
    @State private var hovering = false
    let namespace: String
    let name: String
    let detail: String
    let visibility: String?
    let role: String
    let pipeline: String
    let stars: Int
    let forks: Int
    let mergeRequests: Int
    let issues: Int
    let created: Date?
    let selected: Bool
    let open: () -> Void
    @ViewBuilder var menu: () -> MenuContent

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 10) {
                avatar
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(chrome.flat ? theme.accentInk : theme.textColor)
                    .underline(chrome == .brutalism || (chrome == .huggingface && hovering))
                    .lineLimit(1)
                if visibility == "private" || visibility == "internal" {
                    Image(systemName: "lock.fill").font(.system(size: 11)).foregroundStyle(theme.secondaryColor)
                }
                if !role.isEmpty {
                    Text(role)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.secondaryColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(theme.secondaryColor.opacity(0.14)))
                        .overlay(Capsule().strokeBorder(chrome == .huggingface ? theme.secondaryColor : Color.clear, lineWidth: 1))
                }
                Spacer(minLength: 4)
                menu()
            }
            if !detail.isEmpty {
                Text(detail)
                    .font(.system(size: 13))
                    .foregroundStyle(theme.secondaryColor)
                    .lineLimit(2)
                    .padding(.leading, 42)
            }
            HStack(spacing: 12) {
                Image(systemName: pipelineIcon).foregroundStyle(pipelineColor)
                stat("star", stars)
                stat("arrow.triangle.branch", forks)
                stat("arrow.triangle.merge", mergeRequests)
                stat("doc", issues)
            }
            .font(.system(size: 12))
            .foregroundStyle(theme.secondaryColor)
            .padding(.leading, 42)
            if let created {
                Text("Created \(gitlabRelative.localizedString(for: created, relativeTo: Date()))")
                    .font(.system(size: 12))
                    .foregroundStyle(theme.secondaryColor)
                    .padding(.leading, 42)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(RepositorySurface(selected: selected))
        .onHover { hovering = $0 }
        .onTapGesture(perform: open)
        .accessibilityAction(named: "Open \(title)", open)
    }

    private var title: String { namespace.isEmpty ? name : "\(namespace) / \(name)" }

    private var avatar: some View {
        let letter = String((namespace.isEmpty ? name : namespace).prefix(1)).uppercased()
        let index = title.unicodeScalars.reduce(0) { ($0 + Int($1.value)) % gitlabPalette.count }
        let pair = gitlabPalette[index]
        return Text(letter.isEmpty ? "?" : letter)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(Color(hex: pair.ink))
            .frame(width: 32, height: 32)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color(hex: pair.paper)))
    }

    private func stat(_ symbol: String, _ count: Int) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol)
            Text("\(count)")
        }
    }

    private var pipelineIcon: String {
        switch pipeline {
        case "success": "checkmark.circle.fill"
        case "failed": "xmark.circle.fill"
        case "running", "pending", "preparing", "created", "waiting_for_resource", "scheduled": "clock.fill"
        default: "slash.circle"
        }
    }

    private var pipelineColor: Color {
        switch pipeline {
        case "success": Color(hex: "108548")
        case "failed": Color(hex: "DD2B0E")
        default: theme.secondaryColor
        }
    }

}

private let gitlabPalette: [(paper: String, ink: String)] = [
    ("E9F3FC", "1F75CB"), ("E8F5E9", "217645"), ("F0F0F2", "626168"),
    ("FDF2F8", "9B3A6A"), ("FFF4E5", "8A5A00"), ("F3E8FF", "6941C6"),
]

private let gitlabRelative: RelativeDateTimeFormatter = {
    let formatter = RelativeDateTimeFormatter()
    formatter.unitsStyle = .full
    return formatter
}()

struct RepoFileIcon: View {
    let entry: RepoEntry

    var body: some View {
        #if os(macOS)
        Image(nsImage: NSWorkspace.shared.icon(forFileType: entry.isDirectory ? "public.folder" : ((entry.name as NSString).pathExtension)))
            .resizable()
            .frame(width: 64, height: 64)
        #else
        Image(systemName: entry.isDirectory ? "folder.fill" : "doc.fill")
            .font(.system(size: 42))
            .foregroundStyle(entry.isDirectory ? Color(hex: "4A90E2") : Color.secondary)
            .frame(width: 64, height: 64)
        #endif
    }
}

/// Read-only rendered file. Markdown links inside the repository open in this editor; other links leave the app.
private struct RepoHTMLView: View {
    var html: String
    var background: String
    var onNavigate: (URL) -> Void

    var body: some View {
        #if os(macOS)
        RepoWebView(html: html, background: background, onNavigate: onNavigate)
        #else
        RepoWebView(html: html, background: background, onNavigate: onNavigate)
        #endif
    }
}

#if os(macOS)
private struct RepoWebView: NSViewRepresentable {
    var html: String
    var background: String
    var onNavigate: (URL) -> Void

    func makeCoordinator() -> RepoWebCoordinator { RepoWebCoordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let view = makeWebView(context.coordinator)
        context.coordinator.html = html
        context.coordinator.onNavigate = onNavigate
        view.loadHTMLString(html, baseURL: nil)
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        context.coordinator.onNavigate = onNavigate
        view.dearClearPageBackground()
        guard context.coordinator.html != html else { return }
        context.coordinator.html = html
        view.loadHTMLString(html, baseURL: nil)
    }

    private func makeWebView(_ coordinator: RepoWebCoordinator) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = coordinator
        view.dearClearPageBackground()
        return view
    }
}
#else
private struct RepoWebView: UIViewRepresentable {
    var html: String
    var background: String
    var onNavigate: (URL) -> Void

    func makeCoordinator() -> RepoWebCoordinator { RepoWebCoordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let view = WKWebView(frame: .zero, configuration: {
            let config = WKWebViewConfiguration()
            config.defaultWebpagePreferences.allowsContentJavaScript = false
            return config
        }())
        view.navigationDelegate = context.coordinator
        view.dearClearPageBackground()
        context.coordinator.html = html
        context.coordinator.onNavigate = onNavigate
        view.loadHTMLString(html, baseURL: nil)
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        context.coordinator.onNavigate = onNavigate
        view.dearClearPageBackground()
        guard context.coordinator.html != html else { return }
        context.coordinator.html = html
        view.loadHTMLString(html, baseURL: nil)
    }
}
#endif

/// A Dev project: the file editor on top, the folder's contents underneath. Edits are written back to the folder.
struct DevProjectView: View {
    @Environment(IntegrationStore.self) private var integrations
    @Environment(\.dearTheme) private var theme
    let noteID: UUID
    @State private var entries: [RepoEntry] = []
    @State private var path = ""
    @State private var error = ""
    @State private var filePath = ""
    @State private var fileName = ""
    @State private var draft = ""
    @State private var kind: Kind = .empty
    @State private var image: Data?
    @State private var message = "Choose a file."
    @State private var status = ""
    @State private var loaded = ""
    @State private var saveTask: Task<Void, Never>?

    private enum Kind { case empty, text, image, binary }

    var body: some View {
        GeometryReader { geo in
            let folderHeight = min(300, max(150, geo.size.height * 0.36))
            VStack(spacing: 0) {
                HStack {
                    Text(fileName.isEmpty ? "Project files" : fileName)
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .lineLimit(1)
                    Spacer()
                    Text(status)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(theme.secondaryColor)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
                Group {
                    if kind == .text {
                        TextEditor(text: $draft)
                            .font(.system(size: 15, design: .monospaced))
                            .scrollContentBackground(.hidden)
                            .padding(.horizontal, 14)
                    } else if kind == .image, let image, let picture = fileImage(image) {
                        ScrollView { picture.resizable().scaledToFit().padding(20).frame(maxWidth: .infinity) }
                    } else {
                        Text(error.isEmpty ? message : error)
                            .foregroundStyle(theme.secondaryColor)
                            .padding(20)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                files
                    .frame(height: folderHeight)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
        }
        .dearSectionBackground(theme.backgroundColor, pane: .editor)
        .task(id: noteID) { path = ""; filePath = ""; await reload() }
        .task(id: path) { await reloadEntries() }
        .onChange(of: draft) { _, _ in
            guard draft != loaded, kind == .text, !filePath.isEmpty else { return }
            status = "Saving…"
            saveTask?.cancel()
            let text = draft
            let relative = filePath
            saveTask = Task {
                try? await Task.sleep(for: .milliseconds(400))
                guard !Task.isCancelled else { return }
                await save(relative, text)
            }
        }
    }

    private var files: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if !path.isEmpty {
                    HStack(spacing: 6) {
                        Button("Root") { path = "" }.buttonStyle(.plain)
                        ForEach(Array(path.split(separator: "/").enumerated()), id: \.offset) { index, part in
                            Text("/").foregroundStyle(theme.secondaryColor)
                            Button(String(part)) { path = path.split(separator: "/").prefix(index + 1).joined(separator: "/") }
                                .buttonStyle(.plain)
                        }
                    }
                    .font(.system(size: 13, weight: .medium))
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 96, maximum: 140), spacing: 12)], spacing: 16) {
                    ForEach(entries) { entry in
                        Button { open(entry) } label: {
                            VStack(spacing: 6) {
                                RepoFileIcon(entry: entry)
                                Text(entry.name).font(.system(size: 12)).foregroundStyle(theme.textColor).lineLimit(2).multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(4)
                            .background(entry.path == filePath ? theme.accentColor.opacity(0.14) : Color.clear)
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

    private func open(_ entry: RepoEntry) {
        if entry.isDirectory { path = entry.path; return }
        filePath = entry.path
        fileName = entry.name
        let parent = (entry.path as NSString).deletingLastPathComponent
        let folder = parent == "." ? "" : parent
        if folder != path { path = folder }
        Task { await loadFile(entry.path, name: entry.name) }
    }

    private func reload() async {
        do {
            let listed = try scoped { try RepoSources.devEntries($0, path: "") }
            entries = listed
            error = ""
            if let readme = listed.first(where: { !$0.isDirectory && $0.name.compare("README.md", options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame })
                ?? listed.first(where: { !$0.isDirectory && $0.name.compare("README", options: [.caseInsensitive]) == .orderedSame }) {
                open(readme)
            }
        } catch {
            self.error = error.localizedDescription
            entries = []
        }
    }

    private func reloadEntries() async {
        do {
            entries = try scoped { try RepoSources.devEntries($0, path: path) }
        } catch {
            self.error = error.localizedDescription
            entries = []
        }
    }

    private func loadFile(_ relative: String, name: String) async {
        do {
            let blob = try scoped { try RepoSources.devFile($0, path: relative) }
            if let text = blob.text {
                kind = .text
                loaded = text
                draft = text
                image = nil
                message = ""
            } else if let data = blob.image {
                kind = .image
                loaded = ""
                draft = ""
                image = data
                message = ""
            } else {
                kind = .binary
                loaded = ""
                draft = ""
                image = nil
                message = "This file can't be edited as text."
            }
            status = kind == .text ? "Saved in the project folder" : ""
            error = ""
        } catch {
            kind = .empty
            message = error.localizedDescription
            status = ""
        }
    }

    private func save(_ relative: String, _ text: String) async {
        do {
            try scoped { try RepoSources.devWrite($0, path: relative, text: text) }
            if relative == filePath { loaded = text; status = "Saved in the project folder" }
        } catch {
            if relative == filePath { status = error.localizedDescription }
        }
    }

    private func scoped<T>(_ body: (URL) throws -> T) throws -> T {
        guard let link = integrations.links[noteID], let config = integrations.config(link.integration), config.kind == .dev else {
            throw IntegrationError("This note is not a dev project.")
        }
        guard let root = RepoSources.resolveBookmark(config) else {
            throw IntegrationError("Dear lost access to the dev folder. Remove the integration and add it again.")
        }
        let started = root.startAccessingSecurityScopedResource()
        defer { if started { root.stopAccessingSecurityScopedResource() } }
        return try body(try RepoSources.devProject(root, target: link.target))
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

private final class RepoWebCoordinator: NSObject, WKNavigationDelegate {
    var html = ""
    var onNavigate: (URL) -> Void = { _ in }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        if action.navigationType == .linkActivated, let url = action.request.url {
            decisionHandler(.cancel)
            onNavigate(url)
            return
        }
        decisionHandler(action.navigationType == .other ? .allow : .cancel)
    }
}
