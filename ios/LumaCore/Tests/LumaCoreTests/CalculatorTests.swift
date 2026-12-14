import XCTest
@testable import LumaCore

final class CalculatorTests: XCTestCase {
    let fx = TestFixtures.shared

    func testF1toF5MatchFixtureTable() {
        for id in ["F1", "F2", "F3", "F4", "F5"] {
            let totals = NutritionCalculator.totals(fx.snapshots(id))
            let expected = fx.expected(id)["expectedKnownSum"] as! [String: NSNumber]
            for (key, value) in expected {
                let nutrient = NutrientKey(rawValue: key)!
                XCTAssertEqual(totals[nutrient]!.known, Decimal(exactly: value.doubleValue), "\(id) \(key)")
            }
            let missing = Set(fx.expected(id)["missingKeys"] as! [String])
            for key in [NutrientKey.energyKcal, .proteinG, .carbsG, .fatG, .magnesiumMg] {
                XCTAssertEqual(totals[key]!.missingCount > 0, missing.contains(key.rawValue), "\(id) \(key)")
            }
        }
    }

    func testF3ShowsMinimumAndMissingCount() {
        let totals = NutritionCalculator.totals(fx.snapshots("F3"))
        XCTAssertEqual(LumaFormat.total(totals[.magnesiumMg]!, key: .magnesiumMg), "mind. 96\u{00A0}mg · 1 Angabe fehlt")
        XCTAssertEqual(LumaFormat.total(totals[.energyKcal]!, key: .energyKcal), "412\u{00A0}kcal")
    }

    func testF4MeasuredZeroIsComplete() {
        let totals = NutritionCalculator.totals(fx.snapshots("F4"))
        XCTAssertTrue(totals[.magnesiumMg]!.isComplete)
        XCTAssertEqual(totals[.magnesiumMg]!.known, 96)
    }

    func testF5RecipeOnePortionOfTwo() {
        let a = fx.foods["A"]!, b = fx.foods["B"]!
        let scaled = NutritionCalculator.scaleForRecipe(normalizedQuantities: [60, 150], servings: 2, portions: 1)
        let totals = NutritionCalculator.totals([NutrientSnapshot(food: a, normalizedQuantity: scaled[0]), NutrientSnapshot(food: b, normalizedQuantity: scaled[1])])
        XCTAssertEqual(totals[.energyKcal]!.known, 156)
        XCTAssertEqual(totals[.fatG]!.known, dec("3.975"))
        XCTAssertEqual(totals[.magnesiumMg]!.known, 48)
    }

    func testA10SnapshotsSurviveCatalogChange() {
        var a = fx.foods["A"]!
        let snapshot = NutrientSnapshot(food: a, normalizedQuantity: 30)
        a.nutrients["energy_kcal"] = 999
        a.version = "2"
        XCTAssertEqual(snapshot.contribution(.energyKcal), 111)
        XCTAssertEqual(snapshot.recalculated(normalizedQuantity: 60).contribution(.energyKcal), 222)
    }

    func testRoundingAndGermanFormatting() {
        XCTAssertEqual(LumaFormat.amount(dec("7.95"), key: .fatG), "8\u{00A0}g")
        XCTAssertEqual(LumaFormat.amount(dec("13.85"), key: .proteinG), "13,9\u{00A0}g")
        XCTAssertEqual(LumaFormat.amount(dec("1420.4"), key: .energyKcal), "1.420\u{00A0}kcal")
        XCTAssertEqual(LumaFormat.amount(dec("0.004"), key: .vitaminB12Ug), "<\u{00A0}0,01\u{00A0}µg")
        XCTAssertEqual(LumaFormat.amount(dec("87.33333"), key: .magnesiumMg), "87,33\u{00A0}mg")
        XCTAssertEqual(LumaFormat.parseDecimal("1.250,5"), dec("1250.5"))
        XCTAssertNil(LumaFormat.parseDecimal("abc"))
    }

    func testA19GoalComparisonPercent() {
        let monday = LocalDay(year: 2026, month: 12, day: 7)
        let days = (0..<3).map { DayData(day: monday.adding(days: $0), completed: true, items: fx.snapshots("F1")) }
        let goals = [GoalVersion(validFrom: monday, targets: [.energyKcal: 300]), GoalVersion(validFrom: monday.adding(days: 2), targets: [.energyKcal: 400])]
        let comparison = WeekAggregator.goalComparison(days, key: .energyKcal) { GoalVersion.active(on: $0, in: goals)?.target(.energyKcal) }
        XCTAssertEqual(comparison.actual, 936)
        XCTAssertEqual(comparison.target, 1000)
        XCTAssertEqual(comparison.percent, 94)
        XCTAssertEqual(GoalVersion.active(on: monday, in: goals)?.target(.energyKcal), 300)
    }

    func testUnitConversionNeverInvented() {
        let a = fx.foods["A"]!
        XCTAssertThrowsError(try NutritionCalculator.normalize(quantity: 1, unit: .piece, food: a))
        XCTAssertThrowsError(try NutritionCalculator.normalize(quantity: 100, unit: .ml, food: a))
        XCTAssertThrowsError(try NutritionCalculator.normalize(quantity: 0, unit: .g, food: a))
        var egg = a
        egg.portions = [Portion(label: "1 Stück (M)", unit: .piece, equivalentAmount: 58, equivalentUnit: .g, source: "test")]
        XCTAssertEqual(try NutritionCalculator.normalize(quantity: 2, unit: .piece, food: egg), 116)
    }

    func testValidationRejectsImplausibleAndMissing() {
        var food = fx.foods["A"]!
        food.nutrients["fat_g"] = 150
        XCTAssertThrowsError(try FoodValidator.validate(food))
        food = fx.foods["A"]!
        food.nutrients.removeValue(forKey: "energy_kcal")
        XCTAssertThrowsError(try FoodValidator.validate(food))
        food = fx.foods["A"]!
        food.nutrients["protein_g"] = -1
        XCTAssertThrowsError(try FoodValidator.validate(food))
        XCTAssertNoThrow(try FoodValidator.validate(fx.foods["C"]!))
        XCTAssertNil(NutritionCalculator.percent(actual: 10, target: 0))
    }

    func testSnapshotCodingRoundTripIsExact() throws {
        let snapshot = fx.snapshots("F1")[0]
        let data = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(NutrientSnapshot.self, from: data)
        XCTAssertEqual(decoded.contribution(.proteinG), dec("7.8"))
        XCTAssertEqual(decoded, snapshot)
    }
}
