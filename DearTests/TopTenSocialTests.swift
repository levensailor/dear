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
        struct GroupMember: Decodable { var name: String; var items: [String] }
        struct GroupRank: Decodable, Equatable { var item: String; var points: Int; var count: Int }
        struct GroupControversy: Decodable { var item: String; var highRank: Int; var highBy: String; var lowRank: Int; var lowBy: String }
        struct GroupMatch: Decodable, Equatable { var name: String; var percent: Int }
        struct GroupCase: Decodable {
            var name: String
            var members: [GroupMember]
            var consensus: [String]
            var ranking: [GroupRank]
            var matches: [GroupMatch]
            var controversial: GroupControversy?
            var closest: GroupMatch?
            var outlier: GroupMatch?
        }
        struct GroupShare: Decodable { var topic: String; var memberCount: Int; var percent: Int; var expected: String }
        var normalize: [Normalize]
        var duplicates: [Duplicate]
        var rankOff: [RankOff]
        struct OwnerKey: Decodable { var key: String; var hash: String }
        var tasteMatch: [TasteMatch]
        var groupConsensus: [GroupCase]
        var groupShare: GroupShare
        var shareCard: ShareCard
        var ownerKey: OwnerKey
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

    func testGroupConsensusAndFunStatsMatchSharedFixtures() throws {
        let all = try fixtures()
        for row in all.groupConsensus {
            let members = row.members.map { TopTenGroupMember(name: $0.name, items: $0.items) }
            let result = TopTenSocial.computeGroupConsensus(members, p: 0.9)
            XCTAssertEqual(result.memberCount, row.members.count, "\(row.name) memberCount")
            XCTAssertEqual(result.consensus, row.consensus, "\(row.name) consensus")
            XCTAssertEqual(
                result.ranking.map { Fixtures.GroupRank(item: $0.item, points: $0.points, count: $0.count) },
                row.ranking,
                "\(row.name) ranking"
            )
            XCTAssertEqual(result.matches.map { Fixtures.GroupMatch(name: $0.name, percent: $0.percent) }, row.matches, "\(row.name) matches")
            XCTAssertEqual(result.controversial?.item, row.controversial?.item, "\(row.name) controversial")
            XCTAssertEqual(result.controversial?.highRank, row.controversial?.highRank, "\(row.name) controversial highRank")
            XCTAssertEqual(result.controversial?.highBy, row.controversial?.highBy, "\(row.name) controversial highBy")
            XCTAssertEqual(result.controversial?.lowRank, row.controversial?.lowRank, "\(row.name) controversial lowRank")
            XCTAssertEqual(result.controversial?.lowBy, row.controversial?.lowBy, "\(row.name) controversial lowBy")
            XCTAssertEqual(result.closest.map { Fixtures.GroupMatch(name: $0.name, percent: $0.percent) }, row.closest, "\(row.name) closest")
            XCTAssertEqual(result.outlier.map { Fixtures.GroupMatch(name: $0.name, percent: $0.percent) }, row.outlier, "\(row.name) outlier")
        }
        let s = all.groupShare
        XCTAssertEqual(TopTenSocial.groupShareText(topic: s.topic, memberCount: s.memberCount, percent: s.percent), s.expected)
    }

    func testGroupMembersPutOwnerFirstThenResponsesOldestFirst() {
        func response(_ id: String, _ name: String, _ at: TimeInterval) -> TopTenResponseItem {
            TopTenResponseItem(id: id, challenge: "t", displayName: name, order: ["X", "Y", "Z"], score: 0, created: Date(timeIntervalSince1970: at))
        }
        let responses = [response("b", "Late", 2), response("a", "Early", 1), response("c", "Tie", 1)]
        XCTAssertEqual(TopTenSocial.groupMembers(ownerName: "Jeff", ownerItems: ["A", "B", "C"], responses: responses).map(\.name), ["Jeff", "Early", "Tie", "Late"])
        XCTAssertEqual(TopTenSocial.groupMembers(ownerName: " ", ownerItems: ["A", "B", "C"], responses: []).map(\.name), ["Owner"])
        XCTAssertEqual(TopTenSocial.groupMembers(ownerName: "Jeff", ownerItems: [], responses: responses).map(\.name), ["Early", "Tie", "Late"])
    }

    func testGroupModeRoundTripsThroughSnapshotCoding() throws {
        let snapshot = TopTenChallengeSnapshot(token: "t", listID: "l", title: "Concerts", items: [], mode: .group, ownerName: "", expires: Date(), revoked: false)
        let decoded = try JSONDecoder().decode(TopTenChallengeSnapshot.self, from: JSONEncoder().encode(snapshot))
        XCTAssertEqual(decoded.mode, .group)
        XCTAssertEqual(TopTenChallengeMode(rawValue: "group"), .group)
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

    func testOwnerKeyHashMatchesSharedFixture() throws {
        let f = try fixtures().ownerKey
        XCTAssertEqual(TopTenSocial.hashKey(f.key), f.hash)
    }

    func testGeneratedOwnerKeysAreRandom256BitHex() {
        let a = TopTenSocial.generateOwnerKey()
        let b = TopTenSocial.generateOwnerKey()
        XCTAssertNotNil(a.range(of: "^[0-9a-f]{64}$", options: .regularExpression))
        XCTAssertNotEqual(a, b)
    }

    func testOwnerResponsesRequestSendsTheKeyAsAHeaderNotInTheURL() {
        let key = String(repeating: "c", count: 64)
        let request = TopTenSocial.ownerResponsesRequest(token: "11111111-2222-3333-4444-555555555555", ownerKey: key)
        XCTAssertEqual(request.url?.absoluteString, "https://my.dearnotes.app/api/topten/owner?t=11111111-2222-3333-4444-555555555555")
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-Dear-Owner-Key"), key)
        XCTAssertEqual(request.httpMethod ?? "GET", "GET")
    }

    func testParseOwnerResponsesReadsTheServerShape() throws {
        let json = """
        {"state":"ready","responses":[
          {"id":"r1","displayName":"Sam","order":["Radiohead","Bjork","Robyn"],"score":55,"created":2000},
          {"id":"r2","displayName":"Alex","order":["Bjork","Frank Ocean","Robyn"],"score":60,"created":5000}
        ]}
        """
        let items = try XCTUnwrap(TopTenSocial.parseOwnerResponses(Data(json.utf8), token: "t1"))
        XCTAssertEqual(items.map(\.displayName), ["Alex", "Sam"])
        XCTAssertEqual(items[0].created, Date(timeIntervalSince1970: 5))
        XCTAssertEqual(items[1].order, ["Radiohead", "Bjork", "Robyn"])
        XCTAssertNil(TopTenSocial.parseOwnerResponses(Data(#"{"state":"unauthorized"}"#.utf8), token: "t1"))
    }

    func testSnapshotsSavedBeforeOwnerKeysStillDecode() throws {
        let legacy = #"{"token":"t1","listID":"l1","title":"Concerts","items":["A","B","C"],"mode":"guess_mine","ownerName":"","expires":0,"revoked":false}"#
        let snapshot = try JSONDecoder().decode(TopTenChallengeSnapshot.self, from: Data(legacy.utf8))
        XCTAssertNil(snapshot.ownerKey)
        XCTAssertEqual(snapshot.mode, .guessMine)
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
