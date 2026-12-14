import SwiftUI
import LumaCore

struct EnergyArc: View {
    var consumed: Decimal
    var target: Decimal?
    var incomplete: Bool

    private var progress: Double {
        guard let target, target > 0 else { return 0 }
        return min(1, NSDecimalNumber(decimal: consumed / target).doubleValue)
    }

    var body: some View {
        ZStack {
            Circle().trim(from: 0, to: 0.75)
                .stroke(Theme.cardSecondary, style: StrokeStyle(lineWidth: 16, lineCap: .round))
                .rotationEffect(.degrees(135))
            Circle().trim(from: 0, to: 0.75 * progress)
                .stroke(Theme.forest, style: StrokeStyle(lineWidth: 16, lineCap: .round))
                .rotationEffect(.degrees(135))
                .animation(.spring(duration: 0.6), value: progress)
            VStack(spacing: 2) {
                Text((incomplete ? "mind. " : "") + LumaFormat.number(consumed, maxFractionDigits: 0))
                    .font(.system(.largeTitle, design: .rounded, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(Theme.ink)
                Text(target.map { "von \(LumaFormat.number($0, maxFractionDigits: 0))\(LumaFormat.unitSpace)kcal" } ?? "kcal")
                    .font(.subheadline).foregroundStyle(Theme.inkSecondary)
            }
        }
        .frame(width: 190, height: 190)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Energie")
        .accessibilityValue("\(incomplete ? "mindestens " : "")\(LumaFormat.number(consumed, maxFractionDigits: 0)) Kilokalorien" + (target.map { " von \(LumaFormat.number($0, maxFractionDigits: 0))" } ?? ""))
    }
}

struct NutrientBar: View {
    var key: NutrientKey
    var total: NutrientTotal
    var target: Decimal?
    var color: Color

    private var progress: Double {
        guard let target, target > 0 else { return 0 }
        return min(1, NSDecimalNumber(decimal: total.known / target).doubleValue)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(key.title).font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink)
                Spacer()
                Text(LumaFormat.total(total, key: key)).font(.subheadline).monospacedDigit().foregroundStyle(Theme.inkSecondary)
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.cardSecondary)
                    Capsule().fill(color).frame(width: max(8, proxy.size.width * progress))
                }
            }
            .frame(height: 8)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }
}

struct DemoBadge: View {
    var body: some View {
        Label("Demo · Beispieldaten", systemImage: "sparkles")
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Theme.lilac.opacity(0.6), in: Capsule())
            .foregroundStyle(Theme.ink)
    }
}

struct EstimatedBadge: View {
    var body: some View {
        Text("geschätzt")
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(Theme.peach.opacity(0.7), in: Capsule())
            .foregroundStyle(Theme.ink)
            .accessibilityLabel("Menge geschätzt")
    }
}

struct EmptyStateView: View {
    var symbol: String
    var title: String
    var message: String
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 34)).foregroundStyle(Theme.forest)
            Text(title).font(.headline).foregroundStyle(Theme.ink)
            Text(message).font(.subheadline).foregroundStyle(Theme.inkSecondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
    }
}

struct FoodGlyph: View {
    var category: String?
    var body: some View {
        let symbol: String = switch category {
        case "fruit": "apple.logo"
        case "vegetable": "carrot"
        case "drink": "cup.and.saucer"
        case "dairy": "drop"
        case "protein": "fish"
        case "grain": "takeoutbag.and.cup.and.straw"
        case "nuts", "legume": "leaf"
        default: "fork.knife"
        }
        Image(systemName: symbol)
            .font(.body)
            .frame(width: 38, height: 38)
            .background(Theme.pistachio.opacity(0.5), in: Circle())
            .foregroundStyle(Theme.forest)
            .accessibilityHidden(true)
    }
}

extension LocalDay {
    func title(today: LocalDay, timeZone: TimeZone) -> String {
        if self == today { return "Heute" }
        if self == today.adding(days: -1) { return "Gestern" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_DE")
        formatter.timeZone = timeZone
        formatter.dateFormat = "EEEE, d. MMMM"
        return formatter.string(from: start(in: timeZone).addingTimeInterval(12 * 3600))
    }

    func shortTitle(timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_DE")
        formatter.timeZone = timeZone
        formatter.dateFormat = "EEE, d. MMM"
        return formatter.string(from: start(in: timeZone).addingTimeInterval(12 * 3600))
    }
}

extension Date {
    func timeString(_ timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_DE")
        formatter.timeZone = timeZone
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: self)
    }
}
