import Foundation

/// Substitutes `{{field}}` placeholders from a row of data.
///
/// This is what turns one design into a class set. A teacher lays out a name
/// tag once with `{{name}}` on it, pastes thirty names, and prints thirty
/// different labels in a single run.
///
/// The syntax is deliberately tiny, because it has to be explicable in one line
/// of on-screen help:
///
/// ```text
/// {{name}}            the field called "name"
/// {{name|Guest}}      that field, or "Guest" when the row has no value
/// {{#}}               the row number, counting from 1
/// {{date}} {{time}}   today's date and the current time, localised
/// ```
///
/// An unknown field with no fallback is left standing, so a typo shows up as
/// `{{naem}}` on the preview rather than as a silently blank label.
public enum PlaceholderResolver {
    /// Row number, one-based.
    public static let rowNumberKey = "#"
    /// Today's date, formatted for the current locale.
    public static let dateKey = "date"
    /// The current time, formatted for the current locale.
    public static let timeKey = "time"

    /// Keys that come from the environment rather than the data.
    public static let builtInKeys: Set<String> = [rowNumberKey, dateKey, timeKey]

    /// The field names a template refers to, excluding built-ins.
    ///
    /// This is the list the UI asks the user to supply, which is why the
    /// built-ins are left out: nobody needs to provide a row number.
    public static func placeholders(in template: String) -> Set<String> {
        var found = Set<String>()
        for token in tokens(in: template) {
            if !builtInKeys.contains(token.key) { found.insert(token.key) }
        }
        return found
    }

    /// Every marker a template refers to, built-ins included.
    ///
    /// Distinct from ``placeholders(in:)`` because a design whose only marker is
    /// `{{#}}` still varies per row — numbering thirty labels 1 to 30 is a
    /// batch, even though the teacher supplies no field for it.
    public static func allPlaceholders(in template: String) -> Set<String> {
        Set(tokens(in: template).map(\.key))
    }

    /// Whether a string contains anything that needs resolving.
    public static func containsPlaceholders(_ template: String) -> Bool {
        !tokens(in: template).isEmpty
    }

    /// Replace every placeholder in `template` using `row`.
    public static func resolve(
        _ template: String,
        with row: [String: String],
        rowNumber: Int? = nil,
        date: Date? = nil,
        locale: Locale = .current
    ) -> String {
        let found = tokens(in: template)
        guard !found.isEmpty else { return template }

        var result = ""
        var cursor = template.startIndex

        for token in found {
            result += template[cursor ..< token.range.lowerBound]
            result += value(for: token, row: row, rowNumber: rowNumber, date: date, locale: locale)
            cursor = token.range.upperBound
        }
        result += template[cursor...]
        return result
    }

    private static func value(
        for token: Token,
        row: [String: String],
        rowNumber: Int?,
        date: Date?,
        locale: Locale
    ) -> String {
        // Data wins over built-ins: a spreadsheet with its own "date" column is
        // more likely to be what the teacher meant than today's date.
        if let supplied = row[token.key], !supplied.isEmpty { return supplied }

        switch token.key {
        case rowNumberKey:
            if let rowNumber { return String(rowNumber) }
        case dateKey:
            return (date ?? Date()).formatted(
                Date.FormatStyle(date: .abbreviated, time: .omitted).locale(locale)
            )
        case timeKey:
            return (date ?? Date()).formatted(
                Date.FormatStyle(date: .omitted, time: .shortened).locale(locale)
            )
        default:
            break
        }

        if let fallback = token.fallback { return fallback }
        // Leave the placeholder visible so a mistyped field is obvious.
        return token.original
    }

    // MARK: - Scanning

    private struct Token {
        let key: String
        let fallback: String?
        let original: String
        let range: Range<String.Index>
    }

    private static func tokens(in template: String) -> [Token] {
        guard template.contains("{{") else { return [] }

        var tokens: [Token] = []
        var index = template.startIndex

        while index < template.endIndex {
            guard let open = template.range(of: "{{", range: index ..< template.endIndex) else {
                break
            }
            guard let close = template.range(of: "}}", range: open.upperBound ..< template.endIndex) else {
                break
            }

            let body = String(template[open.upperBound ..< close.lowerBound])
            // A nested `{{` means the earlier one was literal text; restart from
            // the later opener rather than swallowing it into this token.
            if body.contains("{{") {
                index = open.upperBound
                continue
            }

            let parts = body.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
            let key = parts[0].trimmingCharacters(in: .whitespaces)
            let fallback = parts.count > 1
                ? String(parts[1]).trimmingCharacters(in: .whitespaces)
                : nil

            if !key.isEmpty {
                tokens.append(
                    Token(
                        key: key,
                        fallback: fallback,
                        original: String(template[open.lowerBound ..< close.upperBound]),
                        range: open.lowerBound ..< close.upperBound
                    )
                )
            }
            index = close.upperBound
        }
        return tokens
    }
}

/// Rows of data to merge into a design.
///
/// Column order is kept because it is the order a teacher pasted or imported,
/// and reordering it in the UI would look like corruption.
public struct LabelDataSet: Codable, Hashable, Sendable {
    public var columns: [String]
    public var rows: [[String: String]]

    public init(columns: [String] = [], rows: [[String: String]] = []) {
        self.columns = columns
        self.rows = rows
    }

    public var isEmpty: Bool { rows.isEmpty }
    public var count: Int { rows.count }

    public subscript(index: Int) -> [String: String]? {
        index >= 0 && index < rows.count ? rows[index] : nil
    }

    /// Build from delimited text, taking the first line as the header.
    ///
    /// Handles quoted fields and embedded newlines, because the realistic source
    /// is a spreadsheet export where a name legitimately contains a comma.
    public static func fromDelimitedText(
        _ text: String,
        delimiter: Character = ","
    ) -> LabelDataSet {
        let records = parseDelimited(text, delimiter: delimiter)
        guard let header = records.first, !header.isEmpty else { return LabelDataSet() }

        let columns = header.enumerated().map { index, name -> String in
            let trimmed = name.trimmingCharacters(in: .whitespaces)
            return trimmed.isEmpty ? "column\(index + 1)" : trimmed
        }

        let rows = records.dropFirst().compactMap { record -> [String: String]? in
            guard record.contains(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty })
            else { return nil }
            var row: [String: String] = [:]
            for (index, column) in columns.enumerated() where index < record.count {
                row[column] = record[index].trimmingCharacters(in: .whitespaces)
            }
            return row
        }

        return LabelDataSet(columns: columns, rows: rows)
    }

    /// Build from a plain list, one entry per line, under a single column.
    ///
    /// The overwhelmingly common case: a teacher pastes a class list.
    public static func fromLines(_ text: String, column: String = "name") -> LabelDataSet {
        let rows = text
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .map { [column: $0] }
        return LabelDataSet(columns: [column], rows: rows)
    }

    private static func parseDelimited(_ text: String, delimiter: Character) -> [[String]] {
        var records: [[String]] = []
        var record: [String] = []
        var field = ""
        var inQuotes = false
        var iterator = text.makeIterator()
        var pending: Character?

        func finishField() {
            record.append(field)
            field = ""
        }
        func finishRecord() {
            finishField()
            records.append(record)
            record = []
        }

        while let character = pending ?? iterator.next() {
            pending = nil

            if inQuotes {
                if character == "\"" {
                    // A doubled quote inside a quoted field is a literal quote.
                    if let next = iterator.next() {
                        if next == "\"" { field.append("\"") } else {
                            inQuotes = false
                            pending = next
                        }
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(character)
                }
                continue
            }

            switch character {
            case "\"" where field.isEmpty:
                inQuotes = true
            case delimiter:
                finishField()
            case "\n":
                finishRecord()
            case "\r":
                break
            default:
                field.append(character)
            }
        }

        if !field.isEmpty || !record.isEmpty { finishRecord() }
        return records.filter { !$0.isEmpty }
    }
}
