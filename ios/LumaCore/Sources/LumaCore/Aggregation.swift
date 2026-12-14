import Foundation

public struct DayData: Sendable {
    public var day: LocalDay
    public var completed: Bool
    public var items: [NutrientSnapshot]
    public init(day: LocalDay, completed: Bool, items: [NutrientSnapshot]) {
        self.day = day; self.completed = completed; self.items = items
    }
    public var isEmpty: Bool { items.isEmpty }
}

public struct NutrientMean: Equatable, Sendable {
    public var sum: Decimal
    public var days: Int
    public var excludedDays: Int
    public var mean: Decimal? { days > 0 ? sum / Decimal(days) : nil }
    /// Means are only shown from three evaluable days on.
    public var isShowable: Bool { days >= 3 }
}

public struct SourceShare: Equatable, Sendable {
    public var sourceId: String
    public var name: String
    public var amount: Decimal
}

public struct GoalComparison: Equatable, Sendable {
    public var actual: Decimal
    public var target: Decimal
    public var days: Int
    public var percent: Int? { days >= 3 ? NutritionCalculator.percent(actual: actual, target: target) : nil }
}

public enum WeekAggregator {
    /// Evaluable = marked complete, not empty, and every item has a known value for the nutrient.
    public static func evaluableDays(_ days: [DayData], key: NutrientKey) -> [DayData] {
        days.filter { $0.completed && !$0.isEmpty && $0.items.allSatisfy { $0.contribution(key) != nil } }
    }

    public static func mean(_ days: [DayData], key: NutrientKey) -> NutrientMean {
        let evaluable = evaluableDays(days, key: key)
        let sum = evaluable.flatMap(\.items).compactMap { $0.contribution(key) }.reduce(0, +)
        let nonEmpty = days.filter { !$0.isEmpty }.count
        return NutrientMean(sum: sum, days: evaluable.count, excludedDays: nonEmpty - evaluable.count)
    }

    /// Groups by stable source id over the same evaluable days, sorted descending, ties alphabetical.
    public static func topSources(_ days: [DayData], key: NutrientKey, names: [String: String] = [:], limit: Int = 3) -> [SourceShare] {
        var totals: [String: Decimal] = [:]
        for item in evaluableDays(days, key: key).flatMap(\.items) {
            totals[item.sourceId, default: 0] += item.contribution(key) ?? 0
        }
        let shares: [SourceShare] = totals.map { SourceShare(sourceId: $0.key, name: names[$0.key] ?? $0.key, amount: $0.value) }
        let positive = shares.filter { $0.amount > 0 }
        let sorted = positive.sorted { lhs, rhs in
            if lhs.amount != rhs.amount { return lhs.amount > rhs.amount }
            return lhs.name.localizedCompare(rhs.name) == .orderedAscending
        }
        return Array(sorted.prefix(limit))
    }

    /// Sum of actual amounts divided by the sum of each day's valid target. Days without target are skipped.
    public static func goalComparison(_ days: [DayData], key: NutrientKey, targetFor: (LocalDay) -> Decimal?) -> GoalComparison {
        var actual: Decimal = 0, target: Decimal = 0, count = 0
        for day in evaluableDays(days, key: key) {
            guard let dayTarget = targetFor(day.day), dayTarget > 0 else { continue }
            actual += day.items.compactMap { $0.contribution(key) }.reduce(0, +)
            target += dayTarget
            count += 1
        }
        return GoalComparison(actual: actual, target: target, days: count)
    }

    public static func completedDayCount(_ days: [DayData]) -> Int { days.filter { $0.completed && !$0.isEmpty }.count }
}

public struct GoalVersion: Codable, Hashable, Sendable {
    public var id: UUID
    public var validFrom: LocalDay
    public var targets: [String: Decimal]
    public init(id: UUID = UUID(), validFrom: LocalDay, targets: [NutrientKey: Decimal]) {
        self.id = id; self.validFrom = validFrom
        self.targets = Dictionary(uniqueKeysWithValues: targets.map { ($0.key.rawValue, $0.value) })
    }
    public func target(_ key: NutrientKey) -> Decimal? { targets[key.rawValue] }

    /// Latest version valid on the given day.
    public static func active(on day: LocalDay, in versions: [GoalVersion]) -> GoalVersion? {
        versions.filter { $0.validFrom <= day }.max { $0.validFrom < $1.validFrom }
    }
}
