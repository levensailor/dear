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

    @discardableResult
    public func reconcile(
        notes: [SemanticNoteInput],
        modelID: String = SemanticIndexEngine.modelID,
        embed: (String) async -> [Float]?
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
        var results: [SemanticMatch] = []
        for note in notes {
            guard Self.isEligible(path: note.path, body: note.body, kind: note.kind),
                  let entry = entries[note.id] else { continue }
            let score = Self.cosineSimilarity(q, entry.vector)
            if score >= threshold {
                results.append(SemanticMatch(id: note.id, score: score))
            }
        }
        results.sort { $0.score > $1.score }
        return Array(results.prefix(limit))
    }

    public func relatedNotes(
        for noteID: String,
        in notes: [SemanticNoteInput],
        limit: Int = 5,
        threshold: Float = SemanticIndexEngine.relatedThreshold
    ) -> [SemanticMatch] {
        guard let source = entries[noteID] else { return [] }
        var results: [SemanticMatch] = []
        for note in notes {
            guard note.id != noteID,
                  Self.isEligible(path: note.path, body: note.body, kind: note.kind),
                  let entry = entries[note.id],
                  entry.model == source.model else { continue }
            let score = Self.cosineSimilarity(source.vector, entry.vector)
            if score >= threshold {
                results.append(SemanticMatch(id: note.id, score: score))
            }
        }
        results.sort { $0.score > $1.score }
        return Array(results.prefix(limit))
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
        guard let data = try? Data(contentsOf: url),
              let list = try? JSONDecoder().decode([SemanticEntry].self, from: data) else { return }
        entries = Dictionary(uniqueKeysWithValues: list.map { ($0.id, $0) })
    }
}

/// On-device Apple NaturalLanguage contextual embedder (zero third-party dependencies).
public final class NaturalLanguageEmbedder {
    private var embedding: NLContextualEmbedding?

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

    private let engine = SemanticIndexEngine()
    private let embedder = NaturalLanguageEmbedder()
    private let cacheURL: URL

    public init() {
        self.isEnabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.cacheURL = caches.appendingPathComponent("DearSemantic/semantic-index.json")
        self.engine.load(from: cacheURL)
        self.indexedCount = self.engine.count
    }

    public func reconcile(notes: [SemanticNoteInput]) async {
        guard isEnabled else { return }
        isIndexing = true
        statusMessage = "Preparing on-device model…"
        let ready = await embedder.ensureAssets()
        guard ready else {
            isIndexing = false
            statusMessage = "On-device language model unavailable"
            return
        }
        statusMessage = "Indexing on this device…"
        let (indexed, removed) = await engine.reconcile(notes: notes) { [embedder] text in
            embedder.embed(text)
        }
        if indexed > 0 || removed > 0 {
            try? engine.save(to: cacheURL)
        }
        indexedCount = engine.count
        version += 1
        isIndexing = false
        statusMessage = "\(indexedCount) \(indexedCount == 1 ? "note" : "notes") indexed locally"
    }

    public func search(query: String, notes: [SemanticNoteInput]) async -> [SemanticMatch] {
        guard isEnabled, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        guard await embedder.ensureAssets(), let vec = embedder.embed(query) else { return [] }
        return engine.search(queryVector: vec, notes: notes)
    }

    public func relatedNotes(for noteID: String, in notes: [SemanticNoteInput]) -> [SemanticMatch] {
        guard isEnabled else { return [] }
        return engine.relatedNotes(for: noteID, in: notes)
    }

    public func duplicateHints(for noteID: String, in notes: [SemanticNoteInput]) -> [SemanticMatch] {
        guard isEnabled else { return [] }
        return engine.duplicateHints(for: noteID, in: notes)
    }

    public func clearIndex() {
        engine.clear()
        try? FileManager.default.removeItem(at: cacheURL)
        indexedCount = 0
        version += 1
        statusMessage = "Local index cleared"
    }
}
