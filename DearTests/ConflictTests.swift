import XCTest

final class ConflictTests: XCTestCase {
    private let earlier = Date(timeIntervalSince1970: 1_000)
    private let later = Date(timeIntervalSince1970: 2_000)

    private func decide(local: String, remote: String, base: String?, editing: Bool = false,
                        localModified: Date? = nil, remoteModified: Date? = nil) -> Conflict.Decision {
        Conflict.decide(local: local, localModified: localModified ?? earlier, editing: editing,
                        remote: remote, remoteModified: remoteModified ?? earlier,
                        base: base.map(Conflict.hash))
    }

    func testHashIsHexSHA256() {
        XCTAssertEqual(Conflict.hash(""), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
    }

    func testSameTextAdoptsTheServer() {
        XCTAssertEqual(decide(local: "a", remote: "a", base: nil), .adoptRemote)
        XCTAssertEqual(decide(local: "a", remote: "a", base: "b"), .adoptRemote)
    }

    func testNoBaseFallsBackToLegacy() {
        XCTAssertEqual(decide(local: "a", remote: "b", base: nil), .legacy)
    }

    func testOnlyOneSideChanged() {
        XCTAssertEqual(decide(local: "edited here", remote: "base", base: "base"), .keepLocal)
        XCTAssertEqual(decide(local: "base", remote: "edited there", base: "base"), .adoptRemote)
    }

    func testBothChangedKeepsTheNewestAndCopiesTheOther() {
        XCTAssertEqual(decide(local: "mine", remote: "theirs", base: "base", localModified: later, remoteModified: earlier), .keepLocalCopyRemote)
        XCTAssertEqual(decide(local: "mine", remote: "theirs", base: "base", localModified: earlier, remoteModified: earlier), .keepLocalCopyRemote)
        XCTAssertEqual(decide(local: "mine", remote: "theirs", base: "base", localModified: earlier, remoteModified: later), .adoptRemoteCopyLocal)
    }

    func testBothChangedWhileEditingNeverReplacesTheText() {
        XCTAssertEqual(decide(local: "mine", remote: "theirs", base: "base", editing: true, localModified: earlier, remoteModified: later), .keepLocalCopyRemote)
    }

    func testCopyKeepsTheRestOfTheNote() {
        XCTAssertEqual(Conflict.copyBody("## Plan\n- one\n- two\n"), "## Plan (conflict copy)\n- one\n- two\n")
    }
}
