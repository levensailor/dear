import Foundation

/// CSV export and import for Gifts. Mirrors `web/src/giftsCsv.ts`; both check `shared/gifts-csv-fixtures.json`.
enum GiftsCSV {
    enum Column: String, CaseIterable, Identifiable, Hashable, Codable {
        case recipient
        case list
        case title
        case status
        case price
        case currency
        case store
        case url
        case hidden_where
        case notes
        case priority
        case quantity

        var id: String { rawValue }

        var label: String {
            switch self {
            case .recipient: "For"
            case .list: "List"
            case .title: "Item name (required)"
            case .status: "Status"
            case .price: "Price"
            case .currency: "Currency"
            case .store: "Store"
            case .url: "Link"
            case .hidden_where: "Hidden where"
            case .notes: "Notes"
            case .priority: "Priority"
            case .quantity: "Quantity"
            }
        }
    }

    struct ParsedRow: Equatable {
        let line: Int
        let cells: [String]
        let error: String?
    }

    struct Parsed: Equatable {
        let headers: [String]
        let rows: [ParsedRow]
        let fileError: String?
    }

    struct SkippedRow: Equatable, Identifiable {
        let line: Int
        let reason: String
        var id: String { "\(line):\(reason)" }
    }

    struct ImportPlan: Equatable {
        let ready: [Gifts.Fields]
        let skipped: [SkippedRow]
        let fileError: String?
    }

    /// Prefixes formula-like cells with a single quote so spreadsheets do not execute them.
    static func escapeFormula(_ value: String) -> String {
        guard let first = value.first else { return "" }
        if first == "=" || first == "+" || first == "-" || first == "@" || first == "\t" || first == "\r" {
            return "'" + value
        }
        return value
    }

    /// Reverses `escapeFormula` on import so an exported CSV round-trips cleanly.
    static func unescapeFormula(_ value: String) -> String {
        guard value.count >= 2, value.first == "'" else { return value }
        let second = value[value.index(after: value.startIndex)]
        if second == "=" || second == "+" || second == "-" || second == "@" || second == "\t" || second == "\r" {
            return String(value.dropFirst())
        }
        return value
    }

    /// RFC 4180 cell encoding with formula-injection escaping.
    static func escapeCell(_ value: String) -> String {
        let normalized = value.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let safe = escapeFormula(normalized)
        if safe.contains(",") || safe.contains("\"") || safe.contains("\n") || safe.contains("\r") {
            return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return safe
    }

    /// Exports either one list (when `list` is non-nil and non-empty) or every item to a safe CSV string.
    static func export(_ gifts: [Gifts.Fields], list: String? = nil) -> String {
        let items: [Gifts.Fields]
        if let list, !list.isEmpty {
            items = gifts.filter { Gifts.same($0.occasion, list) }
        } else {
            items = gifts
        }
        var lines = [Column.allCases.map(\.rawValue).joined(separator: ",")]
        for raw in items {
            let gift = Gifts.clean(raw)
            let cells = [
                gift.recipient,
                gift.occasion,
                gift.title,
                gift.status.rawValue,
                gift.price,
                gift.currency,
                gift.store,
                gift.url,
                gift.hiddenWhere,
                gift.notes,
                gift.priority.rawValue,
                String(gift.quantity),
            ]
            lines.append(cells.map(escapeCell).joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// RFC 4180 CSV parser that preserves embedded newlines inside quoted fields and flags malformed quoting.
    static func parse(_ raw: String) -> Parsed {
        let text = raw.hasPrefix("\u{FEFF}") ? String(raw.dropFirst()) : raw
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return Parsed(headers: [], rows: [], fileError: "The CSV file is empty.")
        }

        let chars = Array(text)
        var records: [ParsedRow] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var justClosedQuote = false
        var rowError: String?
        var line = 1
        var rowStartLine = 1
        var atFieldStart = true

        func pushRow() {
            row.append(field)
            field = ""
            let isEmpty = rowError == nil && row.count == 1 && row[0].isEmpty
            if !isEmpty {
                records.append(ParsedRow(line: rowStartLine, cells: row, error: rowError))
            }
            row = []
            rowError = nil
            justClosedQuote = false
            atFieldStart = true
        }

        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if inQuotes {
                if ch == "\"" {
                    if i + 1 < chars.count && chars[i + 1] == "\"" {
                        field.append("\"")
                        i += 2
                        continue
                    } else {
                        inQuotes = false
                        justClosedQuote = true
                    }
                } else if ch == "\r" {
                    field.append("\n")
                    if i + 1 < chars.count && chars[i + 1] == "\n" { i += 1 }
                    line += 1
                } else {
                    field.append(ch)
                    if ch == "\n" { line += 1 }
                }
                i += 1
                continue
            }

            if justClosedQuote {
                if ch == "," {
                    row.append(field)
                    field = ""
                    justClosedQuote = false
                    atFieldStart = true
                } else if ch == "\r" || ch == "\n" {
                    if ch == "\r" && i + 1 < chars.count && chars[i + 1] == "\n" { i += 1 }
                    line += 1
                    pushRow()
                    rowStartLine = line
                } else if ch == " " || ch == "\t" {
                    // Tolerate trailing spaces after closing quote.
                } else {
                    if rowError == nil { rowError = "Unexpected character after closing quote" }
                    field.append(ch)
                }
                i += 1
                continue
            }

            if atFieldStart && ch == "\"" {
                inQuotes = true
                atFieldStart = false
            } else if ch == "," {
                row.append(field)
                field = ""
                atFieldStart = true
            } else if ch == "\r" || ch == "\n" {
                if ch == "\r" && i + 1 < chars.count && chars[i + 1] == "\n" { i += 1 }
                line += 1
                pushRow()
                rowStartLine = line
            } else if ch == "\"" {
                if rowError == nil { rowError = "Unescaped quote inside unquoted field" }
                field.append(ch)
                atFieldStart = false
            } else {
                field.append(ch)
                atFieldStart = false
            }
            i += 1
        }

        if inQuotes && rowError == nil {
            rowError = "Unterminated quoted field"
        }
        if !field.isEmpty || !row.isEmpty || rowError != nil {
            pushRow()
        }

        guard let headerRow = records.first else {
            return Parsed(headers: [], rows: [], fileError: "The CSV file is empty.")
        }
        if let err = headerRow.error {
            return Parsed(headers: [], rows: [], fileError: "Header row (line \(headerRow.line)): \(err).")
        }
        let headers = headerRow.cells.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        if !headers.contains(where: { !$0.isEmpty }) {
            return Parsed(headers: [], rows: [], fileError: "The CSV header row is empty.")
        }
        let dataRows = Array(records.dropFirst())
        if dataRows.isEmpty {
            return Parsed(headers: headers, rows: [], fileError: "No gift rows found in this CSV.")
        }
        return Parsed(headers: headers, rows: dataRows, fileError: nil)
    }

    private static let headerAliases: [Column: [String]] = [
        .recipient: ["recipient", "for", "person", "who", "to", "giftee", "recipient name", "owner"],
        .list: ["list", "list name", "wishlist", "wish list", "registry", "occasion", "event", "holiday"],
        .title: ["title", "gift", "item", "gift idea", "item name", "product", "product name", "name"],
        .status: ["status", "state", "stage", "purchased", "bought", "claimed", "wrapped", "given"],
        .price: ["price", "cost", "amount", "est. price", "estimated price", "unit price"],
        .currency: ["currency", "curr"],
        .store: ["store", "shop", "retailer", "vendor", "merchant", "where to buy", "brand"],
        .url: ["url", "link", "product url", "product link", "website", "web link", "buy link"],
        .hidden_where: ["hidden_where", "hidden where", "hidden", "hiding spot", "hiding place", "location", "stored"],
        .notes: ["notes", "note", "comments", "comment", "details", "memo", "description"],
        .priority: ["priority", "must have", "importance"],
        .quantity: ["quantity", "qty", "count", "desired quantity"],
    ]

    private static func normalizeHeader(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: #"[\s_-]+"#, with: " ", options: .regularExpression)
    }

    /// Guesses column indices for Dear, Google Sheets, and ThingsToGetMe CSV exports.
    static func suggestMapping(headers: [String]) -> [Column: Int] {
        var mapping: [Column: Int] = [:]
        var used = Set<Int>()
        let normalized = headers.map(normalizeHeader)
        for column in Column.allCases {
            let aliases = (headerAliases[column] ?? []).map(normalizeHeader)
            if let idx = normalized.indices.first(where: { !used.contains($0) && aliases.contains(normalized[$0]) }) {
                mapping[column] = idx
                used.insert(idx)
            }
        }
        return mapping
    }

    private static func importStatus(_ raw: String) -> Gifts.Status {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: #"[\s-]+"#, with: "_", options: .regularExpression)
        if value.isEmpty { return .idea }
        switch value {
        case "yes", "true", "purchased", "bought", "claimed": return .ordered
        case "no", "false", "unclaimed", "open", "need_to_buy": return .toBuy
        case "wanted", "want", "wish": return .idea
        case "delivered", "done", "gifted", "received", "received/given", "received_/_given": return .given
        case "arrived": return .toWrap
        default: return Gifts.cleanStatus(value)
        }
    }

    private static func importPriority(_ raw: String) -> Gifts.Priority {
        ["must", "must have", "high", "yes", "true"].contains(raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) ? .must : .nice
    }

    /// Validates and converts parsed CSV rows into cleaned `Gifts.Fields`, collecting skipped rows with reasons.
    static func planImport(
        parsed: Parsed,
        mapping: [Column: Int],
        targetList: String,
        defaultCurrency: String
    ) -> ImportPlan {
        if let err = parsed.fileError {
            return ImportPlan(ready: [], skipped: [], fileError: err)
        }
        guard mapping[.title] != nil else {
            return ImportPlan(ready: [], skipped: [], fileError: "Choose a column for Item name before importing.")
        }

        var ready: [Gifts.Fields] = []
        var skipped: [SkippedRow] = []
        let fallbackList = Gifts.cleanName(targetList)
        let fallbackCurrency = Gifts.cleanCurrency(defaultCurrency)

        func cellAt(_ cells: [String], _ column: Column) -> String {
            guard let idx = mapping[column], idx >= 0, idx < cells.count else { return "" }
            return unescapeFormula(cells[idx])
        }

        for row in parsed.rows {
            if let err = row.error {
                skipped.append(SkippedRow(line: row.line, reason: err))
                continue
            }
            if row.cells.count > parsed.headers.count {
                let extra = row.cells.dropFirst(parsed.headers.count)
                if extra.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
                    skipped.append(SkippedRow(line: row.line, reason: "Unexpected extra columns"))
                    continue
                }
            }

            let title = Gifts.cleanLine(cellAt(row.cells, .title), max: Gifts.Limit.title)
            if title.isEmpty {
                skipped.append(SkippedRow(line: row.line, reason: "Missing item name"))
                continue
            }

            let rawPrice = cellAt(row.cells, .price).trimmingCharacters(in: .whitespacesAndNewlines)
            let price = rawPrice.isEmpty ? "" : Gifts.cleanMoney(rawPrice)
            if !rawPrice.isEmpty && price.isEmpty {
                skipped.append(SkippedRow(line: row.line, reason: "Invalid price \"\(rawPrice)\""))
                continue
            }

            let rawUrl = cellAt(row.cells, .url).trimmingCharacters(in: .whitespacesAndNewlines)
            let url = rawUrl.isEmpty ? "" : Gifts.cleanURL(rawUrl)
            if !rawUrl.isEmpty && url.isEmpty {
                skipped.append(SkippedRow(line: row.line, reason: "Invalid URL \"\(rawUrl)\""))
                continue
            }

            let rawList = Gifts.cleanName(cellAt(row.cells, .list))
            let rawCurrency = cellAt(row.cells, .currency).trimmingCharacters(in: .whitespacesAndNewlines)

            ready.append(Gifts.clean(Gifts.Fields(
                title: title,
                recipient: cellAt(row.cells, .recipient),
                occasion: rawList.isEmpty ? fallbackList : rawList,
                status: importStatus(cellAt(row.cells, .status)),
                store: cellAt(row.cells, .store),
                url: url,
                price: price,
                currency: rawCurrency.isEmpty ? fallbackCurrency : Gifts.cleanCurrency(rawCurrency),
                hiddenWhere: cellAt(row.cells, .hidden_where),
                notes: cellAt(row.cells, .notes),
                priority: importPriority(cellAt(row.cells, .priority)),
                quantity: Gifts.cleanQuantity(cellAt(row.cells, .quantity))
            )))
        }

        return ImportPlan(ready: ready, skipped: skipped, fileError: nil)
    }
}
