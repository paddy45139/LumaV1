import XCTest
@testable import LumaCore

final class DemoParserTests: XCTestCase {
    static let catalog: CatalogFile = {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../Luma/Resources/DemoCatalog.json").standardized
        return try! CatalogFile.load(from: Data(contentsOf: url))
    }()
    let parser = DemoPhraseParser(matcher: FoodMatcher(foods: DemoParserTests.catalog.foods))

    func ids() -> () -> String { var n = 0; return { n += 1; return "i\(n)" } }

    func testDemoCatalogValidatesAndIsMarkedDemo() {
        XCTAssertTrue(Self.catalog.isDemo)
        XCTAssertGreaterThanOrEqual(Self.catalog.foods.count, 20)
    }

    func testBreakfastSentenceAndCorrection() {
        let next = ids()
        let first = parser.interpret("Ich hatte heute Morgen zwei Eier, eine halbe Avocado, zwei Scheiben Vollkornbrot und einen Cappuccino.", current: [], newId: next)
        XCTAssertEqual(first.items.map(\.query), ["Ei", "Avocado", "Vollkornbrot", "Cappuccino"])
        XCTAssertEqual(first.items.map(\.quantity), [2, 0.5, 2, 1])
        XCTAssertEqual(first.items.map(\.unit), [.piece, .piece, .piece, .portion])
        let second = parser.interpret("Es war doch nur ein Ei und zusätzlich eine Banane.", current: first.items, newId: next)
        XCTAssertEqual(second.items.map(\.query), ["Ei", "Avocado", "Vollkornbrot", "Cappuccino", "Banane"])
        XCTAssertEqual(second.items[0].quantity, 1)
        XCTAssertEqual(second.items[0].id, first.items[0].id)
        XCTAssertEqual(Array(second.items[1...3]), Array(first.items[1...3]))
    }

    func testOatsYogurtF1ToF2() {
        let next = ids()
        let first = parser.interpret("60 Gramm Haferflocken und 150 Gramm Naturjoghurt", current: [], newId: next)
        XCTAssertEqual(first.items.map(\.quantity), [60, 150])
        XCTAssertEqual(first.items.map(\.unit), [.g, .g])
        let second = parser.interpret("Doch nur 40 Gramm Haferflocken", current: first.items, newId: next)
        XCTAssertEqual(second.items.map(\.quantity), [40, 150])
        XCTAssertEqual(second.items[1], first.items[1])
    }

    func testAvocadoChangeAndHalf() {
        let start = [AnalysisItem(id: "x", query: "Lachs", quantity: 120, unit: .g, preparation: .cooked, origin: .estimated, needsReview: false),
                     AnalysisItem(id: "y", query: "Avocado", quantity: 100, unit: .g, preparation: .raw, origin: .estimated, needsReview: false)]
        let changed = parser.interpret("Avocado auf 60 Gramm ändern", current: start, newId: ids())
        XCTAssertEqual(changed.items[1].quantity, 60)
        XCTAssertEqual(changed.items[1].origin, .stated)
        XCTAssertEqual(changed.items[0], start[0])
        let half = parser.interpret("Nur die halbe Avocado", current: start, newId: ids())
        XCTAssertEqual(half.items[1].quantity, 50)
    }

    func testNonFoodAsksQuestion() {
        let result = parser.interpret("…", current: [], newId: ids())
        XCTAssertTrue(result.items.isEmpty)
        XCTAssertNotNil(result.question)
    }
}
