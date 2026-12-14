import SwiftData
import XCTest
import LumaCore
@testable import Luma

@MainActor
final class PersistenceTests: XCTestCase {
    var container: ModelContainer!
    var store: MealStore!
    let tz = TimeZone(identifier: "Europe/Berlin")!
    let day = LocalDay(year: 2026, month: 12, day: 14)

    override func setUp() async throws {
        container = try LumaStore.container(demo: true, inMemory: true)
        store = MealStore(context: container.mainContext)
    }

    func food(_ id: String, _ kcal: Decimal, magnesium: Decimal?) -> FoodVersion {
        var nutrients: [NutrientKey: Decimal] = [.energyKcal: kcal, .proteinG: 4, .carbsG: 5, .fatG: 2.5]
        if let magnesium { nutrients[.magnesiumMg] = magnesium }
        return FoodVersion(source: "test", externalId: id, name: id, nutrients: nutrients, attribution: "Test")
    }

    func draft() -> MealDraft {
        MealDraft(title: "Test", items: [
            DraftItem(query: "A", quantity: 60, unit: .g, food: food("A", 370, magnesium: 130)),
            DraftItem(query: "B", quantity: 150, unit: .g, food: food("B", 60, magnesium: 12))
        ])
    }

    func testSaveIsAtomicIdempotentAndSnapshotted() throws {
        var d = draft()
        let date = day.start(in: tz).addingTimeInterval(8 * 3600)
        let first = try store.save(&d, type: .breakfast, at: date, day: day, timeZone: tz, photo: nil, keepPhoto: false)
        let second = try store.save(&d, type: .breakfast, at: date, day: day, timeZone: tz, photo: nil, keepPhoto: false)
        XCTAssertEqual(first.id, second.id)
        XCTAssertEqual(store.meals(on: day).count, 1)
        let totals = NutritionCalculator.totals(store.meals(on: day)[0].snapshots)
        XCTAssertEqual(totals[.energyKcal]?.known, 312)
        XCTAssertEqual(totals[.magnesiumMg]?.known, 96)
    }

    func testUnsavableDraftLeavesNoRecord() {
        var d = MealDraft(items: [DraftItem(query: "X", quantity: nil, unit: .g, food: food("X", 100, magnesium: nil))])
        XCTAssertThrowsError(try store.save(&d, type: .snack, at: Date(), day: day, timeZone: tz, photo: nil, keepPhoto: false))
        XCTAssertEqual(store.mealCount(), 0)
    }

    func testMoveClearsCompletionOfEmptiedDayAndDeleteCascades() throws {
        var d = draft()
        let meal = try store.save(&d, type: .lunch, at: day.start(in: tz).addingTimeInterval(12 * 3600), day: day, timeZone: tz, photo: nil, keepPhoto: false)
        try store.setCompleted(day, true)
        try store.move(meal, to: day.adding(days: -1), timeZone: tz)
        XCTAssertFalse(store.isCompleted(day))
        XCTAssertEqual(store.meals(on: day.adding(days: -1)).count, 1)
        try store.delete(meal)
        XCTAssertEqual(try container.mainContext.fetchCount(FetchDescriptor<MealItemRecord>()), 0)
    }

    func testTemplateVersioningKeepsHistory() throws {
        let d = draft()
        let v1 = try store.saveTemplate(title: "Bowl", servings: 2, favorite: true, items: d.items)
        let half = store.templateDraft(v1, portions: 1)
        XCTAssertEqual(NutritionCalculator.totals(half.snapshots)[.energyKcal]?.known, 156)
        let v2 = try store.saveTemplate(title: "Bowl", servings: 2, favorite: true, items: Array(d.items.prefix(1)), replacing: v1)
        XCTAssertEqual(v2.version, 2)
        XCTAssertEqual(store.templates().map(\.id), [v2.id])
        XCTAssertEqual(v1.ingredients.count, 2)
    }

    func testExportContainsNoSecrets() throws {
        Keychain.save("secret-token", for: Keychain.betaToken)
        var d = draft()
        try store.save(&d, type: .snack, at: Date(), day: day, timeZone: tz, photo: nil, keepPhoto: false)
        let text = try String(contentsOf: store.export(timeZone: tz), encoding: .utf8)
        XCTAssertFalse(text.contains("secret-token"))
        XCTAssertTrue(text.contains("\"schemaVersion\""))
        Keychain.delete(Keychain.betaToken)
    }
}
