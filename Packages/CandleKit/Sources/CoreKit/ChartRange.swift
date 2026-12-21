import Foundation

/// Time range shown on the chart, mapped to a MOEX ISS candle interval.
public enum ChartRange: String, CaseIterable, Codable, Sendable {
    case day, week, month, halfYear, year, fiveYears

    /// Title for the segmented control.
    public var title: String {
        switch self {
        case .day: "1Д"
        case .week: "1Н"
        case .month: "1М"
        case .halfYear: "6М"
        case .year: "1Г"
        case .fiveYears: "5Л"
        }
    }

    /// ISS candle interval: 10 = 10 min, 60 = 1 hour, 24 = 1 day, 7 = 1 week.
    public var interval: Int {
        switch self {
        case .day: 10
        case .week: 60
        case .month, .halfYear, .year: 24
        case .fiveYears: 7
        }
    }

    /// Start date to request. `day` asks for several days so weekends and holidays still return the last session.
    public func from(now: Date, calendar: Calendar = .moscow) -> Date {
        let component: (Calendar.Component, Int) = switch self {
        case .day: (.day, -5)
        case .week: (.day, -7)
        case .month: (.month, -1)
        case .halfYear: (.month, -6)
        case .year: (.year, -1)
        case .fiveYears: (.year, -5)
        }
        return calendar.date(byAdding: component.0, value: component.1, to: now) ?? now
    }

    /// Keeps only candles that belong to the range (for `day`: the last trading session).
    public func trim(_ candles: [Candle], calendar: Calendar = .moscow) -> [Candle] {
        guard self == .day, let last = candles.last else { return candles }
        return candles.filter { calendar.isDate($0.begin, inSameDayAs: last.begin) }
    }
}

public extension Calendar {
    /// Gregorian calendar in Moscow time — exchange timestamps are MSK.
    static let moscow: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Moscow") ?? .current
        calendar.locale = Locale(identifier: "ru_RU")
        return calendar
    }()
}
