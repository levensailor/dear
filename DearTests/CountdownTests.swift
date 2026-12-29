import XCTest

final class CountdownTests: XCTestCase {
    func testCountdownsMatchTheWeb() throws {
        let fixture = try XCTUnwrap(Countdown.fixtures)
        let event = try XCTUnwrap(Countdown.event(title: fixture.fields.name, body: fixture.body))
        XCTAssertEqual(event.name, fixture.fields.name)
        XCTAssertEqual(event.date, fixture.fields.date)
        XCTAssertEqual(event.icon, fixture.fields.icon)
        XCTAssertEqual(Countdown.body(event), fixture.body)
        for row in fixture.labels {
            XCTAssertEqual(Countdown.days(from: fixture.today, to: row.date), row.days, row.date)
            XCTAssertEqual(Countdown.label(days: row.days), row.label, row.date)
        }
        let sorted = Countdown.sorted(fixture.sort.map { ($0.name, $0.date) }, today: fixture.today).map(\.name)
        XCTAssertEqual(sorted, fixture.sorted)
        let upcoming = Countdown.sorted(fixture.sort.filter { (Countdown.days(from: fixture.today, to: $0.date) ?? -1) >= 0 }.map { ($0.name, $0.date) }, today: fixture.today).map(\.name)
        XCTAssertEqual(upcoming, fixture.upcoming)
        XCTAssertTrue(Countdown.isRoot("Countdown"))
        XCTAssertTrue(Countdown.isRoot("Countdown 2"))
        XCTAssertFalse(Countdown.isRoot("Countdown Old"))
        XCTAssertTrue(Countdown.isTree("Countdown/Trip"))
    }
}
