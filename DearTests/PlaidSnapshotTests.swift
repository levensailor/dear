import XCTest

final class PlaidSnapshotTests: XCTestCase {
    private struct Fixtures: Decodable {
        struct Overlay: Decodable { var gmail: String; var merged: String }
        struct Point: Decodable { var period: String; var amount: String }
        var snapshot: Snapshot
        var overlay: Overlay
        struct Snapshot: Decodable {
            var items: [Item]
            var accounts: [Account]
            var upcoming: [Stream]
            var subscriptions: [Stream]
            var months: [MonthRow]
            var reconnect: Bool
        }
        struct Item: Decodable { var institution: String }
        struct Account: Decodable { var current: String }
        struct Stream: Decodable { var merchant: String; var predicted_next_date: String }
        struct MonthRow: Decodable { var months: [Point] }
    }

    func testSharedSnapshotMatchesTheWeb() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "plaid-snapshot-fixtures", withExtension: "json"))
        let fixtures = try JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: url))
        XCTAssertEqual(fixtures.snapshot.items.first?.institution, "First Platypus Bank")
        XCTAssertEqual(fixtures.snapshot.accounts.first?.current, "120.50")
        XCTAssertEqual(fixtures.snapshot.upcoming.first?.predicted_next_date, "2027-01-02")
        XCTAssertEqual(fixtures.snapshot.subscriptions.first?.merchant, "Netflix")
        XCTAssertEqual(fixtures.snapshot.months.first?.months.first?.amount, "40.00")
        XCTAssertFalse(fixtures.snapshot.reconnect)
        XCTAssertEqual(fixtures.overlay.gmail, "2026-11:91.75,2026-12:97.30")
        XCTAssertEqual(fixtures.overlay.merged, "2026-11:91.75,2026-12:40.00")
    }
}
