import Foundation

/// A calendar day in the user's local time at the moment of consumption. Stored as "yyyy-MM-dd".
public struct LocalDay: Codable, Hashable, Comparable, Sendable, CustomStringConvertible {
    public let year: Int
    public let month: Int
    public let day: Int

    private static var utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    public init(year: Int, month: Int, day: Int) { self.year = year; self.month = month; self.day = day }

    public init(date: Date, timeZone: TimeZone) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year!, month: parts.month!, day: parts.day!)
    }

    public init?(_ string: String) {
        let parts = string.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        self.init(year: parts[0], month: parts[1], day: parts[2])
    }

    public var description: String { String(format: "%04d-%02d-%02d", year, month, day) }

    private var utcNoon: Date {
        Self.utcCalendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    public func adding(days: Int) -> LocalDay {
        LocalDay(date: Self.utcCalendar.date(byAdding: .day, value: days, to: utcNoon)!, timeZone: TimeZone(identifier: "UTC")!)
    }

    /// 1 = Monday … 7 = Sunday.
    public var isoWeekday: Int {
        let weekday = Self.utcCalendar.component(.weekday, from: utcNoon)
        return weekday == 1 ? 7 : weekday - 1
    }

    public var weekStart: LocalDay { adding(days: 1 - isoWeekday) }
    public var week: [LocalDay] { (0..<7).map { weekStart.adding(days: $0) } }

    /// Start of this local day in the given time zone (DST aware).
    public func start(in timeZone: TimeZone) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    public static func < (lhs: LocalDay, rhs: LocalDay) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    public static let weekdayShort = ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]
}
