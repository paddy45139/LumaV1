import XCTest
@testable import LumaCore

final class DraftTests: XCTestCase {
    let fx = TestFixtures.shared
    var matcher: FoodMatcher {
        var rawRice = FoodVersion(source: "test", externalId: "R1", name: "Reis", preparation: .raw, aliases: ["Reis roh"], nutrients: [.energyKcal: 350, .proteinG: 7, .carbsG: 78, .fatG: 1], attribution: "t")
        rawRice.aliases.append("Reis ungekocht")
        let cookedRice = FoodVersion(source: "test", externalId: "R2", name: "Reis", preparation: .cooked, aliases: ["Reis gekocht"], nutrients: [.energyKcal: 130, .proteinG: 2.7, .carbsG: 28, .fatG: 0.3], attribution: "t")
        let carrot = FoodVersion(source: "test", externalId: "K", name: "Möhre", preparation: .raw, aliases: [], nutrients: [.energyKcal: 36, .proteinG: 1, .carbsG: 7, .fatG: 0.2], attribution: "t")
        return FoodMatcher(foods: Array(fx.foods.values) + [rawRice, cookedRice, carrot])
    }

    func result(_ draft: MealDraft, _ id: UUID, _ items: [AnalysisItem]) -> AnalysisResult {
        AnalysisResult(requestId: id, revision: draft.revision, title: "Haferflocken mit Joghurt", items: items, question: nil)
    }

    let oats = AnalysisItem(id: "a", query: "Haferflocken", quantity: 60, unit: .g, preparation: .dry, origin: .stated, needsReview: false)
    let yogurt = AnalysisItem(id: "b", query: "Naturjoghurt", quantity: 150, unit: .g, preparation: .unknown, origin: .stated, needsReview: false)

    func testA03SpokenCorrectionChangesExactlyOneRowAndIsUndoable() throws {
        var draft = MealDraft()
        let first = try draft.beginAnalysis()
        try draft.apply(result(draft, first.requestId, [oats, yogurt]), matcher: matcher)
        XCTAssertTrue(draft.blockingIssues.isEmpty)
        XCTAssertEqual(draft.totals[.energyKcal]?.known, 312)
        draft.edit("b") { $0.origin = .manual }
        let yogurtBefore = draft.items[1]
        let second = try draft.beginAnalysis()
        var corrected = oats; corrected.quantity = 40
        var yogurtSent = draft.analysisItems[1]; yogurtSent.needsReview = false
        let change = try draft.apply(result(draft, second.requestId, [corrected, yogurtSent]), matcher: matcher)
        XCTAssertEqual(change.changedIds, ["a"])
        XCTAssertEqual(draft.items[1], yogurtBefore)
        XCTAssertEqual(draft.totals[.energyKcal]?.known, 238)
        XCTAssertEqual(draft.totals[.magnesiumMg]?.known, 70)
        draft.undo()
        XCTAssertEqual(draft.totals[.energyKcal]?.known, 312)
    }

    func testA07StaleResponseAndDoubleSave() throws {
        var draft = MealDraft()
        let old = try draft.beginAnalysis()
        let staleResult = result(draft, old.requestId, [oats])
        let fresh = try draft.beginAnalysis()
        XCTAssertThrowsError(try draft.apply(staleResult, matcher: matcher)) { XCTAssertEqual($0 as? DraftError, .staleResponse) }
        try draft.apply(result(draft, fresh.requestId, [oats, yogurt]), matcher: matcher)
        XCTAssertThrowsError(try draft.apply(result(draft, fresh.requestId, [oats]), matcher: matcher))
        XCTAssertEqual(draft.items.count, 2)
        try draft.markSaved()
        XCTAssertThrowsError(try draft.markSaved()) { XCTAssertEqual($0 as? DraftError, .alreadySaved) }
    }

    func testA12UnclearPreparationAndPieceWithoutPortion() throws {
        var draft = MealDraft()
        let req = try draft.beginAnalysis()
        let rice = AnalysisItem(id: "r", query: "Reis", quantity: 180, unit: .g, preparation: .unknown, origin: .stated, needsReview: true)
        let piece = AnalysisItem(id: "h", query: "Haferflocken", quantity: 1, unit: .piece, preparation: .dry, origin: .stated, needsReview: false)
        try draft.apply(result(draft, req.requestId, [rice, piece]), matcher: matcher)
        XCTAssertNil(draft.items[0].food)
        XCTAssertEqual(draft.items[0].issue, .ambiguous)
        XCTAssertEqual(draft.items[0].alternatives.count, 2)
        XCTAssertEqual(draft.items[1].issue, .unitIncompatible)
        XCTAssertThrowsError(try draft.markSaved())
        draft.edit("r") { $0.food = $0.alternatives.first { $0.preparation == .cooked }; $0.preparation = .cooked }
        draft.edit("h") { $0.quantity = 40; $0.unit = .g }
        XCTAssertNoThrow(try draft.markSaved())
    }

    func testCookedRiceNeverMatchesRaw() {
        if case .unique(let food) = matcher.autoMatch(query: "Reis", preparation: .cooked) {
            XCTAssertEqual(food.preparation, .cooked)
        } else { XCTFail("expected unique cooked match") }
    }

    func testPhotoQuantitiesMarkedEstimatedAndCorrectionKeepsOthers() throws {
        var draft = MealDraft()
        let req = try draft.beginAnalysis()
        try draft.apply(result(draft, req.requestId, [oats, yogurt]), matcher: matcher, imageEstimate: true)
        XCTAssertTrue(draft.items.allSatisfy(\.isEstimated))
        let corr = try draft.beginAnalysis()
        var changed = draft.analysisItems[1]; changed.quantity = 60; changed.origin = .stated
        try draft.apply(result(draft, corr.requestId, [draft.analysisItems[0], changed]), matcher: matcher)
        XCTAssertEqual(draft.items[0].origin, .estimated)
        XCTAssertEqual(draft.items[1].origin, .stated)
        XCTAssertEqual(draft.items[1].quantity, 60)
    }

    func testSearchSynonymsUmlautsAndRanking() {
        XCTAssertEqual(matcher.search("Karotte").first?.name, "Möhre")
        XCTAssertEqual(matcher.search("mohre").first?.name, "Möhre")
        XCTAssertEqual(matcher.search("Hafer").first?.name, "Haferflocken")
        XCTAssertTrue(matcher.search("").isEmpty)
    }

    func testA11BarcodeValidationKeepsLeadingZeros() {
        XCTAssertTrue(Barcode.isValid("4006381333931"))
        XCTAssertTrue(Barcode.isValid("036000291452"))
        XCTAssertTrue(Barcode.isValid("96385074"))
        XCTAssertFalse(Barcode.isValid("4006381333932"))
        XCTAssertFalse(Barcode.isValid("12345"))
        XCTAssertEqual("0036000291452".count, 13)
        XCTAssertTrue(Barcode.isValid("0036000291452"))
    }
}
