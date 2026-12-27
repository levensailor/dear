import XCTest

final class SemanticIndexTests: XCTestCase {
    private func keywordEmbed(_ text: String, vocab: [String]) -> [Float] {
        let lower = text.lowercased()
        return vocab.map { lower.contains($0) ? 1.0 : 0.0 }
    }

    func testEligibilitySkipsTrashAndNonAllNotesFolders() {
        XCTAssertTrue(SemanticIndexEngine.isEligible(path: "Work/Plan.md", body: "# Plan\n\nShip semantic search"))
        XCTAssertFalse(SemanticIndexEngine.isEligible(path: "_Trash/Old.md", body: "# Old\n\nDeleted"))
        XCTAssertFalse(SemanticIndexEngine.isEligible(path: "Songs/Setlist.md", body: "# Setlist\n\nVerse"))
        XCTAssertFalse(SemanticIndexEngine.isEligible(path: "Lightr/Wrap.md", body: "# Wrap\n\nVinyl"))
        XCTAssertFalse(SemanticIndexEngine.isEligible(path: "Inspiration/Globe.md", body: "# Globe\n\nIdeas"))
        XCTAssertFalse(SemanticIndexEngine.isEligible(path: "House/Chores.md", body: "# Chores\n\nFilter"))
        XCTAssertFalse(SemanticIndexEngine.isEligible(path: "Board/Kanban.md", body: "# Board\n<!-- dear-kanban {} -->"))
        XCTAssertFalse(SemanticIndexEngine.isEligible(path: "Map/Mind.md", body: "# Map\n<!-- dear-mindmap {} -->"))
        XCTAssertFalse(SemanticIndexEngine.isEligible(path: "Work/Board.md", body: "# Board\n\nBody", kind: "kanban"))
    }

    func testSearchRelatedAndDuplicateHints() async {
        let vocab = ["coffee", "espresso", "roast", "guitar", "chords"]
        let engine = SemanticIndexEngine()
        let notes = [
            SemanticNoteInput(id: "n1", path: "Notes/Coffee.md", title: "Coffee", body: "# Coffee\n\nDialing in espresso roast"),
            SemanticNoteInput(id: "n2", path: "Notes/CoffeeDup.md", title: "Coffee Copy", body: "# Coffee Copy\n\nDialing in espresso roast"),
            SemanticNoteInput(id: "n3", path: "Notes/Cafe.md", title: "Cafe", body: "# Cafe\n\nGreat espresso and coffee"),
            SemanticNoteInput(id: "n4", path: "Notes/Music.md", title: "Music", body: "# Music\n\nAcoustic guitar chords"),
            SemanticNoteInput(id: "n5", path: "_Trash/Coffee.md", title: "Trash", body: "# Trash\n\nDialing in espresso roast"),
        ]

        let stats = await engine.reconcile(notes: notes, modelID: "test-v1") { text in
            self.keywordEmbed(text, vocab: vocab)
        }
        XCTAssertEqual(stats.indexed, 4)
        XCTAssertEqual(engine.count, 4)

        let query = keywordEmbed("espresso coffee", vocab: vocab)
        let hits = engine.search(queryVector: query, notes: notes)
        XCTAssertEqual(hits.count, 3)
        XCTAssertFalse(hits.contains { $0.id == "n4" || $0.id == "n5" })

        let related = engine.relatedNotes(for: "n1", in: notes)
        XCTAssertEqual(related.map(\.id), ["n2", "n3"])

        let dups = engine.duplicateHints(for: "n1", in: notes)
        XCTAssertEqual(dups.map(\.id), ["n2"])
    }

    /// A note is checked only when its score would show it. One that fails the check gives its place to the next match.
    func testANoteThatLeftAllNotesGivesItsPlaceToTheNextMatch() async {
        let vocab = ["espresso", "roast"]
        func note(_ id: String, _ path: String, _ text: String) -> SemanticNoteInput {
            SemanticNoteInput(id: id, path: path, title: id, body: "# \(id)\n\n\(text)")
        }
        let indexed = [note("n1", "Notes/1.md", "espresso"), note("n2", "Notes/2.md", "espresso"), note("n3", "Notes/3.md", "espresso roast")]
        let engine = SemanticIndexEngine()
        _ = await engine.reconcile(notes: indexed, modelID: "test-v1") { self.keywordEmbed($0, vocab: vocab) }

        // n1 went to the Trash after it was indexed.
        let now = [note("n1", "_Trash/1.md", "espresso"), indexed[1], indexed[2]]
        let query = keywordEmbed("espresso", vocab: vocab)
        XCTAssertEqual(engine.search(queryVector: query, notes: now, limit: 2).map(\.id), ["n2", "n3"])
        XCTAssertEqual(engine.relatedNotes(for: "n2", in: now, limit: 1).map(\.id), ["n3"])
    }

    func testALongFirstPassHandsOverWhatItHasSoFar() async {
        let notes = (0..<250).map { SemanticNoteInput(id: "n\($0)", path: "Notes/\($0).md", title: "", body: "espresso \($0)") }
        let engine = SemanticIndexEngine()
        var counts: [Int] = []
        _ = await engine.reconcile(notes: notes, modelID: "test-v1", embed: { _ in [1] }, progress: { counts.append($0.count) })
        XCTAssertEqual(counts, [100, 200])
        XCTAssertEqual(engine.count, 250)
    }

    func testInvalidationAndLocalOnlyStorageExcludedFromBackup() async throws {
        let vocab = ["alpha", "beta"]
        let engine = SemanticIndexEngine()
        let v1 = SemanticNoteInput(id: "n1", path: "Notes/A.md", title: "A", body: "# A\n\nalpha")
        _ = await engine.reconcile(notes: [v1], modelID: "test-v1") { self.keywordEmbed($0, vocab: vocab) }
        let hash1 = engine.entries["n1"]?.hash

        let noop = await engine.reconcile(notes: [v1], modelID: "test-v1") { self.keywordEmbed($0, vocab: vocab) }
        XCTAssertEqual(noop.indexed, 0)

        let v2 = SemanticNoteInput(id: "n1", path: "Notes/A.md", title: "A", body: "# A\n\nbeta")
        let edited = await engine.reconcile(notes: [v2], modelID: "test-v1") { self.keywordEmbed($0, vocab: vocab) }
        XCTAssertEqual(edited.indexed, 1)
        XCTAssertNotEqual(engine.entries["n1"]?.hash, hash1)

        // Verify local-only disk persistence is excluded from iCloud backup.
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("dear-semantic-test-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }
        try engine.save(to: tempURL)
        let values = try tempURL.resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(values.isExcludedFromBackup, true)

        let reloaded = SemanticIndexEngine()
        reloaded.load(from: tempURL)
        XCTAssertEqual(reloaded.count, 1)
        XCTAssertEqual(reloaded.entries["n1"]?.hash, engine.entries["n1"]?.hash)

        let copied = SemanticIndexEngine()
        copied.replace(with: try XCTUnwrap(SemanticIndexEngine.entries(at: tempURL)))
        XCTAssertEqual(copied.entries, engine.entries)
        XCTAssertNil(SemanticIndexEngine.entries(at: tempURL.appendingPathExtension("missing")))
    }
}
