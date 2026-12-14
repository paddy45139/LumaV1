import Foundation
import LumaCore

struct TestFixtures {
    let foods: [String: FoodVersion]
    let cases: [String: [String: Decimal]]
    let raw: [String: Any]

    static let shared: TestFixtures = {
        let url = Bundle.module.url(forResource: "Luma-Tests", withExtension: "json", subdirectory: "Fixtures")!
        let data = try! Data(contentsOf: url)
        let json = try! JSONSerialization.jsonObject(with: data) as! [String: Any]
        let names = ["A": "Haferflocken", "B": "Naturjoghurt", "C": "Testprodukt", "D": "Testprodukt Null"]
        var foods: [String: FoodVersion] = [:]
        for (id, values) in json["foods"] as! [String: [String: Any]] {
            var nutrients: [NutrientKey: Decimal] = [:]
            for (key, value) in values {
                if let number = value as? NSNumber, let nutrient = NutrientKey(rawValue: key) {
                    nutrients[nutrient] = Decimal(exactly: number.doubleValue)
                }
            }
            foods[id] = FoodVersion(source: "test", externalId: id, name: names[id]!, preparation: id == "A" ? .dry : .unknown,
                                    nutrients: nutrients, attribution: "Synthetische Testdaten")
        }
        var cases: [String: [String: Decimal]] = [:]
        for (id, value) in json["cases"] as! [String: [String: Any]] {
            if let grams = value["grams"] as? [String: NSNumber] {
                cases[id] = grams.mapValues { Decimal(exactly: $0.doubleValue) }
            }
        }
        return TestFixtures(foods: foods, cases: cases, raw: json)
    }()

    func snapshots(_ caseId: String) -> [NutrientSnapshot] {
        cases[caseId]!.sorted { $0.key < $1.key }.map { NutrientSnapshot(food: foods[$0.key]!, normalizedQuantity: $0.value) }
    }

    func expected(_ caseId: String) -> [String: Any] {
        ((raw["cases"] as! [String: Any])[caseId] as! [String: Any])
    }
}

func dec(_ s: String) -> Decimal { Decimal(string: s, locale: Locale(identifier: "en_US_POSIX"))! }
