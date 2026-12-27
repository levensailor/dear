import Foundation
import NaturalLanguage
import Observation

public struct SemanticEntry: Codable, Equatable, Sendable {
    public let id: String
    public let hash: String
    public let model: String
    public let vector: [Float]

    public init(id: String, hash: String, model: String, vector: [Float]) {
        self.id = id
        self.hash = hash
        self.model = model
        self.vector = vector
    }
}

public struct SemanticNoteInput: Sendable {
    public let id: String
    public let path: String
    public let title: String
    public let body: String
    public let kind: String?

    public init(id: String, path: String, title: String, body: String, kind: String? = nil) {
        self.id = id
        self.path = path
        self.title = title
        self.body = body
        self.kind = kind
    }
}

public struct SemanticMatch: Equatable, Sendable {
    public let id: String
    public let score: Float

    public init(id: String, score: Float) {
        self.id = id
        self.score = score
    }
}

/// Device-local semantic index. Embeddings are computed on-device and never synced to CloudKit.
public final class SemanticIndexEngine {
    public static let modelID = "apple-nl-contextual-v1"
    public static let modelDownloadSize = "~65 MB"
    public static let searchThreshold: Float = 0.25
    public static let relatedThreshold: Float = 0.35
    public static let duplicateThreshold: Float = 0.85

    private static let excludedTopFolders: Set<String> = ["_Trash", "Songs", "Lightr", "Inspiration", "House"]
    private static let excludedKinds: Set<String> = ["song", "lightr", "inspiration", "house", "kanban", "mindmap"]
    private static let maxTextChars = 2000
    private static let progressStep = 100

    public private(set) var entries: [String: SemanticEntry] = [:]

    public init(entries: [String: SemanticEntry] = [:]) {
        self.entries = entries
    }

    public var count: Int { entries.count }

    /// Skips notes in `_Trash/` and those kept out of All Notes (Songs, Lightr, Inspiration, House, Kanban, Mind Map).
    public static func isEligible(path: String, body: String, kind: String? = nil) -> Bool {
        if path.hasPrefix("_Trash/") || path == "_Trash" { return false }
        let parts = path.split(separator: "/")
        if parts.count > 1 {
            let top = String(parts[0]).replacingOccurrences(of: #" \d+$"#, with: "", options: .regularExpression)
            if excludedTopFolders.contains(top) { return false }
        }
        if let kind, excludedKinds.contains(kind) { return false }
        if body.contains("<!-- dear-kanban") || body.contains("<!-- dear-mindmap") { return false }
        return !extractText(title: "", body: body).isEmpty
    }

    /// Plain text for local embedding, stripping front matter and inline base64 image data.
    public static func extractText(title: String, body: String) -> String {
        var text = body
        if text.hasPrefix("---\n") || text.hasPrefix("---\r\n") {
            if let range = text.range(of: "\n---\n") ?? text.range(of: "\r\n---\r\n") {
                text = String(text[range.upperBound...])
            }
        }
        text = text.replacingOccurrences(of: #"!\[([^\]]*)\]\(data:[^)]*\)"#, with: "$1", options: .regularExpression)
        text = text.replacingOccurrences(of: #"!\[([^\]]*)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
        text = text.replacingOccurrences(of: #"\[([^\]]+)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
        text = text.replacingOccurrences(of: #"```[\s\S]*?```"#, with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: #"[#>*_~`|]+"#, with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let combined: String
        if !trimmedTitle.isEmpty && !cleaned.lowercased().hasPrefix(trimmedTitle.lowercased()) {
            combined = cleaned.isEmpty ? trimmedTitle : "\(trimmedTitle). \(cleaned)"
        } else {
            combined = cleaned.isEmpty ? trimmedTitle : cleaned
        }
        return String(combined.prefix(maxTextChars))
    }

    /// Deterministic FNV-1a 32-bit hex hash for cache invalidation.
    public static func contentHash(_ text: String) -> String {
        var hash: UInt32 = 0x811c9dc5
        for byte in text.utf8 {
            hash ^= UInt32(byte)
            hash = hash &* 0x01000193
        }
        return String(format: "%08x", hash)
    }

    public static func normalize(_ vector: [Float]) -> [Float] {
        var sum: Float = 0
        for v in vector { sum += v * v }
        guard sum > 0 else { return vector }
        let inv = 1.0 / sqrt(sum)
        return vector.map { $0 * inv }
    }

    public static func cosineSimilarity(_ a: [Float], _ b: [Float]) -> Float {
        guard !a.isEmpty, a.count == b.count else { return 0 }
        var dot: Float = 0
        var na: Float = 0
        var nb: Float = 0
        for i in 0..<a.count {
            dot += a[i] * b[i]
            na += a[i] * a[i]
            nb += b[i] * b[i]
        }
        guard na > 0, nb > 0 else { return 0 }
        return dot / (sqrt(na) * sqrt(nb))
    }

    /// `progress` gets the entries so far after every `progressStep` new ones, so a long first pass can already be searched.
    @discardableResult
    public func reconcile(
        notes: [SemanticNoteInput],
        modelID: String = SemanticIndexEngine.modelID,
        embed: (String) async -> [Float]?,
        progress: (([String: SemanticEntry]) async -> Void)? = nil
    ) async -> (indexed: Int, removed: Int) {
        let eligible = notes.filter { Self.isEligible(path: $0.path, body: $0.body, kind: $0.kind) }
        let keepIDs = Set(eligible.map(\.id))
        var removed = 0
        for key in Array(entries.keys) where !keepIDs.contains(key) {
            entries.removeValue(forKey: key)
            removed += 1
        }

        var indexed = 0
        for note in eligible {
            let text = Self.extractText(title: note.title, body: note.body)
            let hash = Self.contentHash(text)
            if let existing = entries[note.id], existing.hash == hash, existing.model == modelID {
                continue
            }
            if let raw = await embed(text), !raw.isEmpty {
                entries[note.id] = SemanticEntry(id: note.id, hash: hash, model: modelID, vector: Self.normalize(raw))
                indexed += 1
                if indexed % Self.progressStep == 0 { await progress?(entries) }
            }
        }
        return (indexed, removed)
    }

    public func search(
        queryVector: [Float],
        notes: [SemanticNoteInput],
        threshold: Float = SemanticIndexEngine.searchThreshold,
        limit: Int = 50
    ) -> [SemanticMatch] {
        let q = Self.normalize(queryVector)
        var scored: [(note: SemanticNoteInput, score: Float)] = []
        for note in notes {
            guard let entry = entries[note.id] else { continue }
            let score = Self.cosineSimilarity(q, entry.vector)
            if score >= threshold { scored.append((note, score)) }
        }
        return Self.best(scored, limit: limit)
    }

    /// The top matches that are still eligible. Checking a note cleans its whole text, so only notes that would show are checked.
    private static func best(_ scored: [(note: SemanticNoteInput, score: Float)], limit: Int) -> [SemanticMatch] {
        var matches: [SemanticMatch] = []
        for (note, score) in scored.sorted(by: { $0.score > $1.score }) {
            if matches.count == limit { break }
            guard isEligible(path: note.path, body: note.body, kind: note.kind) else { continue }
            matches.append(SemanticMatch(id: note.id, score: score))
        }
        return matches
    }

    public func relatedNotes(
        for noteID: String,
        in notes: [SemanticNoteInput],
        limit: Int = 5,
        threshold: Float = SemanticIndexEngine.relatedThreshold
    ) -> [SemanticMatch] {
        guard let source = entries[noteID] else { return [] }
        var scored: [(note: SemanticNoteInput, score: Float)] = []
        for note in notes {
            guard note.id != noteID, let entry = entries[note.id], entry.model == source.model else { continue }
            let score = Self.cosineSimilarity(source.vector, entry.vector)
            if score >= threshold { scored.append((note, score)) }
        }
        return Self.best(scored, limit: limit)
    }

    public func duplicateHints(
        for noteID: String,
        in notes: [SemanticNoteInput],
        threshold: Float = SemanticIndexEngine.duplicateThreshold
    ) -> [SemanticMatch] {
        relatedNotes(for: noteID, in: notes, limit: 3, threshold: threshold)
    }

    public func clear() {
        entries.removeAll()
    }

    public func save(to url: URL) throws {
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(Array(entries.values))
        try data.write(to: url, options: .atomic)
        var target = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? target.setResourceValues(values)
    }

    public func load(from url: URL) {
        if let saved = Self.entries(at: url) { entries = saved }
    }

    /// The index saved at `url`, or nil when there is none.
    public static func entries(at url: URL) -> [String: SemanticEntry]? {
        guard let data = try? Data(contentsOf: url),
              let list = try? JSONDecoder().decode([SemanticEntry].self, from: data) else { return nil }
        return Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
    }

    public func replace(with saved: [String: SemanticEntry]) {
        entries = saved
    }
}

/// On-device Apple NaturalLanguage contextual embedder (zero third-party dependencies). It works on any thread, one text at a time.
public final class NaturalLanguageEmbedder: @unchecked Sendable {
    private let embedding: NLContextualEmbedding?
    private let lock = NSLock()

    public init() {
        self.embedding = NLContextualEmbedding(language: .english)
    }

    public func ensureAssets() async -> Bool {
        guard let embedding else { return false }
        if embedding.hasAvailableAssets { return true }
        do {
            let result = try await embedding.requestAssets()
            return result == .available
        } catch {
            return false
        }
    }

    public func embed(_ text: String) -> [Float]? {
        guard let embedding, embedding.hasAvailableAssets else { return nil }
        lock.lock()
        defer { lock.unlock() }
        do {
            let result = try embedding.embeddingResult(for: text, language: .english)
            let dim = embedding.dimension
            guard dim > 0 else { return nil }
            var sum = [Float](repeating: 0, count: dim)
            var tokenCount = 0
            result.enumerateTokenVectors(in: text.startIndex..<text.endIndex) { vector, _ in
                if vector.count == dim {
                    for i in 0..<dim { sum[i] += Float(vector[i]) }
                    tokenCount += 1
                }
                return true
            }
            guard tokenCount > 0 else { return nil }
            let inv = 1.0 / Float(tokenCount)
            return SemanticIndexEngine.normalize(sum.map { $0 * inv })
        } catch {
            return nil
        }
    }
}

@MainActor
@Observable
public final class SemanticSearchStore {
    public static let enabledKey = "dear.semanticSearch.enabled"

    public var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey)
            if !isEnabled {
                statusMessage = ""
            }
        }
    }
    public private(set) var isIndexing = false
    public private(set) var indexedCount = 0
    public private(set) var statusMessage = ""
    public private(set) var version = 0

    /// Duplicates of one note, and the notes related to it.
    public struct Nearby: Equatable, Sendable {
        public var duplicates: [SemanticMatch] = []
        public var related: [SemanticMatch] = []
    }

    private let engine = SemanticIndexEngine()
    private let embedder = NaturalLanguageEmbedder()
    private let cacheURL: URL
    /// The index for queries. They read this copy in the background, and never the engine, which may be indexing.
    @ObservationIgnored private var index: [String: SemanticEntry] = [:]
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var pass: Task<Void, Never>?

    public init() {
        self.isEnabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.cacheURL = caches.appendingPathComponent("DearSemantic/semantic-index.json")
    }

    /// Reads the saved index the first time something needs it, off the main thread, so launch never waits for it.
    private func loadIndex() async {
        if loading == nil {
            let url = cacheURL
            loading = Task { [weak self] in
                let saved = await Task.detached(priority: .utility) { SemanticIndexEngine.entries(at: url) }.value
                guard let self, !Task.isCancelled, let saved else { return }
                self.engine.replace(with: saved)
                self.index = saved
                self.indexedCount = saved.count
            }
        }
        await loading?.value
    }

    /// One pass at a time. A request made during a pass runs after it.
    public func reconcile(notes: [SemanticNoteInput]) async {
        let previous = pass
        let next = Task { [weak self] in
            await previous?.value
            await self?.indexPass(notes)
        }
        pass = next
        await next.value
    }

    private func indexPass(_ notes: [SemanticNoteInput]) async {
        guard isEnabled else { return }
        isIndexing = true
        statusMessage = "Preparing on-device model…"
        await loadIndex()
        let ready = await embedder.ensureAssets()
        guard ready else {
            isIndexing = false
            statusMessage = "On-device language model unavailable"
            return
        }
        statusMessage = "Indexing on this device…"
        // `@Sendable` keeps the model off the main thread. A plain closure would run on the main actor, where it is written.
        let embed = { @Sendable [embedder] (text: String) -> [Float]? in embedder.embed(text) }
        let (indexed, removed) = await engine.reconcile(notes: notes, embed: embed, progress: { [weak self] partial in self?.index = partial })
        let updated = engine.entries
        index = updated
        if indexed > 0 || removed > 0 {
            let url = cacheURL
            await Task.detached(priority: .utility) { _ = try? SemanticIndexEngine(entries: updated).save(to: url) }.value
        }
        indexedCount = updated.count
        version += 1
        isIndexing = false
        statusMessage = "\(indexedCount) \(indexedCount == 1 ? "note" : "notes") indexed locally"
    }

    public func search(query: String, notes: [SemanticNoteInput]) async -> [SemanticMatch] {
        guard isEnabled, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        await loadIndex()
        guard await embedder.ensureAssets() else { return [] }
        let entries = index, model = embedder
        return await Task.detached(priority: .userInitiated) { () -> [SemanticMatch] in
            guard let vector = model.embed(query) else { return [] }
            return SemanticIndexEngine(entries: entries).search(queryVector: vector, notes: notes)
        }.value
    }

    /// Duplicates and related notes for one note, worked out in the background.
    public func nearby(_ noteID: String, notes: [SemanticNoteInput]) async -> Nearby {
        guard isEnabled else { return Nearby() }
        await loadIndex()
        let entries = index
        return await Task.detached(priority: .userInitiated) { () -> Nearby in
            let engine = SemanticIndexEngine(entries: entries)
            return Nearby(duplicates: engine.duplicateHints(for: noteID, in: notes), related: engine.relatedNotes(for: noteID, in: notes))
        }.value
    }

    public func clearIndex() {
        loading?.cancel()
        loading = Task {}
        engine.clear()
        index = [:]
        try? FileManager.default.removeItem(at: cacheURL)
        indexedCount = 0
        version += 1
        statusMessage = "Local index cleared"
    }
}
