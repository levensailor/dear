import Foundation

/// The Recipes folder's `_recipes.md` and the passes that keep recipe notes clean: earlier imports' markers move into it,
/// and an imported recipe without a photo gets a placeholder picture, looked for once. Matches the web's recipe store.
@MainActor
enum RecipeLibrary {
    /// Openverse allows a few anonymous searches a day, so one pass looks for at most this many photos.
    static let lookupsPerPass = 25
    static let lookupTimeout: TimeInterval = 8
    private static var filling: Set<String> = []

    private static func top(_ folder: String) -> String { folder.split(separator: "/").first.map(String.init) ?? folder }

    static func entries(_ store: NoteStore, folder: String) -> [RecipeFormat.StoreEntry] {
        guard let note = store.note(RecipeFormat.storeID(folder: folder)), !note.isTrashed else { return [] }
        return RecipeFormat.readStore(store.currentBody(note.id))
    }

    /// Writes `_recipes.md` under the folder's id, bringing it back from the Trash if someone put it there.
    static func saveStore(_ entries: [RecipeFormat.StoreEntry], in store: NoteStore, folder: String) {
        let root = top(folder)
        let id = RecipeFormat.storeID(folder: root)
        let body = RecipeFormat.storeBody(entries)
        if let note = store.note(id) {
            if note.isTrashed { store.moveNote(id, toFolder: root) }
            store.replaceBody(id, with: body)
        } else if !entries.isEmpty {
            store.createNamed(in: root, body: body, name: RecipeFormat.storeBase, id: id)
        }
    }

    /// Recipe notes under `folder`, without the store.
    static func recipes(_ store: NoteStore, folder: String) -> [Note] {
        let root = top(folder)
        return store.notes.filter { note in
            !note.isTrashed && (note.folder == root || note.folder.hasPrefix(root + "/")) && !RecipeFormat.isStore(path: note.path, body: note.body)
        }
    }

    /// Earlier imports' markers move into the store, which is written first so a marker is never lost, then come off the notes.
    @discardableResult
    static func migrate(_ store: NoteStore, folder: String) -> [RecipeFormat.StoreEntry] {
        let current = entries(store, folder: folder)
        let notes = recipes(store, folder: folder).map { RecipeFormat.NoteText(id: $0.id, body: store.currentBody($0.id)) }
        let (migrated, changed) = RecipeFormat.migrate(notes, entries: current)
        guard !changed.isEmpty else { return current }
        saveStore(migrated, in: store, folder: folder)
        for note in changed { store.replaceBody(note.id, with: note.body) }
        RecipeFormat.log.info("Recipes: moved \(changed.count) Paprika markers into the store")
        return migrated
    }

    /// Markers come off the notes, and a placeholder comes out once its note has a real photo.
    static func tidy(_ store: NoteStore, folder: String) {
        migrate(store, folder: folder)
        for note in recipes(store, folder: folder) {
            let body = store.currentBody(note.id)
            let cleaned = RecipeFormat.withoutPlaceholder(body)
            if cleaned != body { store.replaceBody(note.id, with: cleaned) }
        }
    }

    /// A placeholder photo for each imported recipe without one. The store marks a recipe checked whether a picture was
    /// found or not; a failed lookup stays unchecked so a later pass tries again. Nothing here blocks the board.
    static func fillPhotos(_ store: NoteStore, folder: String) async {
        let root = top(folder)
        guard !filling.contains(root) else { again.insert(root); return }
        filling.insert(root)
        defer { filling.remove(root) }
        repeat {
            again.remove(root)
            await fillPass(store, root: root)
        } while again.contains(root) && !Task.isCancelled
    }

    private static var again: Set<String> = []

    private static func fillPass(_ store: NoteStore, root: String) async {
        let sources = RecipeFormat.PlaceholderSources(
            pagePhoto: { url in
                let image = await ProductUnfurl.photo(for: url)
                return image.isEmpty ? nil : RecipeFormat.PlaceholderPhoto(url: image, credit: "From \(ProductUnfurl.store(for: url))")
            },
            getJSON: { try await fetchJSON($0) }
        )
        var done: [String: UUID] = [:]
        var looked = 0
        for entry in entries(store, folder: root) where !entry.checked {
            if looked >= lookupsPerPass || Task.isCancelled { break }
            guard let note = store.note(entry.note), !note.isTrashed else { continue }
            let body = store.currentBody(note.id)
            if RecipeFormat.photoTarget(body) == nil {
                looked += 1
                let lookups = RecipeFormat.placeholderLookups(title: note.title, source: RecipeFormat.sourceURL(in: body), sources: sources)
                switch await RecipeFormat.findPlaceholder(lookups) {
                case .failed: continue
                case .found(let photo): store.replaceBody(note.id, with: RecipeFormat.withPlaceholder(store.currentBody(note.id), photo))
                case .notFound: break
                }
            }
            done[entry.uid] = entry.note
        }
        guard !done.isEmpty else { return }
        let latest = entries(store, folder: root).map { entry in
            var entry = entry
            if done[entry.uid] == entry.note { entry.checked = true }
            return entry
        }
        saveStore(latest, in: store, folder: root)
        RecipeFormat.log.info("Recipes: looked for \(looked) placeholder photos, \(done.count) recipes checked")
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieAcceptPolicy = .never
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.timeoutIntervalForRequest = lookupTimeout
        config.timeoutIntervalForResource = lookupTimeout
        config.httpAdditionalHeaders = ["User-Agent": "Dear/1.0 (https://dearnotes.app)", "Accept": "application/json"]
        return URLSession(configuration: config)
    }()

    /// One keyless image-search request. Anything but a 200 with JSON throws, which marks the lookup failed, not empty.
    private static func fetchJSON(_ address: String) async throws -> Any {
        guard let url = URL(string: address), url.scheme == "https" else { throw URLError(.badURL) }
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONSerialization.jsonObject(with: data)
    }
}
