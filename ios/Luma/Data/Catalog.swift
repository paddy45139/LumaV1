import Foundation
import Observation
import LumaCore

/// Local food catalog: bundled catalog (demo or imported) plus user-created foods. Search runs offline.
@Observable @MainActor
final class Catalog {
    static let recentKey = "luma.recentFoods"
    private(set) var bundled: CatalogFile
    private(set) var custom: [FoodVersion] = []
    private(set) var recent: [String] = UserDefaults.standard.stringArray(forKey: Catalog.recentKey) ?? []

    init(bundle: Bundle = .main) {
        let url = bundle.url(forResource: "Catalog", withExtension: "json") ?? bundle.url(forResource: "DemoCatalog", withExtension: "json")
        if let url, let data = try? Data(contentsOf: url), let file = try? CatalogFile.load(from: data) {
            bundled = file
        } else {
            bundled = CatalogFile(schemaVersion: 1, source: "none", version: "0", license: "", isDemo: true, foods: [])
        }
    }

    var isDemo: Bool { bundled.isDemo }
    var foods: [FoodVersion] { bundled.foods + custom }
    var matcher: FoodMatcher { FoodMatcher(foods: foods, favorites: Set(recent)) }

    func setCustom(_ foods: [FoodVersion]) { custom = foods }

    func recordUse(_ food: FoodVersion) {
        recent.removeAll { $0 == food.stableSourceId }
        recent.insert(food.stableSourceId, at: 0)
        recent = Array(recent.prefix(20))
        UserDefaults.standard.set(recent, forKey: Self.recentKey)
    }

    var recentFoods: [FoodVersion] {
        recent.compactMap { id in foods.last { $0.stableSourceId == id } }
    }

    func food(barcode: String) -> FoodVersion? { foods.first { $0.barcode == barcode } }

    func sourceLabel(_ food: FoodVersion) -> String {
        food.source == "demo" ? "Demo · Beispieldaten" : food.attribution
    }
}
