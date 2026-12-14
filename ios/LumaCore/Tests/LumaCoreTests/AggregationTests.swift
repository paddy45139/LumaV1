import XCTest
@testable import LumaCore

final class AggregationTests: XCTestCase {
    let fx = TestFixtures.shared

    func week() -> [DayData] {
        let monday = LocalDay(year: 2026, month: 12, day: 7)
        let plan: [(String?, Bool)] = [("F1", true), ("F2", true), ("F3", true), ("F4", true), ("F1", false), (nil, false), (nil, false)]
        return plan.enumerated().map { index, entry in
            DayData(day: monday.adding(days: index), completed: entry.1, items: entry.0.map { fx.snapshots($0) } ?? [])
        }
    }

    func testF6WeeklyMeansWithDifferentDenominators() {
        let energy = WeekAggregator.mean(week(), key: .energyKcal)
        XCTAssertEqual(energy.days, 4)
        XCTAssertEqual(energy.mean, dec("343.5"))
        let magnesium = WeekAggregator.mean(week(), key: .magnesiumMg)
        XCTAssertEqual(magnesium.days, 3)
        XCTAssertEqual(magnesium.sum, 262)
        XCTAssertEqual(LumaFormat.amount(magnesium.mean!, key: .magnesiumMg), "87,33\u{00A0}mg")
        XCTAssertTrue(magnesium.isShowable)
        let top = WeekAggregator.topSources(week(), key: .magnesiumMg)
        XCTAssertEqual(top.first?.sourceId, "test:A")
        XCTAssertEqual(top.first?.amount, 208)
        XCTAssertEqual(WeekAggregator.completedDayCount(week()), 4)
    }

    func testMeanHiddenBelowThreeDays() {
        let days = Array(week().prefix(2))
        XCTAssertFalse(WeekAggregator.mean(days, key: .energyKcal).isShowable)
    }

    func testA16WeekBoundariesAcrossDST() {
        let berlin = TimeZone(identifier: "Europe/Berlin")!
        // DST starts 2026-03-29 (Sunday). 23:30 local on Saturday stays Saturday.
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = berlin
        let saturdayLate = calendar.date(from: DateComponents(year: 2026, month: 3, day: 28, hour: 23, minute: 30))!
        let day = LocalDay(date: saturdayLate, timeZone: berlin)
        XCTAssertEqual(day.description, "2026-03-28")
        XCTAssertEqual(day.isoWeekday, 6)
        let week = day.week
        XCTAssertEqual(week.first?.description, "2026-03-23")
        XCTAssertEqual(week.last?.description, "2026-03-29")
        XCTAssertEqual(Set(week).count, 7)
        XCTAssertEqual(week.last!.adding(days: 1).description, "2026-03-30")
        // Travel: same instant in Tokyo is a different local day; stored day is kept as confirmed.
        XCTAssertEqual(LocalDay(date: saturdayLate, timeZone: TimeZone(identifier: "Asia/Tokyo")!).description, "2026-03-29")
        XCTAssertEqual(LocalDay("2026-10-25")!.adding(days: 1).description, "2026-10-26")
        XCTAssertEqual(LocalDay("2026-12-31")!.adding(days: 1).description, "2027-01-01")
    }

    func testWeeklyInsightPriority() {
        let today = LocalDay(year: 2026, month: 12, day: 13)
        let names = ["test:A": "Haferflocken"]
        XCTAssertEqual(WeeklyInsight.make(totalMealCount: 1, week: week(), focus: .magnesiumMg, names: names, lastEntryBeforeWeek: nil, today: today), .firstEntry)
        let insight = WeeklyInsight.make(totalMealCount: 5, week: week(), focus: .magnesiumMg, names: names, lastEntryBeforeWeek: nil, today: today)
        XCTAssertEqual(insight?.text, "Haferflocken waren diese Woche deine größte erfasste Magnesiumquelle.")
        let partial = Array(week().prefix(2)) + week().suffix(5).map { DayData(day: $0.day, completed: false, items: $0.items) }
        XCTAssertEqual(WeeklyInsight.make(totalMealCount: 5, week: partial, focus: .magnesiumMg, names: names, lastEntryBeforeWeek: nil, today: today), .daysLogged(5))
        let empty = week().map { DayData(day: $0.day, completed: false, items: []) }
        XCTAssertEqual(WeeklyInsight.make(totalMealCount: 5, week: empty, focus: .magnesiumMg, names: names, lastEntryBeforeWeek: LocalDay(year: 2026, month: 11, day: 20), today: today), .welcomeBack)
    }

    func testExportIsValidJSON() throws {
        let doc = ExportDocument(exportedAt: Date(timeIntervalSince1970: 0), timeZone: "Europe/Berlin",
                                 profile: .init(focus: ["energy"], hideEnergy: true, keepPhotos: false, consentVersion: 1),
                                 goals: [], meals: [], templates: [], days: [.init(localDay: "2026-12-07", completed: true)])
        let object = try JSONSerialization.jsonObject(with: try doc.encoded()) as! [String: Any]
        XCTAssertEqual(object["schemaVersion"] as? Int, 1)
        XCTAssertNil(object["token"])
    }
}
