import AVFoundation
import XCTest

private struct StubVoiceTranscriber: VoiceTranscriber {
    let output: String

    func transcribe(audioURL: URL) async throws -> String {
        let file = try AVAudioFile(forReading: audioURL)
        XCTAssertGreaterThan(file.length, 0)
        return output
    }
}

@MainActor
private final class VoiceTestLibrary: NoteLibrary {
    struct Entry {
        var note: LibraryNote
        var body: String
    }

    var entries: [Entry] = []

    func search(_ query: String, folder: String?, tag: String?, includeBoards: Bool, limit: Int) -> [LibraryNote] {
        entries.filter { query.isEmpty || $0.body.localizedCaseInsensitiveContains(query) }
            .filter { folder == nil || $0.note.folder == folder }
            .prefix(limit).map(\.note)
    }

    func folders() -> [FolderCount] {
        Dictionary(grouping: entries.filter { !$0.note.folder.isEmpty }, by: \.note.folder)
            .map { FolderCount(folder: $0.key, notes: $0.value.count) }
    }

    func note(id: UUID) -> LibraryNote? { entries.first { $0.note.id == id }?.note }
    func note(titled title: String) -> LibraryNote? { entries.first { $0.note.title.lowercased() == title.lowercased() }?.note }
    func body(_ id: UUID) -> String? { entries.first { $0.note.id == id }?.body }
    func editProblem(_ id: UUID) -> String? { nil }

    func create(title: String, body: String, folder: String) -> UUID? {
        let id = UUID()
        entries.append(Entry(note: LibraryNote(id: id, title: title, folder: folder, modified: Date(), snippet: body), body: body))
        return id
    }

    func save(_ id: UUID, body: String) -> Bool {
        guard let i = entries.firstIndex(where: { $0.note.id == id }) else { return false }
        entries[i].body = body
        return true
    }
}

@MainActor
final class VoiceCaptureTests: XCTestCase {
    private func bundledSampleURL() throws -> URL {
        let bundle = Bundle(for: VoiceCaptureTests.self)
        return try XCTUnwrap(bundle.url(forResource: "voice-sample", withExtension: "wav"))
    }

    private func tempCopyOfSample() throws -> URL {
        let src = try bundledSampleURL()
        let dst = FileManager.default.temporaryDirectory
            .appendingPathComponent("voice-test-\(UUID().uuidString).wav")
        try FileManager.default.copyItem(at: src, to: dst)
        return dst
    }

    func testBundledSampleClipIsReadableAudio() throws {
        let url = try bundledSampleURL()
        let file = try AVAudioFile(forReading: url)
        XCTAssertEqual(file.processingFormat.channelCount, 1)
        XCTAssertEqual(file.fileFormat.sampleRate, 16_000, accuracy: 1.0)
        XCTAssertGreaterThan(file.length, 0)
    }

    func testTranscriptToInboxNoteSavesAndDropsTempAudio() async throws {
        let library = VoiceTestLibrary()
        let actions = NoteActions(library: library)
        let tempAudio = try tempCopyOfSample()
        let transcriber = StubVoiceTranscriber(output: "  Pick up coffee beans\nAnd oat milk on the way home.  ")

        let note = try await VoiceCaptureNote.save(audioURL: tempAudio, transcriber: transcriber, actions: actions)

        XCTAssertEqual(note.folder, NoteActions.inboxFolder)
        XCTAssertEqual(note.title, "Pick up coffee beans")
        XCTAssertEqual(library.body(note.id), "# Pick up coffee beans\n\nPick up coffee beans\nAnd oat milk on the way home.\n")
        XCTAssertFalse(FileManager.default.fileExists(atPath: tempAudio.path))
    }

    func testEmptyTranscriptThrowsAndStillDropsTempAudio() async throws {
        let library = VoiceTestLibrary()
        let actions = NoteActions(library: library)
        let tempAudio = try tempCopyOfSample()
        let transcriber = StubVoiceTranscriber(output: "   \n  ")

        do {
            _ = try await VoiceCaptureNote.save(audioURL: tempAudio, transcriber: transcriber, actions: actions)
            XCTFail("Expected emptyTranscript error")
        } catch let error as VoiceCaptureError {
            XCTAssertEqual(error, .emptyTranscript)
        }
        XCTAssertTrue(library.entries.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: tempAudio.path))
    }
}
