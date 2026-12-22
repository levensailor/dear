import XCTest

final class BillScheduleTests: XCTestCase {
    private struct Fixtures: Decodable {
        struct Schedule: Decodable { var paid: String; var every: Int; var unit: String }
        struct Parse: Decodable { var paid: String?; var every: String?; var unit: String?; var schedule: Schedule? }
        struct Status: Decodable { var paid: String; var every: Int; var unit: String; var today: String; var days: Int }
        struct Reset: Decodable { var paid: String?; var before: String; var after: String; var resets: Bool }
        var schedules: [Parse]
        var status: [Status]
        var resets: [Reset]
    }

    private func fixtures() throws -> Fixtures {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "bill-fixtures", withExtension: "json"))
        return try JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: url))
    }

    func testParseMatchesTheWeb() throws {
        for row in try fixtures().schedules {
            let expected = row.schedule.map { BillSchedule(paid: $0.paid, every: $0.every, unit: BillSchedule.Unit(rawValue: $0.unit) ?? .month) }
            XCTAssertEqual(BillSchedule.parse(paid: row.paid, every: row.every, unit: row.unit), expected, row.paid ?? "nil")
        }
    }

    func testCountdownMatchesTheWeb() throws {
        for row in try fixtures().status {
            let schedule = BillSchedule(paid: row.paid, every: row.every, unit: try XCTUnwrap(BillSchedule.Unit(rawValue: row.unit)))
            XCTAssertEqual(schedule.days(from: row.today), row.days, "\(row.paid) \(row.every) \(row.unit) from \(row.today)")
        }
    }

    func testStatementResetMatchesTheWeb() throws {
        for row in try fixtures().resets {
            let schedule = row.paid.map { BillSchedule(paid: $0, every: 1, unit: .month) }
            XCTAssertEqual(BillSchedule.resets(schedule, before: row.before, after: row.after), row.resets, "\(row.before) to \(row.after)")
        }
    }
}
