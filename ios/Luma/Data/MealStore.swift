import Foundation
import SwiftData
import LumaCore

enum StoreError: LocalizedError {
    case notSavable([String])
    var errorDescription: String? {
        switch self { case .notSavable(let issues): return issues.first ?? "Bitte prüfe die Zutaten." }
    }
}

/// All writes are atomic: insert/modify, then a single `save()`; on failure the context is rolled back.
@MainActor
final class MealStore {
    let context: ModelContext
    init(context: ModelContext) { self.context = context }

    private func commit() throws {
        do { try context.save() } catch { context.rollback(); throw error }
    }

    // MARK: Profile & goals

    func profile() -> ProfileRecord {
        if let existing = try? context.fetch(FetchDescriptor<ProfileRecord>()).first { return existing }
        let profile = ProfileRecord()
        context.insert(profile)
        try? context.save()
        return profile
    }

    func goals() -> [GoalVersion] {
        ((try? context.fetch(FetchDescriptor<GoalRecord>())) ?? []).compactMap(\.goal)
    }

    func setGoals(_ targets: [NutrientKey: Decimal], from day: LocalDay) throws {
        let key = day.description
        let existing = (try? context.fetch(FetchDescriptor<GoalRecord>(predicate: #Predicate { $0.validFrom == key }))) ?? []
        existing.forEach(context.delete)
        context.insert(GoalRecord(goal: GoalVersion(validFrom: day, targets: targets)))
        try commit()
    }

    // MARK: Meals

    func meals(on day: LocalDay) -> [MealRecord] {
        let key = day.description
        let descriptor = FetchDescriptor<MealRecord>(predicate: #Predicate { $0.localDay == key }, sortBy: [SortDescriptor(\.occurredAt)])
        return (try? context.fetch(descriptor)) ?? []
    }

    func meal(draftId: UUID) -> MealRecord? {
        try? context.fetch(FetchDescriptor<MealRecord>(predicate: #Predicate { $0.draftId == draftId })).first
    }

    private func makeItems(_ draft: MealDraft) throws -> [MealItemRecord] {
        guard draft.blockingIssues.isEmpty else { throw StoreError.notSavable(draft.blockingIssues) }
        return draft.items.enumerated().compactMap { index, item in
            guard let food = item.food, let normalized = item.normalizedQuantity, let snapshot = item.snapshot else { return nil }
            return MealItemRecord(position: index, item: item, snapshot: snapshot, food: food, normalized: normalized)
        }
    }

    /// Idempotent per draft id: a second tap returns the already saved meal (no duplicate).
    @discardableResult
    func save(_ draft: inout MealDraft, type: MealType, at date: Date, day: LocalDay, timeZone: TimeZone, photo: Data?, keepPhoto: Bool) throws -> MealRecord {
        if let existing = meal(draftId: draft.id) { return existing }
        let items = try makeItems(draft)
        let title = draft.title.isEmpty ? (draft.items.first?.displayName ?? "Mahlzeit") : draft.title
        let meal = MealRecord(draftId: draft.id, title: title, mealType: type.rawValue, occurredAt: date, localDay: day.description, timeZoneID: timeZone.identifier)
        if keepPhoto, let photo { meal.photoFile = try? PhotoStore.write(photo) }
        context.insert(meal)
        meal.items = items
        try commit()
        try? draft.markSaved()
        return meal
    }

    func update(_ meal: MealRecord, with draft: MealDraft, type: MealType, at date: Date, day: LocalDay) throws {
        let items = try makeItems(draft)
        let oldDay = meal.localDay
        meal.items.forEach(context.delete)
        meal.items = items
        meal.title = draft.title.isEmpty ? meal.title : draft.title
        meal.mealType = type.rawValue
        meal.occurredAt = date
        meal.localDay = day.description
        meal.revision += 1
        meal.updatedAt = Date()
        try commit()
        if oldDay != meal.localDay { try clearCompletionIfEmpty(oldDay) }
    }

    func move(_ meal: MealRecord, to day: LocalDay, timeZone: TimeZone) throws {
        let oldDay = meal.localDay
        guard LocalDay(oldDay) != nil else { return }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let clock = calendar.dateComponents([.hour, .minute, .second], from: meal.occurredAt)
        let start = day.start(in: timeZone)
        meal.occurredAt = calendar.date(bySettingHour: clock.hour ?? 12, minute: clock.minute ?? 0, second: clock.second ?? 0, of: start) ?? start
        meal.localDay = day.description
        meal.timeZoneID = timeZone.identifier
        meal.updatedAt = Date()
        try commit()
        try clearCompletionIfEmpty(oldDay)
    }

    @discardableResult
    func duplicate(_ meal: MealRecord, to day: LocalDay, at date: Date, timeZone: TimeZone) throws -> MealRecord {
        var draft = MealDraft(title: meal.title, items: meal.sortedItems.map { var item = $0.draftItem; item.id = UUID().uuidString; return item })
        return try save(&draft, type: meal.type, at: date, day: day, timeZone: timeZone, photo: nil, keepPhoto: false)
    }

    func delete(_ meal: MealRecord) throws {
        let day = meal.localDay
        if let file = meal.photoFile { PhotoStore.delete(file) }
        context.delete(meal)
        try commit()
        try clearCompletionIfEmpty(day)
    }

    private func clearCompletionIfEmpty(_ day: String) throws {
        guard let parsed = LocalDay(day), meals(on: parsed).isEmpty, let status = dayStatus(parsed) else { return }
        context.delete(status)
        try commit()
    }

    func mealCount() -> Int { (try? context.fetchCount(FetchDescriptor<MealRecord>())) ?? 0 }

    func lastEntryDay(before day: LocalDay) -> LocalDay? {
        let key = day.description
        var descriptor = FetchDescriptor<MealRecord>(predicate: #Predicate { $0.localDay < key }, sortBy: [SortDescriptor(\.localDay, order: .reverse)])
        descriptor.fetchLimit = 1
        return (try? context.fetch(descriptor))?.first.flatMap { LocalDay($0.localDay) }
    }

    func recentMeals(limit: Int = 8) -> [MealRecord] {
        var descriptor = FetchDescriptor<MealRecord>(sortBy: [SortDescriptor(\.occurredAt, order: .reverse)])
        descriptor.fetchLimit = limit
        return (try? context.fetch(descriptor)) ?? []
    }

    // MARK: Day status & aggregation

    func dayStatus(_ day: LocalDay) -> DayStatusRecord? {
        let key = day.description
        return try? context.fetch(FetchDescriptor<DayStatusRecord>(predicate: #Predicate { $0.localDay == key })).first
    }

    func isCompleted(_ day: LocalDay) -> Bool { dayStatus(day)?.completed ?? false }

    func setCompleted(_ day: LocalDay, _ completed: Bool) throws {
        if let status = dayStatus(day) { status.completed = completed; status.modifiedAt = Date() }
        else { context.insert(DayStatusRecord(localDay: day.description, completed: completed)) }
        try commit()
    }

    func dayData(_ days: [LocalDay]) -> [DayData] {
        days.map { DayData(day: $0, completed: isCompleted($0), items: meals(on: $0).flatMap(\.snapshots)) }
    }

    func sourceNames(_ days: [LocalDay]) -> [String: String] {
        var names: [String: String] = [:]
        for day in days { for meal in meals(on: day) { for item in meal.items { if let s = item.snapshot { names[s.sourceId] = item.name } } } }
        return names
    }

    // MARK: Templates

    func templates() -> [TemplateRecord] {
        let descriptor = FetchDescriptor<TemplateRecord>(predicate: #Predicate { $0.isCurrent }, sortBy: [SortDescriptor(\.title)])
        return ((try? context.fetch(descriptor)) ?? []).sorted { $0.favorite && !$1.favorite }
    }

    /// Editing a template creates a new version; meals keep referencing the version they were logged with.
    @discardableResult
    func saveTemplate(title: String, servings: Decimal, favorite: Bool, items: [DraftItem], replacing: TemplateRecord? = nil) throws -> TemplateRecord {
        let ingredients = items.compactMap { item -> TemplateIngredient? in
            guard let food = item.food, let quantity = item.quantity, let unit = item.unit, let normalized = item.normalizedQuantity else { return nil }
            return TemplateIngredient(name: food.name, quantity: quantity, unit: unit, preparation: item.preparation, normalizedQuantity: normalized, food: food)
        }
        replacing?.isCurrent = false
        let record = TemplateRecord(templateId: replacing?.templateId ?? UUID(), version: (replacing?.version ?? 0) + 1, title: title,
                                    servings: NSDecimalNumber(decimal: max(servings, 1)).doubleValue, favorite: favorite, ingredients: ingredients)
        context.insert(record)
        try commit()
        return record
    }

    func deleteTemplate(_ template: TemplateRecord) throws {
        template.isCurrent = false
        try commit()
    }

    /// Recipe ingredients are scaled by portions/servings; the parent recipe itself carries no nutrients (no double counting).
    func templateDraft(_ template: TemplateRecord, portions: Decimal) -> MealDraft {
        let ingredients = template.ingredients
        let scaled = NutritionCalculator.scaleForRecipe(normalizedQuantities: ingredients.map(\.normalizedQuantity),
                                                        servings: Decimal(exactly: template.servings), portions: portions)
        let items = zip(ingredients, scaled).map { ingredient, normalized -> DraftItem in
            var item = DraftItem(query: ingredient.name, quantity: normalized, unit: QuantityUnit(rawValue: ingredient.food.basisUnit.rawValue),
                                 preparation: ingredient.preparation, origin: .manual, food: ingredient.food)
            item.recipeVersionRef = template.id
            return item
        }
        return MealDraft(title: template.title, items: items)
    }

    // MARK: Export & deletion

    func export(timeZone: TimeZone) throws -> URL {
        let profile = profile()
        let meals = (try? context.fetch(FetchDescriptor<MealRecord>(sortBy: [SortDescriptor(\.occurredAt)]))) ?? []
        let item: (MealItemRecord) -> ExportDocument.Item? = { record in
            guard let snapshot = record.snapshot else { return nil }
            return .init(name: record.name, quantity: record.quantityDecimal, unit: record.unit, normalizedQuantity: Decimal(exactly: record.normalizedQuantity),
                         preparation: record.preparation, quantityOrigin: record.origin, snapshot: snapshot)
        }
        let templates = ((try? context.fetch(FetchDescriptor<TemplateRecord>())) ?? []).map { t in
            ExportDocument.Template(id: t.id, version: t.version, title: t.title, servings: Decimal(exactly: t.servings), favorite: t.favorite,
                                    items: t.ingredients.map { .init(name: $0.name, quantity: $0.quantity, unit: $0.unit.rawValue, normalizedQuantity: $0.normalizedQuantity,
                                                                     preparation: $0.preparation.rawValue, quantityOrigin: "manual",
                                                                     snapshot: NutrientSnapshot(food: $0.food, normalizedQuantity: $0.normalizedQuantity)) })
        }
        let days = ((try? context.fetch(FetchDescriptor<DayStatusRecord>())) ?? []).map { ExportDocument.DayStatus(localDay: $0.localDay, completed: $0.completed) }
        let document = ExportDocument(
            exportedAt: Date(), timeZone: timeZone.identifier,
            profile: .init(focus: profile.focusRaw, hideEnergy: profile.hideEnergy, keepPhotos: profile.keepPhotos, consentVersion: profile.consentVersion),
            goals: goals(),
            meals: meals.map { .init(id: $0.id, title: $0.title, type: $0.mealType, localDay: $0.localDay, occurredAtUTC: $0.occurredAt, timeZoneID: $0.timeZoneID, items: $0.sortedItems.compactMap(item)) },
            templates: templates, days: days)
        let url = FileManager.default.temporaryDirectory.appending(path: "Luma-Export.json")
        try document.encoded().write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }

    func deleteAll() throws {
        try context.delete(model: MealItemRecord.self)
        try context.delete(model: MealRecord.self)
        try context.delete(model: TemplateRecord.self)
        try context.delete(model: DayStatusRecord.self)
        try context.delete(model: GoalRecord.self)
        try context.delete(model: CustomFoodRecord.self)
        try context.delete(model: ProfileRecord.self)
        try commit()
        PhotoStore.deleteAll()
        Keychain.delete(Keychain.betaToken)
        UserDefaults.standard.removeObject(forKey: Catalog.recentKey)
    }
}

enum PhotoStore {
    static var directory: URL { URL.applicationSupportDirectory.appending(path: "Photos") }
    static func write(_ data: Data) throws -> String {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let name = UUID().uuidString + ".jpg"
        try data.write(to: directory.appending(path: name), options: [.atomic, .completeFileProtection])
        return name
    }
    static func delete(_ name: String) { try? FileManager.default.removeItem(at: directory.appending(path: name)) }
    static func deleteAll() { try? FileManager.default.removeItem(at: directory) }
    static func url(_ name: String) -> URL { directory.appending(path: name) }
}
