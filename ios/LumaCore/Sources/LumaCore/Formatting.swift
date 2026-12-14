import Foundation

/// German number formatting with tabular-friendly output and a narrow no-break space before units.
public enum LumaFormat {
    public static let unitSpace = "\u{00A0}"

    public static func number(_ value: Decimal, maxFractionDigits: Int, minFractionDigits: Int = 0) -> String {
        let rounded = value.rounded(scale: maxFractionDigits)
        let negative = rounded < 0
        let absolute = negative ? -rounded : rounded
        let plain = NSDecimalNumber(decimal: absolute).stringValue
        let parts = plain.split(separator: ".", omittingEmptySubsequences: false)
        let integerPart = String(parts[0])
        var fraction = parts.count > 1 ? String(parts[1]) : ""
        while fraction.count > minFractionDigits, fraction.hasSuffix("0") { fraction.removeLast() }
        while fraction.count < minFractionDigits { fraction.append("0") }
        var grouped = ""
        for (index, char) in integerPart.reversed().enumerated() {
            if index > 0, index % 3 == 0 { grouped.append(".") }
            grouped.append(char)
        }
        let integerString = String(grouped.reversed())
        return (negative ? "−" : "") + integerString + (fraction.isEmpty ? "" : "," + fraction)
    }

    public static func amount(_ value: Decimal, unit: NutrientUnit) -> String {
        if value > 0, value < Decimal(string: "0.01")!, unit.displayScale >= 2 {
            return "<" + unitSpace + "0,01" + unitSpace + unit.symbol
        }
        return number(value, maxFractionDigits: unit.displayScale) + unitSpace + unit.symbol
    }

    public static func amount(_ value: Decimal, key: NutrientKey) -> String { amount(value, unit: key.unit) }

    /// "96 mg", "mind. 96 mg · 1 Angabe fehlt" or "Keine Angabe".
    public static func total(_ total: NutrientTotal, key: NutrientKey) -> String {
        if total.missingCount == 0 && total.knownCount > 0 { return amount(total.known, key: key) }
        guard total.knownCount > 0 else { return "Keine Angabe" }
        let missing = total.missingCount == 1 ? "1 Angabe fehlt" : "\(total.missingCount) Angaben fehlen"
        return "mind. " + amount(total.known, key: key) + " · " + missing
    }

    public static func quantity(_ value: Decimal?, unit: QuantityUnit?, estimated: Bool) -> String {
        guard let value, let unit else { return "Menge offen" }
        let prefix = estimated ? "ca. " : ""
        return prefix + number(value, maxFractionDigits: 1) + unitSpace + unit.label
    }

    public static func parseDecimal(_ text: String) -> Decimal? {
        let cleaned = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
        guard !cleaned.isEmpty, let value = Decimal(string: cleaned, locale: Locale(identifier: "en_US_POSIX")), value.isFinite else { return nil }
        return value
    }
}
