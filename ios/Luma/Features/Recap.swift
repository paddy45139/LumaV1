import Charts
import SwiftUI
import LumaCore

struct RecapView: View {
    @Environment(AppModel.self) private var app
    @State private var weekOffset = 0
    @State private var focus: NutrientKey?

    var body: some View {
        let _ = app.dataVersion
        let profile = app.store.profile()
        let key = focus ?? profile.focus.first ?? .magnesiumMg
        let days = app.today.adding(days: weekOffset * 7).week
        let data = app.store.dayData(days)
        let names = app.store.sourceNames(days)
        let mean = WeekAggregator.mean(data, key: key)
        let goals = app.store.goals()
        let comparison = WeekAggregator.goalComparison(data, key: key) { GoalVersion.active(on: $0, in: goals)?.target(key) }
        let sources = WeekAggregator.topSources(data, key: key, names: names)
        let insight = WeeklyInsight.make(totalMealCount: app.store.mealCount(), week: data, focus: key, names: names,
                                         lastEntryBeforeWeek: app.store.lastEntryDay(before: days[0]), today: app.today)

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Button { weekOffset -= 1 } label: { Image(systemName: "chevron.left") }.accessibilityLabel("Vorherige Woche")
                    Spacer()
                    Text("\(days[0].shortTitle(timeZone: app.timeZone)) – \(days[6].shortTitle(timeZone: app.timeZone))").font(.headline)
                    Spacer()
                    Button { weekOffset += 1 } label: { Image(systemName: "chevron.right") }.disabled(weekOffset >= 0).accessibilityLabel("Nächste Woche")
                }
                if app.mode == .demo { DemoBadge() }
                if let insight { Label(insight.text, systemImage: "sparkle").card().background(Theme.pistachio.opacity(0.3), in: RoundedRectangle(cornerRadius: Theme.radius)) }

                Picker("Nährstoff", selection: Binding(get: { key }, set: { focus = $0 })) {
                    ForEach(NutrientKey.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.menu)

                NavigationLink { NutrientDetailView(key: key, days: data, names: names) } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Ø \(key.title)").font(.subheadline).foregroundStyle(Theme.inkSecondary)
                        if mean.isShowable, let value = mean.mean {
                            Text(LumaFormat.amount(value, key: key)).font(.system(.largeTitle, design: .rounded, weight: .semibold)).foregroundStyle(Theme.ink)
                            Text("aus \(mean.days) von 7 Tagen" + (mean.excludedDays > 0 ? " · \(mean.excludedDays) unvollständig" : "")).font(.caption).foregroundStyle(Theme.inkSecondary)
                        } else {
                            Text("Noch zu wenig Daten").font(.title3.weight(.semibold)).foregroundStyle(Theme.ink)
                            Text("Ein Durchschnitt erscheint ab 3 abgeschlossenen Tagen mit Werten (\(mean.days) bisher).").font(.caption).foregroundStyle(Theme.inkSecondary)
                        }
                        if let percent = comparison.percent { Text("\(percent) % deines Wochenziels").font(.subheadline.weight(.medium)).foregroundStyle(Theme.forest) }
                        chart(data, key: key, goal: goals.isEmpty ? nil : GoalVersion.active(on: app.today, in: goals)?.target(key))
                    }
                    .card()
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Wichtigste Quellen").font(.headline)
                    if sources.isEmpty { Text("Noch keine Daten in dieser Woche.").foregroundStyle(Theme.inkSecondary) }
                    ForEach(Array(sources.enumerated()), id: \.element.sourceId) { index, source in
                        HStack {
                            Circle().fill(Theme.accent(index)).frame(width: 10, height: 10)
                            Text(source.name)
                            Spacer()
                            Text(LumaFormat.amount(source.amount, key: key)).monospacedDigit().foregroundStyle(Theme.inkSecondary)
                        }
                    }
                }
                .card()

                Text("\(WeekAggregator.completedDayCount(data)) Tage abgeschlossen · \(data.filter { !$0.isEmpty }.count) Tage mit Einträgen")
                    .font(.footnote).foregroundStyle(Theme.inkSecondary)
            }
            .padding()
        }
        .lumaBackground()
        .navigationTitle("Rückblick")
    }

    private func chart(_ data: [DayData], key: NutrientKey, goal: Decimal?) -> some View {
        Chart {
            ForEach(Array(data.enumerated()), id: \.offset) { index, day in
                let total = NutritionCalculator.totals(day.items, keys: [key])[key] ?? NutrientTotal()
                BarMark(x: .value("Tag", LocalDay.weekdayShort[index]), y: .value(key.title, NSDecimalNumber(decimal: total.known).doubleValue))
                    .foregroundStyle(day.completed && total.isComplete ? Theme.forest : Theme.inkSecondary.opacity(0.35))
                    .cornerRadius(6)
            }
            if let goal {
                RuleMark(y: .value("Ziel", NSDecimalNumber(decimal: goal).doubleValue))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4]))
                    .foregroundStyle(Theme.peach)
            }
        }
        .frame(height: 150)
        .accessibilityLabel("Tageswerte \(key.title)")
    }
}

struct NutrientDetailView: View {
    let key: NutrientKey
    let days: [DayData]
    let names: [String: String]
    @Environment(AppModel.self) private var app

    var body: some View {
        let mean = WeekAggregator.mean(days, key: key)
        List {
            Section("Tage") {
                ForEach(days, id: \.day) { day in
                    let total = NutritionCalculator.totals(day.items, keys: [key])[key] ?? NutrientTotal()
                    HStack {
                        VStack(alignment: .leading) {
                            Text(day.day.shortTitle(timeZone: app.timeZone))
                            Text(status(day, total)).font(.caption).foregroundStyle(Theme.inkSecondary)
                        }
                        Spacer()
                        Text(day.isEmpty ? "–" : LumaFormat.total(total, key: key)).monospacedDigit()
                    }
                }
            }
            Section("Quellen") {
                ForEach(WeekAggregator.topSources(days, key: key, names: names, limit: 10), id: \.sourceId) { source in
                    LabeledContent(source.name, value: LumaFormat.amount(source.amount, key: key))
                }
            }
            Section("So rechnet Luma") {
                Text("Der Durchschnitt nutzt nur abgeschlossene Tage, an denen für \(key.title) alle Werte bekannt sind (\(mean.days) Tage). Fehlende Angaben zählen nicht als null; gemessene Nullwerte schon.")
                    .font(.footnote)
                Text(app.catalog.isDemo ? "Datenquelle: Demo · Beispieldaten" : "Datenquelle: \(app.catalog.bundled.source) \(app.catalog.bundled.version)").font(.footnote)
            }
        }
        .navigationTitle(key.title)
    }

    private func status(_ day: DayData, _ total: NutrientTotal) -> String {
        if day.isEmpty { return "Keine Einträge" }
        if !day.completed { return "Nicht abgeschlossen" }
        return total.isComplete ? "Vollständig" : "Unvollständig · \(total.missingCount) Angabe(n) fehlen"
    }
}
