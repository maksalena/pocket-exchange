import Foundation

/// A scalar value in an ISS table cell.
public enum ISSValue: Decodable, Hashable, Sendable {
    case null
    case number(Double)
    case string(String)
    case bool(Bool)

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let number = try? container.decode(Double.self) {
            self = .number(number)
        } else if let bool = try? container.decode(Bool.self) {
            self = .bool(bool)
        } else {
            self = .string(try container.decode(String.self))
        }
    }

    var double: Double? {
        switch self {
        case .number(let value): value
        case .string(let value): Double(value)
        default: nil
        }
    }

    var string: String? {
        switch self {
        case .string(let value): value
        case .number(let value): Self.format(value)
        default: nil
        }
    }

    /// Whole numbers without a trailing ".0" (e.g. secid-like numeric codes).
    private static func format(_ value: Double) -> String {
        if value.rounded() == value { return String(Int(value)) }
        return String(value)
    }
}

/// ISS returns every block as `{"columns": [...], "data": [[...], ...]}`.
public struct ISSTable: Decodable, Sendable {
    public let columns: [String]
    public let data: [[ISSValue]]

    public var rows: [ISSRow] {
        let index = Dictionary(columns.enumerated().map { ($1.uppercased(), $0) }, uniquingKeysWith: { first, _ in first })
        return data.map { ISSRow(index: index, values: $0) }
    }
}

/// One table row with access by (case-insensitive) column name.
public struct ISSRow: Sendable {
    let index: [String: Int]
    let values: [ISSValue]

    public subscript(column: String) -> ISSValue {
        guard let position = index[column.uppercased()], position < values.count else { return .null }
        return values[position]
    }

    public func double(_ column: String) -> Double? { self[column].double }
    public func string(_ column: String) -> String? { self[column].string }
    public func int(_ column: String) -> Int? { double(column).map { Int($0) } }
}

/// Whole ISS document: named tables.
public struct ISSDocument: Decodable, Sendable {
    public let tables: [String: ISSTable]

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        tables = try container.decode([String: ISSTable].self)
    }

    public func table(_ name: String) throws -> ISSTable {
        guard let table = tables[name] else { throw NetworkError.decoding("Нет блока «\(name)» в ответе") }
        return table
    }
}

/// Parses ISS timestamps ("2026-12-18 06:00:00", Moscow time) without a shared, non-Sendable DateFormatter.
enum ISSDate {
    private static let moscow = TimeZone(identifier: "Europe/Moscow") ?? .current

    static func parse(_ text: String) -> Date? {
        let parts = text.split(whereSeparator: { $0 == " " || $0 == "-" || $0 == ":" }).compactMap { Int($0) }
        guard parts.count >= 3 else { return nil }
        var components = DateComponents()
        components.calendar = Calendar(identifier: .gregorian)
        components.timeZone = moscow
        components.year = parts[0]
        components.month = parts[1]
        components.day = parts[2]
        components.hour = parts.count > 3 ? parts[3] : 0
        components.minute = parts.count > 4 ? parts[4] : 0
        components.second = parts.count > 5 ? parts[5] : 0
        return components.date
    }

    static func string(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = moscow
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 1970, c.month ?? 1, c.day ?? 1)
    }
}
