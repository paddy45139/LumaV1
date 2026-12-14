import Foundation
import SwiftData
import LumaCore

enum LumaSchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] {
        [ProfileRecord.self, GoalRecord.self, MealRecord.self, MealItemRecord.self, TemplateRecord.self, DayStatusRecord.self, CustomFoodRecord.self]
    }

    @Model final class ProfileRecord {
        var focusRaw: [String] = ["protein_g", "magnesium_mg"]
        var hideEnergy = false
        var keepPhotos = false
        var textConsent = false
        var photoConsent = false
        var consentVersion: Int?
        var consentAt: Date?
        var onboardingDone = false
        var createdAt = Date()
        init() {}

        var focus: [NutrientKey] { focusRaw.compactMap(NutrientKey.init(rawValue:)) }
    }

    @Model final class GoalRecord {
        @Attribute(.unique) var id: UUID
        var validFrom: String
        var targetsData: Data
        init(goal: GoalVersion) {
            id = goal.id
            validFrom = goal.validFrom.description
            targetsData = (try? JSONEncoder().encode(goal)) ?? Data()
        }
        var goal: GoalVersion? { try? JSONDecoder().decode(GoalVersion.self, from: targetsData) }
    }

    @Model final class MealRecord {
        @Attribute(.unique) var id: UUID
        @Attribute(.unique) var draftId: UUID
        var revision: Int
        var title: String
        var mealType: String
        var occurredAt: Date
        var localDay: String
        var timeZoneID: String
        var photoFile: String?
        var createdAt: Date
        var updatedAt: Date
        @Relationship(deleteRule: .cascade, inverse: \MealItemRecord.meal) var items: [MealItemRecord] = []

        init(draftId: UUID, title: String, mealType: String, occurredAt: Date, localDay: String, timeZoneID: String) {
            id = UUID(); self.draftId = draftId; revision = 1; self.title = title; self.mealType = mealType
            self.occurredAt = occurredAt; self.localDay = localDay; self.timeZoneID = timeZoneID
            let now = Date(); createdAt = now; updatedAt = now
        }

        var sortedItems: [MealItemRecord] { items.sorted { $0.position < $1.position } }
        var snapshots: [NutrientSnapshot] { sortedItems.compactMap(\.snapshot) }
        var energy: NutrientTotal { NutritionCalculator.totals(snapshots, keys: [.energyKcal])[.energyKcal] ?? NutrientTotal() }
        var type: MealType { MealType(rawValue: mealType) ?? .snack }
    }

    @Model final class MealItemRecord {
        @Attribute(.unique) var id: UUID
        var position: Int
        var name: String
        var quantity: Double
        var unit: String
        var normalizedQuantity: Double
        var preparation: String
        var origin: String
        var snapshotData: Data
        var foodData: Data
        var recipeVersionRef: UUID?
        var meal: MealRecord?

        init(position: Int, item: DraftItem, snapshot: NutrientSnapshot, food: FoodVersion, normalized: Decimal) {
            id = UUID(); self.position = position; name = food.name
            quantity = NSDecimalNumber(decimal: item.quantity ?? 0).doubleValue
            unit = (item.unit ?? .g).rawValue
            normalizedQuantity = NSDecimalNumber(decimal: normalized).doubleValue
            preparation = item.preparation.rawValue; origin = item.origin.rawValue
            snapshotData = (try? JSONEncoder().encode(snapshot)) ?? Data()
            foodData = (try? JSONEncoder().encode(food)) ?? Data()
            recipeVersionRef = item.recipeVersionRef
        }

        var snapshot: NutrientSnapshot? { try? JSONDecoder().decode(NutrientSnapshot.self, from: snapshotData) }
        var food: FoodVersion? { try? JSONDecoder().decode(FoodVersion.self, from: foodData) }
        var quantityDecimal: Decimal { Decimal(exactly: quantity) }
        var quantityUnit: QuantityUnit { QuantityUnit(rawValue: unit) ?? .g }
        var quantityOrigin: QuantityOrigin { QuantityOrigin(rawValue: origin) ?? .manual }

        var draftItem: DraftItem {
            var item = DraftItem(id: id.uuidString, query: name, quantity: quantityDecimal, unit: quantityUnit,
                                 preparation: Preparation(rawValue: preparation) ?? .unknown, origin: quantityOrigin, food: food)
            item.recipeVersionRef = recipeVersionRef
            return item
        }
    }

    @Model final class TemplateRecord {
        @Attribute(.unique) var id: UUID
        var templateId: UUID
        var version: Int
        var title: String
        var servings: Double
        var favorite: Bool
        var ingredientsData: Data
        var isCurrent: Bool
        var createdAt: Date

        init(templateId: UUID, version: Int, title: String, servings: Double, favorite: Bool, ingredients: [TemplateIngredient]) {
            id = UUID(); self.templateId = templateId; self.version = version; self.title = title
            self.servings = servings; self.favorite = favorite; isCurrent = true; createdAt = Date()
            ingredientsData = (try? JSONEncoder().encode(ingredients)) ?? Data()
        }
        var ingredients: [TemplateIngredient] { (try? JSONDecoder().decode([TemplateIngredient].self, from: ingredientsData)) ?? [] }
    }

    @Model final class DayStatusRecord {
        @Attribute(.unique) var localDay: String
        var completed: Bool
        var modifiedAt: Date
        init(localDay: String, completed: Bool) { self.localDay = localDay; self.completed = completed; modifiedAt = Date() }
    }

    @Model final class CustomFoodRecord {
        @Attribute(.unique) var id: String
        var foodData: Data
        var createdAt: Date
        init(food: FoodVersion) { id = food.id; foodData = (try? JSONEncoder().encode(food)) ?? Data(); createdAt = Date() }
        var food: FoodVersion? { try? JSONDecoder().decode(FoodVersion.self, from: foodData) }
    }
}

/// Add LumaSchemaV2 + a MigrationStage here; never change V1 models in place.
enum LumaMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [LumaSchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}

typealias ProfileRecord = LumaSchemaV1.ProfileRecord
typealias GoalRecord = LumaSchemaV1.GoalRecord
typealias MealRecord = LumaSchemaV1.MealRecord
typealias MealItemRecord = LumaSchemaV1.MealItemRecord
typealias TemplateRecord = LumaSchemaV1.TemplateRecord
typealias DayStatusRecord = LumaSchemaV1.DayStatusRecord
typealias CustomFoodRecord = LumaSchemaV1.CustomFoodRecord

struct TemplateIngredient: Codable, Hashable {
    var name: String
    var quantity: Decimal
    var unit: QuantityUnit
    var preparation: Preparation
    var normalizedQuantity: Decimal
    var food: FoodVersion
}

enum MealType: String, CaseIterable, Identifiable {
    case breakfast, lunch, dinner, snack
    var id: String { rawValue }
    var title: String {
        switch self {
        case .breakfast: return "Frühstück"
        case .lunch: return "Mittagessen"
        case .dinner: return "Abendessen"
        case .snack: return "Snack"
        }
    }
    static func suggested(for date: Date, calendar: Calendar = .current) -> MealType {
        switch calendar.component(.hour, from: date) {
        case 4..<11: return .breakfast
        case 11..<15: return .lunch
        case 17..<22: return .dinner
        default: return .snack
        }
    }
}

enum LumaStore {
    static func container(demo: Bool, inMemory: Bool) throws -> ModelContainer {
        let schema = Schema(versionedSchema: LumaSchemaV1.self)
        let configuration: ModelConfiguration
        if inMemory {
            configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        } else {
            let dir = URL.applicationSupportDirectory
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            configuration = ModelConfiguration(schema: schema, url: dir.appending(path: demo ? "Luma-Demo.store" : "Luma.store"))
        }
        return try ModelContainer(for: schema, migrationPlan: LumaMigrationPlan.self, configurations: [configuration])
    }
}
