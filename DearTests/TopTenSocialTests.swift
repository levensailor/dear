import CloudKit
import XCTest

final class TopTenSocialTests: XCTestCase {
    private struct Fixtures: Decodable {
        struct Normalize: Decodable { var input: String; var expected: String }
        struct Duplicate: Decodable { var items: [String]; var duplicate: [String]? }
        struct RankOff: Decodable { var name: String; var owner: [String]; var friend: [String]; var score: Int; var emojiGrid: String }
        struct TasteMatch: Decodable {
            var name: String
            var owner: [String]
            var friend: [String]
            var percent: Int
            var sharedTop3: [String]
            var biggestGapItem: String?
            var hotTakeItem: String?
            var noOverlap: Bool
        }
        struct ShareCard: Decodable {
            var topic: String
            var emojiGrid: String
            var score: Int
            var token: String
            var expectedRankOff: String
            var expectedTasteMatch: String
        }
        var normalize: [Normalize]
        var duplicates: [Duplicate]
        var rankOff: [RankOff]
        var tasteMatch: [TasteMatch]
        var shareCard: ShareCard
    }

    private func fixtures() throws -> Fixtures {
        let bundle = Bundle(for: Self.self)
        let url = try XCTUnwrap(
            bundle.url(forResource: "topten-social-fixtures", withExtension: "json")
            ?? bundle.url(forResource: "topten-social-fixtures", withExtension: "json", subdirectory: "shared")
        )
        return try JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: url))
    }

    func testNormalizationMatchesSharedFixtures() throws {
        for row in try fixtures().normalize {
            XCTAssertEqual(TopTenSocial.normalize(row.input), row.expected, row.input)
        }
    }

    func testDuplicateDetectionMatchesSharedFixtures() throws {
        for row in try fixtures().duplicates {
            let found = TopTenSocial.detectDuplicate(row.items)
            if let expected = row.duplicate {
                XCTAssertEqual(found?.0, expected[0])
                XCTAssertEqual(found?.1, expected[1])
            } else {
                XCTAssertNil(found)
            }
        }
    }

    func testRankOffScoringAndGridMatchSharedFixtures() throws {
        for row in try fixtures().rankOff {
            let result = TopTenSocial.computeRankOff(owner: row.owner, friend: row.friend)
            XCTAssertEqual(result.score, row.score, "\(row.name) score")
            XCTAssertEqual(result.emojiGrid, row.emojiGrid, "\(row.name) grid")
        }
    }

    func testTasteMatchRBOExtAndReasonsMatchSharedFixtures() throws {
        for row in try fixtures().tasteMatch {
            let result = TopTenSocial.computeTasteMatch(owner: row.owner, friend: row.friend, p: 0.9)
            XCTAssertEqual(result.percent, row.percent, "\(row.name) percent")
            XCTAssertEqual(result.sharedTop3, row.sharedTop3, "\(row.name) sharedTop3")
            XCTAssertEqual(result.biggestGap?.item, row.biggestGapItem, "\(row.name) biggestGap")
            XCTAssertEqual(result.hotTake?.item, row.hotTakeItem, "\(row.name) hotTake")
            XCTAssertEqual(result.noOverlap, row.noOverlap, "\(row.name) noOverlap")
        }
    }

    func testShareCardAndResponseParsing() throws {
        let s = try fixtures().shareCard
        XCTAssertEqual(TopTenSocial.rankOffShareText(topic: s.topic, emojiGrid: s.emojiGrid, score: s.score, token: s.token), s.expectedRankOff)
        XCTAssertEqual(TopTenSocial.tasteMatchShareText(topic: s.topic, percent: s.score), s.expectedTasteMatch)

        let parsed = TopTenResponseItem.parse(
            id: "r1",
            challenge: s.token,
            displayName: "  Sam   Smith  ",
            order: ["Radiohead", "Bjork", "Robyn"],
            score: 88,
            created: Date(timeIntervalSince1970: 1000)
        )
        XCTAssertEqual(parsed?.displayName, "Sam Smith")
        XCTAssertEqual(parsed?.score, 88)
        XCTAssertNil(TopTenResponseItem.parse(id: "r2", challenge: "", displayName: "Sam", order: ["A"], score: 50, created: nil))
    }

    func testRequireSavedReturnsTheChallengeRecordSavedUnderTheToken() throws {
        let id = CKRecord.ID(recordName: UUID().uuidString)
        let record = CKRecord(recordType: TopTenSocial.challengeRecordType, recordID: id)
        let saved = try TopTenSocial.requireSaved([id: .success(record)], id: id)
        XCTAssertEqual(saved.recordID.recordName, id.recordName)
        XCTAssertEqual(saved.recordType, "DearTopTenChallenge")
    }

    func testRequireSavedThrowsWhenCloudKitRefusesTheRecord() {
        let id = CKRecord.ID(recordName: UUID().uuidString)
        let refused = CKError(.serverRejectedRequest, userInfo: [NSLocalizedDescriptionKey: "Did not find record type: DearTopTenChallenge"])
        XCTAssertThrowsError(try TopTenSocial.requireSaved([id: .failure(refused)], id: id)) { error in
            XCTAssertEqual((error as? CKError)?.code, .serverRejectedRequest)
        }
    }

    func testRequireSavedThrowsWhenTheTokenIsMissingFromResults() {
        let id = CKRecord.ID(recordName: UUID().uuidString)
        let other = CKRecord.ID(recordName: UUID().uuidString)
        let record = CKRecord(recordType: TopTenSocial.challengeRecordType, recordID: other)
        XCTAssertThrowsError(try TopTenSocial.requireSaved([other: .success(record)], id: id)) { error in
            XCTAssertEqual((error as? CKError)?.code, .unknownItem)
        }
    }
}
