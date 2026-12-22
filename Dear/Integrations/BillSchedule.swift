import Foundation

/// When a bill was last paid and how often it comes, saved on the account as `paid`, `every`, and `unit`.
/// Same rules as `web/src/bills.ts`, checked by `shared/bill-fixtures.json`.
struct BillSchedule: Equatable {
    enum Unit: String, CaseIterable { case day, week, month, year }

    var paid: String
    var every: Int
    var unit: Unit

    static let defaultEvery = 1
    static let defaultUnit = Unit.month
    private static let everyRange = 1...120

    /// A schedule needs a real paid date. A missing or broken interval means once a month.
    static func parse(paid: String?, every: String?, unit: String?) -> BillSchedule? {
        guard let paid, valid(paid) else { return nil }
        var count = defaultEvery
        if let every, every.range(of: #"^[0-9]+$"#, options: .regularExpression) != nil, let value = Int(every), everyRange.contains(value) {
            count = value
        }
        return BillSchedule(paid: paid, every: count, unit: unit.flatMap(Unit.init(rawValue:)) ?? defaultUnit)
    }

    /// Days from `today` until the next bill. Negative once it is late.
    func days(from today: String) -> Int? {
        guard let due = Self.add(paid, every: every, unit: unit), let end = Self.dayNumber(due), let start = Self.dayNumber(today) else { return nil }
        return end - start
    }

    /// The account's front matter lines for this schedule.
    var lines: [String] { ["paid: \"\(paid)\"", "every: \(every)", "unit: \(unit.rawValue)"] }

    /// A Gmail statement for a newer month than the last one, and after the paid date, counts as paid.
    static func resets(_ schedule: BillSchedule?, before: String, after: String) -> Bool {
        guard let schedule, !after.isEmpty else { return false }
        return after > before && after > String(schedule.paid.prefix(7))
    }

    static func today(_ now: Date = Date()) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let parts = calendar.dateComponents([.year, .month, .day], from: now)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    private static var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return calendar
    }

    private static func parts(_ iso: String) -> (year: Int, month: Int, day: Int)? {
        let values = iso.split(separator: "-").compactMap { Int($0) }
        guard iso.count == 10, values.count == 3 else { return nil }
        return (values[0], values[1], values[2])
    }

    private static func format(_ date: Date) -> String {
        let p = utc.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", p.year ?? 0, p.month ?? 0, p.day ?? 0)
    }

    private static func valid(_ value: String) -> Bool {
        guard let p = parts(value), (1...12).contains(p.month), p.day >= 1,
              let date = utc.date(from: DateComponents(year: p.year, month: p.month, day: p.day)) else { return false }
        return format(date) == value
    }

    /// The paid date moved on by the interval. A month or year landing past the month's end stops on its last day.
    static func add(_ paid: String, every: Int, unit: Unit) -> String? {
        guard let p = parts(paid), let start = utc.date(from: DateComponents(year: p.year, month: p.month, day: p.day)) else { return nil }
        let next: Date?
        switch unit {
        case .day: next = utc.date(byAdding: .day, value: every, to: start)
        case .week: next = utc.date(byAdding: .day, value: every * 7, to: start)
        case .month: next = utc.date(byAdding: .month, value: every, to: start)
        case .year: next = utc.date(byAdding: .year, value: every, to: start)
        }
        return next.map(format)
    }

    private static func dayNumber(_ iso: String) -> Int? {
        guard let p = parts(iso), let date = utc.date(from: DateComponents(year: p.year, month: p.month, day: p.day)) else { return nil }
        return Int((date.timeIntervalSince1970 / 86_400).rounded(.down))
    }
}
