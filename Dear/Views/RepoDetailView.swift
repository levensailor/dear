import SwiftUI
#if canImport(AppKit)
import AppKit
#endif

struct RepoCard<MenuContent: View>: View {
    @Environment(\.dearTheme) private var theme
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
                    .foregroundStyle(link)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if let visibility {
                    Text(visibility.capitalized)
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
        .background(theme.backgroundColor)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(selected ? theme.accentColor : theme.secondaryColor.opacity(0.35), lineWidth: selected ? 2 : 1))
        .contentShape(RoundedRectangle(cornerRadius: 10))
        .onTapGesture(perform: open)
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

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if loadingOverview && overview == nil {
                    ProgressView("Opening repository…")
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.top, 48)
                } else if let overviewError, overview == nil {
                    Text(overviewError).foregroundStyle(theme.secondaryColor).padding(.top, 32)
                } else if let overview {
                    header(overview)
                    if !overview.readme.isEmpty {
                        readme(overview.readme)
                    }
                    files
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(theme.backgroundColor)
        .task(id: noteID) { await loadOverview() }
        .task(id: path) { await loadEntries() }
        .onAppear { store.editorNoteID = noteID }
        .onDisappear { if store.editorNoteID == noteID { store.editorNoteID = nil } }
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

    private func readme(_ markdown: String) -> some View {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible)
        let text = (try? AttributedString(markdown: markdown, options: options)) ?? AttributedString(markdown)
        return Text(text)
            .font(.system(size: settings.fontSize))
            .lineSpacing(settings.lineSpacing / 2)
            .foregroundStyle(theme.textColor)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var files: some View {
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
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func open(_ entry: RepoEntry) {
        if entry.isDirectory { path = entry.path; return }
        if let url = URL(string: entry.htmlURL) { openURL(url) }
    }

    private func loadOverview() async {
        loadingOverview = true
        overviewError = nil
        do {
            overview = try await integrations.githubOverview(for: noteID)
        } catch {
            overviewError = error.localizedDescription
        }
        loadingOverview = false
    }

    private func loadEntries() async {
        loadingEntries = true
        entriesError = nil
        do {
            entries = try await integrations.githubEntries(for: noteID, path: path)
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
