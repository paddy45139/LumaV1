import Foundation

/// JSON export (schemaVersion 1). Contains no tokens, audio or photos.
public struct ExportDocument: Codable, Sendable {
    public struct Profile: Codable, Sendable {
        public var focus: [String]
        public var hideEnergy: Bool
        public var keepPhotos: Bool
        public var consentVersion: Int?
        public init(focus: [String], hideEnergy: Bool, keepPhotos: Bool, consentVersion: Int?) {
            self.focus = focus; self.hideEnergy = hideEnergy; self.keepPhotos = keepPhotos; self.consentVersion = consentVersion
        }
    }
    public struct Item: Codable, Sendable {
        public var name: String
        public var quantity: Decimal
        public var unit: String
        public var normalizedQuantity: Decimal
        public var preparation: String
        public var quantityOrigin: String
        public var snapshot: NutrientSnapshot
        public init(name: String, quantity: Decimal, unit: String, normalizedQuantity: Decimal, preparation: String, quantityOrigin: String, snapshot: NutrientSnapshot) {
            self.name = name; self.quantity = quantity; self.unit = unit; self.normalizedQuantity = normalizedQuantity
            self.preparation = preparation; self.quantityOrigin = quantityOrigin; self.snapshot = snapshot
        }
    }
    public struct Meal: Codable, Sendable {
        public var id: UUID
        public var title: String
        public var type: String
        public var localDay: String
        public var occurredAtUTC: Date
        public var timeZoneID: String
        public var items: [Item]
        public init(id: UUID, title: String, type: String, localDay: String, occurredAtUTC: Date, timeZoneID: String, items: [Item]) {
            self.id = id; self.title = title; self.type = type; self.localDay = localDay
            self.occurredAtUTC = occurredAtUTC; self.timeZoneID = timeZoneID; self.items = items
        }
    }
    public struct Template: Codable, Sendable {
        public var id: UUID
        public var version: Int
        public var title: String
        public var servings: Decimal
        public var favorite: Bool
        public var items: [Item]
        public init(id: UUID, version: Int, title: String, servings: Decimal, favorite: Bool, items: [Item]) {
            self.id = id; self.version = version; self.title = title; self.servings = servings; self.favorite = favorite; self.items = items
        }
    }
    public struct DayStatus: Codable, Sendable {
        public var localDay: String
        public var completed: Bool
        public init(localDay: String, completed: Bool) { self.localDay = localDay; self.completed = completed }
    }

    public var schemaVersion = 1
    public var exportedAt: Date
    public var timeZone: String
    public var profile: Profile
    public var goals: [GoalVersion]
    public var meals: [Meal]
    public var templates: [Template]
    public var days: [DayStatus]

    public init(exportedAt: Date, timeZone: String, profile: Profile, goals: [GoalVersion], meals: [Meal], templates: [Template], days: [DayStatus]) {
        self.exportedAt = exportedAt; self.timeZone = timeZone; self.profile = profile
        self.goals = goals; self.meals = meals; self.templates = templates; self.days = days
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }
}
