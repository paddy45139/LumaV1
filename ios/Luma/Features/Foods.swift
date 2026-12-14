import SwiftUI
import LumaCore

struct FoodSearchView: View {
    var onPick: (DraftItem) -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var selected: FoodVersion?
    @State private var creating = false

    var body: some View {
        let matcher = app.catalog.matcher
        let results = query.isEmpty ? [] : matcher.search(query)
        List {
            if query.isEmpty {
                if !app.catalog.recentFoods.isEmpty {
                    Section("Zuletzt verwendet") { ForEach(app.catalog.recentFoods) { row($0) } }
                }
                Section(app.catalog.isDemo ? "Alle Lebensmittel · Demo · Beispieldaten" : "Alle Lebensmittel") {
                    ForEach(app.catalog.foods.sorted { $0.name < $1.name }) { row($0) }
                }
            } else if results.isEmpty {
                Section {
                    Text("Nichts gefunden für „\(query)“.").foregroundStyle(Theme.inkSecondary)
                }
            } else {
                Section("Treffer") { ForEach(results) { row($0) } }
            }
            Section {
                Button { creating = true } label: { Label("Eigenes Lebensmittel anlegen", systemImage: "plus") }
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Lebensmittel suchen")
        .navigationTitle("Lebensmittel")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } } }
        .sheet(item: $selected) { food in
            QuantitySheet(food: food) { item in selected = nil; onPick(item) }
        }
        .sheet(isPresented: $creating) {
            NavigationStack { CustomFoodView(name: query) { food in creating = false; selected = food } }
        }
    }

    private func row(_ food: FoodVersion) -> some View {
        Button { selected = food } label: {
            HStack {
                FoodGlyph(category: food.category)
                VStack(alignment: .leading) {
                    Text(food.name + (food.preparation == .unknown ? "" : " (\(food.preparation.label))")).foregroundStyle(Theme.ink)
                    Text(app.catalog.sourceLabel(food)).font(.caption).foregroundStyle(Theme.inkSecondary)
                }
                Spacer()
                if let kcal = food.value(.energyKcal) {
                    Text("\(LumaFormat.amount(kcal, key: .energyKcal)) / \(LumaFormat.number(food.basisAmount, maxFractionDigits: 0))\(LumaFormat.unitSpace)\(food.basisUnit.rawValue)")
                        .font(.caption).monospacedDigit().foregroundStyle(Theme.inkSecondary)
                }
            }
        }
        .accessibilityIdentifier("food-\(food.name)")
    }
}

struct QuantitySheet: View {
    let food: FoodVersion
    var onAdd: (DraftItem) -> Void
    @State private var text = ""
    @State private var unit: QuantityUnit

    init(food: FoodVersion, onAdd: @escaping (DraftItem) -> Void) {
        self.food = food
        self.onAdd = onAdd
        _unit = State(initialValue: food.portions.first?.unit ?? QuantityUnit(rawValue: food.basisUnit.rawValue) ?? .g)
        _text = State(initialValue: food.portions.isEmpty ? "100" : "1")
    }

    private var item: DraftItem {
        DraftItem(query: food.name, quantity: LumaFormat.parseDecimal(text), unit: unit, preparation: food.preparation, origin: .manual, food: food)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(food.name) {
                    HStack {
                        TextField("Menge", text: $text).keyboardType(.decimalPad).accessibilityIdentifier("quantityField")
                        Picker("Einheit", selection: $unit) {
                            Text(food.basisUnit.rawValue).tag(QuantityUnit(rawValue: food.basisUnit.rawValue) ?? .g)
                            ForEach(food.portions, id: \.self) { Text($0.label).tag($0.unit) }
                        }
                        .labelsHidden()
                    }
                    if let kcal = item.snapshot?.contribution(.energyKcal) {
                        LabeledContent("Energie", value: LumaFormat.amount(kcal, key: .energyKcal))
                    } else if let issue = item.issue {
                        Text(issue.message).foregroundStyle(Theme.warning)
                    }
                }
                Section { Text(food.source == "demo" ? "Demo · Beispieldaten" : food.attribution).font(.caption) }
            }
            .navigationTitle("Menge")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Hinzufügen") { onAdd(item) }.disabled(item.snapshot == nil).accessibilityIdentifier("quantityAdd")
                }
            }
        }
        .presentationDetents([.medium])
    }
}

struct CustomFoodView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    var barcode: String?
    var onSave: (FoodVersion) -> Void
    @State private var name: String
    @State private var basisUnit: BasisUnit = .g
    @State private var values: [NutrientKey: String] = [:]
    @State private var error: String?

    init(name: String = "", barcode: String? = nil, onSave: @escaping (FoodVersion) -> Void) {
        _name = State(initialValue: name)
        self.barcode = barcode
        self.onSave = onSave
    }

    private let fields: [NutrientKey] = [.energyKcal, .proteinG, .carbsG, .fatG, .fiberG, .sugarsG, .saltG, .magnesiumMg, .calciumMg, .ironMg]

    var body: some View {
        Form {
            Section("Produkt") {
                TextField("Name", text: $name)
                if let barcode { LabeledContent("Barcode", value: barcode) }
                Picker("Angaben pro", selection: $basisUnit) {
                    Text("100 g").tag(BasisUnit.g)
                    Text("100 ml").tag(BasisUnit.ml)
                }
            }
            Section("Nährwerte (leer = keine Angabe)") {
                ForEach(fields) { key in
                    HStack {
                        Text(key.title + (NutrientKey.required.contains(key) ? " *" : ""))
                        Spacer()
                        TextField(key.unit.symbol, text: Binding(get: { values[key] ?? "" }, set: { values[key] = $0 }))
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 100)
                    }
                }
            }
            if let error { Text(error).foregroundStyle(Theme.danger) }
        }
        .navigationTitle("Eigenes Lebensmittel")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("Sichern", action: save) }
        }
    }

    private func save() {
        var nutrients: [NutrientKey: Decimal] = [:]
        for (key, text) in values where !text.isEmpty {
            guard let value = LumaFormat.parseDecimal(text) else { error = "\(key.title): ungültige Zahl"; return }
            nutrients[key] = value
        }
        let food = FoodVersion(source: "user", externalId: UUID().uuidString, version: "1", name: name.trimmingCharacters(in: .whitespaces), barcode: barcode,
                               preparation: .unknown, basisAmount: 100, basisUnit: basisUnit, nutrients: nutrients, attribution: "Eigene Angabe")
        do {
            guard !food.name.isEmpty else { error = "Bitte gib einen Namen ein."; return }
            try FoodValidator.validate(food)
            app.store.context.insert(CustomFoodRecord(food: food))
            try app.store.context.save()
            app.reloadCustomFoods()
            onSave(food)
        } catch {
            self.error = "Bitte prüfe die Angaben: Energie, Eiweiß, Kohlenhydrate und Fett sind Pflicht und müssen plausibel sein."
        }
    }
}
