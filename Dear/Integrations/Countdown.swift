import Foundation

/// Event countdowns stored as notes in a Countdown folder. Same rules as `web/src/countdown.ts`.
enum Countdown {
    static let folderName = "Countdown"
    static let icon = "calendar"
    static let hidePastKey = "dear.countdown.hidePast"

    struct Event: Equatable {
        var name: String
        var date: String
        var icon: String
    }

    struct Fixture: Decodable {
        var today: String
        var body: String
        var fields: Fields
        var labels: [Label]
        var sort: [SortRow]
        var sorted: [String]
        var upcoming: [String]
        struct Fields: Decodable { var name: String; var date: String; var icon: String }
        struct Label: Decodable { var date: String; var days: Int; var label: String }
        struct SortRow: Decodable { var name: String; var date: String }
    }

    static let fixtures: Fixture? = {
        let url = Bundle.main.url(forResource: "countdown-fixtures", withExtension: "json")
            ?? Bundle(for: BundleToken.self).url(forResource: "countdown-fixtures", withExtension: "json")
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Fixture.self, from: data)
    }()

    static func isRoot(_ folder: String) -> Bool {
        folder.range(of: #"^Countdown(?: \d+)?$"#, options: .regularExpression) != nil
    }

    static func isTree(_ folder: String) -> Bool {
        guard let top = folder.split(separator: "/").first else { return false }
        return isRoot(String(top))
    }

    static func today(_ now: Date = Date()) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let parts = calendar.dateComponents([.year, .month, .day], from: now)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func body(_ event: Event) -> String {
        "---\ndate: \(quote(event.date))\nicon: \(knownIcon(event.icon))\n---\n\n# \(event.name)\n"
    }

    static func event(title: String, body: String) -> Event? {
        guard let date = field("date", in: body), valid(date) else { return nil }
        let icon = knownIcon(field("icon", in: body) ?? icon)
        let name = title == "Untitled" ? "" : title
        return Event(name: name, date: date, icon: icon)
    }

    static func knownIcon(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? icon : trimmed
    }

    static func days(from today: String, to date: String) -> Int? {
        guard let start = dayNumber(today), let end = dayNumber(date) else { return nil }
        return end - start
    }

    /// Days, then weeks, then months. Matches `countdownLabel` on the web.
    static func label(days: Int) -> String {
        if days == 0 { return "Today" }
        let span = abs(days)
        let amount: Int
        let unit: String
        if span < 14 {
            amount = span
            unit = span == 1 ? "day" : "days"
        } else if span < 60 {
            amount = max(2, Int((Double(span) / 7).rounded()))
            unit = amount == 1 ? "week" : "weeks"
        } else {
            amount = max(2, Int((Double(span) / 30.437).rounded()))
            unit = amount == 1 ? "month" : "months"
        }
        return days < 0 ? "\(amount) \(unit) ago" : "\(amount) \(unit) until"
    }

    static func sorted(_ events: [(name: String, date: String)], today: String) -> [(name: String, date: String)] {
        events.sorted { left, right in
            let leftDays = days(from: today, to: left.date) ?? Int.max
            let rightDays = days(from: today, to: right.date) ?? Int.max
            let leftPast = leftDays < 0
            let rightPast = rightDays < 0
            if leftPast != rightPast { return !leftPast }
            if leftDays != rightDays { return leftPast ? leftDays > rightDays : leftDays < rightDays }
            return left.name.localizedStandardCompare(right.name) == .orderedAscending
        }
    }

    static func hidePast() -> Bool {
        UserDefaults.standard.bool(forKey: hidePastKey)
    }

    static func setHidePast(_ hide: Bool) {
        UserDefaults.standard.set(hide, forKey: hidePastKey)
    }

    private static func field(_ key: String, in body: String) -> String? {
        guard let block = body.range(of: #"\A---\r?\n([\s\S]*?)\r?\n---"#, options: .regularExpression) else { return nil }
        let start = body.index(block.lowerBound, offsetBy: body[block.lowerBound...].hasPrefix("---\r\n") ? 5 : 4)
        let lines = body[start..<block.upperBound].split(whereSeparator: \.isNewline).dropLast()
        let prefix = key + ":"
        for line in lines {
            let text = String(line)
            guard text.hasPrefix(prefix) else { continue }
            var value = text.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
            if (value.hasPrefix("\"") && value.hasSuffix("\"") && value.count >= 2) || (value.hasPrefix("'") && value.hasSuffix("'") && value.count >= 2) {
                value = String(value.dropFirst().dropLast())
            }
            if value.isEmpty || value == ">" || value == "|" { return nil }
            return String(value)
        }
        return nil
    }

    private static func valid(_ iso: String) -> Bool {
        iso.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil && dayNumber(iso) != nil
    }

    private static func dayNumber(_ iso: String) -> Int? {
        let parts = iso.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        guard let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else { return nil }
        let start = calendar.date(from: DateComponents(year: 1970, month: 1, day: 1)) ?? date
        return calendar.dateComponents([.day], from: start, to: date).day
    }

    private static func quote(_ value: String) -> String {
        let clean = value
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\"", with: "")
            .replacingOccurrences(of: "\\", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return "\"\(clean)\""
    }

    private final class BundleToken: NSObject {}
}
