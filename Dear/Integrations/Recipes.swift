import SwiftUI
import ImageIO
import UniformTypeIdentifiers

/// Recipes as photo cards. Opening a card shows the recipe note; the web RecipesView uses the same grid.
struct RecipesBoard: View {
    @Environment(NoteStore.self) private var store
    @Environment(\.dearTheme) private var theme
    let folder: String
    @State private var open: UUID?
    @State private var choosingExport = false
    @State private var message: String?

    private static let paprikaTypes: [UTType] = [UTType(filenameExtension: "paprikarecipes") ?? .data,
                                                 UTType(filenameExtension: "paprikarecipe") ?? .data]

    /// By title, as the web lists them. `_recipes.md` is bookkeeping, not a recipe.
    private var notes: [Note] {
        store.ordered
            .filter { !$0.isTrashed && ($0.folder == folder || $0.folder.hasPrefix(folder + "/")) && !RecipeFormat.isStore(path: $0.path, body: $0.body) }
            .sorted { $0.title.localizedCompare($1.title) == .orderedAscending }
    }

    var body: some View {
        Group {
            if let open, store.note(open) != nil {
                VStack(alignment: .leading, spacing: 0) {
                    Button { self.open = nil } label: { Label("Recipes", systemImage: "chevron.left") }
                        .buttonStyle(.plain)
                        .foregroundStyle(theme.accentColor)
                        .font(.system(size: 14, weight: .semibold))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    EditorPane(noteID: open).id(open)
                }
            } else {
                grid
            }
        }
        .foregroundStyle(theme.textColor)
        .dearSectionBackground(theme.backgroundColor, pane: .editor)
        .onChange(of: folder) { _, _ in open = nil; message = nil }
        .fileImporter(isPresented: $choosingExport, allowedContentTypes: Self.paprikaTypes) { result in
            guard case .success(let url) = result else { return }
            Task { await importExport(url) }
        }
        .task(id: folder) {
            RecipeLibrary.tidy(store, folder: folder)
            await RecipeLibrary.fillPhotos(store, folder: folder)
        }
    }

    private var grid: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Recipes").font(.system(size: 24, weight: .heavy))
                    Spacer()
                    Button("Import from Paprika") { choosingExport = true }
                        .disabled(store.importing)
                    Button("New recipe", action: create).designCommitment()
                }
                if let message {
                    Text(message)
                        .font(.callout)
                        .foregroundStyle(theme.textColor.opacity(0.72))
                }
                if notes.isEmpty {
                    Text("No recipes yet. Add one with New recipe, or bring a Paprika export (.paprikarecipes) in with Import from Paprika.")
                        .foregroundStyle(theme.textColor.opacity(0.72))
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 14)], spacing: 14) {
                        ForEach(notes) { note in
                            Button { open = note.id } label: { RecipeCard(note: note) }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    Button("Open") { open = note.id }
                                    Button("Move to Trash", role: .destructive) { store.trash(note.id) }
                                }
                        }
                    }
                }
            }
            .padding(16)
        }
    }

    private func create() {
        if let id = store.createNamed(in: folder, body: RecipeFormat.blank(), name: RecipeFormat.newTitle) { open = id }
    }

    private func importExport(_ url: URL) async {
        message = "Reading recipes…"
        do {
            let result = try await store.importRecipes(from: url, folder: folder)
            message = ContentView.importSummary(result, noun: "recipes")
        } catch {
            message = "Import failed: " + error.localizedDescription
            return
        }
        await RecipeLibrary.fillPhotos(store, folder: folder)
    }
}

/// A photo, or the Recipes icon when there is none, over the recipe's title.
private struct RecipeCard: View {
    @Environment(NoteStore.self) private var store
    @Environment(\.dearTheme) private var theme
    @Environment(\.dearChrome) private var chrome
    let note: Note
    @State private var photo: CGImage?

    private var target: String? { RecipeFormat.photoTarget(store.currentBody(note.id)) }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: chrome.flat ? chrome.geometry.tile : 18, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            Color.clear
                .aspectRatio(4 / 3, contentMode: .fit)
                .overlay { picture }
                .clipped()
            Text(note.title)
                .font(.system(size: 14, weight: .bold))
                .multilineTextAlignment(.leading)
                .lineLimit(3)
                .padding(.horizontal, 12)
                .padding(.top, 10)
                .padding(.bottom, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background {
            if chrome.flat { Color.clear.designTile() }
            else { theme.backgroundColor }
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(theme.textColor.opacity(chrome.flat ? 0 : 0.22), lineWidth: 1))
        .contentShape(shape)
        .task(id: target) { photo = await Self.thumbnail(target.flatMap(localData)) }
    }

    @ViewBuilder private var picture: some View {
        if let photo {
            Image(decorative: photo, scale: 1).resizable().scaledToFill()
        } else if let target, let url = URL(string: target), url.scheme == "http" || url.scheme == "https" {
            AsyncImage(url: url) { image in image.resizable().scaledToFill() } placeholder: { placeholder }
        } else {
            placeholder
        }
    }

    private var placeholder: some View {
        ZStack {
            theme.accentColor.opacity(0.12)
            FolderIconView(iconID: RecipeFormat.icon, size: 40, lineWidth: 1.75).foregroundStyle(theme.accentInk)
        }
    }

    /// The photo's bytes when the note holds them: an attachment, or a data URL written on the web.
    private func localData(_ target: String) -> Data? {
        if target.hasPrefix("data:"), let comma = target.firstIndex(of: ",") {
            return Data(base64Encoded: String(target[target.index(after: comma)...]), options: .ignoreUnknownCharacters)
        }
        guard let attachment = store.attachment(for: note.id, path: target) else { return nil }
        return try? Data(contentsOf: attachment.url, options: .mappedIfSafe)
    }

    /// A small decoded copy, so a grid of full-size photos stays light.
    private static func thumbnail(_ data: Data?) async -> CGImage? {
        guard let data else { return nil }
        return await Task.detached(priority: .utility) {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 600,
            ]
            return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        }.value
    }
}
