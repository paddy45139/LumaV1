import Foundation

/// Exactly one local weekly impulse card, derived from verifiable aggregates. No model calls.
public enum WeeklyInsight: Equatable, Sendable {
    case firstEntry
    case topSource(name: String, key: NutrientKey)
    case daysLogged(Int)
    case welcomeBack

    public var text: String {
        switch self {
        case .firstEntry: return "Dein erstes Essen ist gespeichert. Morgen kannst du es direkt übernehmen."
        case .topSource(let name, let key): return "\(name) waren diese Woche deine größte erfasste \(key.title)quelle."
        case .daysLogged(let count): return count == 1 ? "Du hast an 1 Tag Mahlzeiten festgehalten." : "Du hast an \(count) Tagen Mahlzeiten festgehalten."
        case .welcomeBack: return "Schön, dass du wieder da bist."
        }
    }

    public static func make(totalMealCount: Int, week: [DayData], focus: NutrientKey, names: [String: String],
                            lastEntryBeforeWeek: LocalDay?, today: LocalDay) -> WeeklyInsight? {
        if totalMealCount == 1 { return .firstEntry }
        if WeekAggregator.evaluableDays(week, key: focus).count >= 3,
           let top = WeekAggregator.topSources(week, key: focus, names: names, limit: 1).first, top.amount > 0 {
            return .topSource(name: top.name, key: focus)
        }
        let logged = week.filter { !$0.isEmpty && $0.day <= today }.count
        if logged > 0 { return .daysLogged(logged) }
        if let last = lastEntryBeforeWeek, last < today.adding(days: -3) { return .welcomeBack }
        return nil
    }
}
