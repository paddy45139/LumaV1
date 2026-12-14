import SwiftUI
import LumaCore

struct TodayView: View {
    @Environment(AppModel.self) private var app
    @State private var detail: MealRecord?
    @State private var editing: ReviewModel?
    @State private var moving: MealRecord?
    @State private var deleting: MealRecord?
    @State private var showSettings = false

    var body: some View {
        let _ = app.dataVersion
        let day = app.selectedDay
        let profile = app.store.profile()
        let meals = app.store.meals(on: day)
        let totals = NutritionCalculator.totals(meals.flatMap(\.snapshots))
        let goal = GoalVersion.active(on: day, in: app.store.goals())
        let completed = app.store.isCompleted(day)

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                dayHeader(day)
                if UserDefaults.standard.bool(forKey: "luma.storeFailed") {
                    Label("Speicher konnte nicht geöffnet werden. Neue Einträge gehen beim Beenden verloren.", systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote).foregroundStyle(Theme.warning).card()
                }
                if app.mode == .demo { DemoBadge() }
                summary(totals: totals, goal: goal, profile: profile)
                mealsSection(meals)
                if !meals.isEmpty {
                    Button {
                        try? app.store.setCompleted(day, !completed)
                        app.changed()
                    } label: {
                        Label(completed ? "Tag abgeschlossen" : "Tag abschließen", systemImage: completed ? "checkmark.seal.fill" : "checkmark.seal")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityHint("Nur abgeschlossene Tage zählen in Wochendurchschnitten")
                    .sensoryFeedback(.success, trigger: completed)
                }
            }
            .padding()
        }
        .lumaBackground()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showSettings = true } label: { Image(systemName: "gearshape") }.accessibilityLabel("Einstellungen")
            }
        }
        .navigationDestination(item: $detail) { MealDetailView(meal: $0) }
        .sheet(isPresented: $showSettings) { NavigationStack { SettingsView() } }
        .sheet(item: $editing) { model in
            NavigationStack { ReviewView(model: model) { editing = nil } }
        }
        .sheet(item: $moving) { meal in MoveSheet(meal: meal) }
        .confirmationDialog("Mahlzeit löschen?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button("Löschen", role: .destructive) {
                if let meal = deleting { try? app.store.delete(meal); app.changed() }
                deleting = nil
            }
        } message: { Text("Gespeicherte Rezepte bleiben erhalten.") }
    }

    private func dayHeader(_ day: LocalDay) -> some View {
        HStack {
            Button { app.selectedDay = day.adding(days: -1) } label: { Image(systemName: "chevron.left") }
                .accessibilityLabel("Vorheriger Tag")
            Spacer()
            Text(day.title(today: app.today, timeZone: app.timeZone))
                .font(.largeTitle.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .onTapGesture { app.selectedDay = app.today }
            Spacer()
            Button { app.selectedDay = day.adding(days: 1) } label: { Image(systemName: "chevron.right") }
                .disabled(day >= app.today)
                .accessibilityLabel("Nächster Tag")
        }
        .font(.title3)
    }

    private func summary(totals: [NutrientKey: NutrientTotal], goal: GoalVersion?, profile: ProfileRecord) -> some View {
        VStack(spacing: 16) {
            if !profile.hideEnergy {
                let energy = totals[.energyKcal] ?? NutrientTotal()
                EnergyArc(consumed: energy.known, target: goal?.target(.energyKcal), incomplete: energy.missingCount > 0)
            }
            let keys: [NutrientKey] = [.proteinG, .carbsG, .fatG] + profile.focus.filter { ![.energyKcal, .proteinG, .carbsG, .fatG].contains($0) }
            ForEach(Array(keys.enumerated()), id: \.element) { index, key in
                NutrientBar(key: key, total: totals[key] ?? NutrientTotal(), target: goal?.target(key), color: Theme.accent(index))
            }
        }
        .card(padding: 20)
    }

    @ViewBuilder private func mealsSection(_ meals: [MealRecord]) -> some View {
        if meals.isEmpty {
            VStack {
                EmptyStateView(symbol: "leaf", title: "Noch nichts eingetragen", message: "Sprich, fotografiere oder suche dein Essen. Es dauert nur ein paar Sekunden.")
                Button("Erste Mahlzeit eintragen") { app.startCapture() }.buttonStyle(PrimaryButtonStyle())
            }
            .card()
        } else {
            ForEach(MealType.allCases) { type in
                let group = meals.filter { $0.type == type }
                if !group.isEmpty {
                    Text(type.title).font(.headline).foregroundStyle(Theme.inkSecondary)
                    ForEach(group) { meal in mealCard(meal) }
                }
            }
        }
    }

    private func mealCard(_ meal: MealRecord) -> some View {
        Button { detail = meal } label: {
            HStack(spacing: 12) {
                FoodGlyph(category: meal.sortedItems.first?.food?.category)
                VStack(alignment: .leading, spacing: 3) {
                    Text(meal.title).font(.body.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                    Text("\(meal.occurredAt.timeString(app.timeZone)) · \(meal.items.count) Zutat\(meal.items.count == 1 ? "" : "en")")
                        .font(.caption).foregroundStyle(Theme.inkSecondary)
                }
                Spacer()
                Text(LumaFormat.total(meal.energy, key: .energyKcal)).font(.subheadline).monospacedDigit().foregroundStyle(Theme.ink)
            }
            .card(padding: 14)
        }
        .contextMenu {
            Button { editing = ReviewModel(app: app, draft: MealDraft(id: meal.draftId, title: meal.title, items: meal.sortedItems.map(\.draftItem)), editing: meal) } label: { Label("Bearbeiten", systemImage: "pencil") }
            Button { moving = meal } label: { Label("Verschieben", systemImage: "calendar") }
            Button { try? app.store.duplicate(meal, to: app.today, at: app.now, timeZone: app.timeZone); app.changed() } label: { Label("Heute erneut eintragen", systemImage: "plus.square.on.square") }
            Button(role: .destructive) { deleting = meal } label: { Label("Löschen", systemImage: "trash") }
        }
        .accessibilityIdentifier("meal-\(meal.title)")
    }
}

struct MoveSheet: View {
    let meal: MealRecord
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()

    var body: some View {
        NavigationStack {
            DatePicker("Tag", selection: $date, in: ...Date(), displayedComponents: .date)
                .datePickerStyle(.graphical)
                .padding()
                .navigationTitle("Verschieben")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Verschieben") {
                            try? app.store.move(meal, to: LocalDay(date: date, timeZone: app.timeZone), timeZone: app.timeZone)
                            app.changed()
                            dismiss()
                        }
                    }
                }
        }
        .onAppear { date = meal.occurredAt }
        .presentationDetents([.medium, .large])
    }
}

struct MealDetailView: View {
    let meal: MealRecord
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var editing: ReviewModel?
    @State private var moving = false
    @State private var confirmDelete = false
    @State private var savedTemplate = false

    var body: some View {
        let _ = app.dataVersion
        let totals = NutritionCalculator.totals(meal.snapshots)
        List {
            if let file = meal.photoFile, let image = UIImage(contentsOfFile: PhotoStore.url(file).path) {
                Image(uiImage: image).resizable().scaledToFill().frame(height: 180).clipped().listRowInsets(EdgeInsets())
            }
            Section {
                LabeledContent(meal.type.title, value: "\(LocalDay(meal.localDay)?.shortTitle(timeZone: app.timeZone) ?? meal.localDay), \(meal.occurredAt.timeString(app.timeZone))")
            }
            Section("Zutaten") {
                ForEach(meal.sortedItems) { item in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(item.name)
                            Text(LumaFormat.quantity(item.quantityDecimal, unit: item.quantityUnit, estimated: item.quantityOrigin == .estimated))
                                .font(.caption).foregroundStyle(Theme.inkSecondary)
                        }
                        Spacer()
                        if let kcal = item.snapshot?.contribution(.energyKcal) { Text(LumaFormat.amount(kcal, key: .energyKcal)).monospacedDigit() }
                    }
                }
            }
            ForEach(NutrientGroup.allCases, id: \.self) { group in
                Section(group.title) {
                    ForEach(NutrientKey.allCases.filter { $0.group == group }) { key in
                        LabeledContent(key.title, value: totals[key].map { LumaFormat.total($0, key: key) } ?? "Keine Angabe")
                    }
                }
            }
            Section("Quellen") {
                ForEach(Array(Set(meal.snapshots.map { $0.attribution.isEmpty ? "Unbekannt" : $0.attribution })).sorted(), id: \.self) { Text($0).font(.footnote) }
                Text("Werte wurden beim Speichern eingefroren und ändern sich nicht durch Katalog-Updates.").font(.caption2).foregroundStyle(Theme.inkSecondary)
            }
            Section {
                Button("Bearbeiten") { editing = ReviewModel(app: app, draft: MealDraft(id: meal.draftId, title: meal.title, items: meal.sortedItems.map(\.draftItem)), editing: meal) }
                Button(savedTemplate ? "Als Gericht gespeichert" : "Als Gericht speichern") {
                    try? app.store.saveTemplate(title: meal.title, servings: 1, favorite: true, items: meal.sortedItems.map(\.draftItem))
                    savedTemplate = true
                }.disabled(savedTemplate)
                Button("Heute erneut eintragen") { try? app.store.duplicate(meal, to: app.today, at: app.now, timeZone: app.timeZone); app.changed() }
                Button("Verschieben") { moving = true }
                Button("Löschen", role: .destructive) { confirmDelete = true }
            }
        }
        .navigationTitle(meal.title)
        .sheet(item: $editing) { model in NavigationStack { ReviewView(model: model) { editing = nil } } }
        .sheet(isPresented: $moving) { MoveSheet(meal: meal) }
        .confirmationDialog("Mahlzeit löschen?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Löschen", role: .destructive) { dismiss(); try? app.store.delete(meal); app.changed() }
        }
    }
}
