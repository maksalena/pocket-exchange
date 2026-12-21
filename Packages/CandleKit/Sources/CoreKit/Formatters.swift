import Foundation

/// Russian-locale number formatting for prices, percents and money.
public enum Format {
    private static let locale = Locale(identifier: "ru_RU")

    /// "273,69 ₽" with the instrument's number of decimals.
    public static func price(_ value: Double?, decimals: Int = 2, currency: Bool = true) -> String {
        guard let value else { return "—" }
        let text = value.formatted(
            .number.locale(locale).precision(.fractionLength(max(0, min(decimals, 6)))).grouping(.automatic)
        )
        return currency ? "\(text) ₽" : text
    }

    /// Money from Decimal: "12 345,60 ₽".
    public static func money(_ value: Decimal, decimals: Int = 2) -> String {
        let text = value.formatted(.number.locale(locale).precision(.fractionLength(decimals)))
        return "\(text) ₽"
    }

    /// Signed money: "+1 234,50 ₽" / "−560,00 ₽".
    public static func signedMoney(_ value: Decimal, decimals: Int = 2) -> String {
        let sign = value > 0 ? "+" : (value < 0 ? "−" : "")
        return sign + money(abs(value), decimals: decimals)
    }

    /// "+1,23 %" / "−0,45 %" / "0,00 %".
    public static func percent(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "—" }
        let rounded = (value * 100).rounded() / 100
        let sign = rounded > 0 ? "+" : (rounded < 0 ? "−" : "")
        let text = abs(rounded).formatted(.number.locale(locale).precision(.fractionLength(2)))
        return "\(sign)\(text) %"
    }

    /// Signed percent from Decimal.
    public static func percent(_ value: Decimal) -> String {
        percent(NSDecimalNumber(decimal: value).doubleValue)
    }

    /// Compact RUB amount: "1,2 млрд ₽", "345,6 млн ₽", "12,3 тыс. ₽".
    public static func compactMoney(_ value: Double?) -> String {
        guard let value else { return "—" }
        let absValue = abs(value)
        let (divider, suffix): (Double, String) = switch absValue {
        case 1e12...: (1e12, "трлн")
        case 1e9...: (1e9, "млрд")
        case 1e6...: (1e6, "млн")
        case 1e3...: (1e3, "тыс.")
        default: (1, "")
        }
        let number = (value / divider).formatted(.number.locale(locale).precision(.fractionLength(divider == 1 ? 0 : 1)))
        return suffix.isEmpty ? "\(number) ₽" : "\(number) \(suffix) ₽"
    }

    /// Plain integer with grouping: "1 565 000".
    public static func integer(_ value: Double?) -> String {
        guard let value else { return "—" }
        return value.formatted(.number.locale(locale).precision(.fractionLength(0)))
    }

    /// Decimal quantity: "10" or "2,5".
    public static func quantity(_ value: Decimal) -> String {
        value.formatted(.number.locale(locale).precision(.fractionLength(0...4)))
    }

    /// "18:22" or "21 дек., 18:22" for cache timestamps.
    public static func timestamp(_ date: Date, now: Date = Date(), calendar: Calendar = .moscow) -> String {
        let time = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        if calendar.isDate(date, inSameDayAs: now) { return date.formatted(time) }
        let full = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            .day().month(.abbreviated).hour().minute()
        return date.formatted(full)
    }

    /// Parses user input like "1 234,5" or "1234.5" into Decimal.
    public static func parseDecimal(_ text: String) -> Decimal? {
        let cleaned = text
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "\u{00A0}", with: "")
            .replacingOccurrences(of: "\u{202F}", with: "")
            .replacingOccurrences(of: ",", with: ".")
        guard !cleaned.isEmpty, cleaned.filter({ $0 == "." }).count <= 1,
              cleaned.allSatisfy({ $0.isNumber || $0 == "." }) else { return nil }
        return Decimal(string: cleaned, locale: Locale(identifier: "en_US_POSIX"))
    }
}

public extension Decimal {
    /// Exact conversion from a Double market price ("273.69" stays 273.69, not 273.68999…).
    init(price: Double) {
        self = Decimal(string: String(price), locale: Locale(identifier: "en_US_POSIX")) ?? Decimal(price)
    }
}
