import Foundation

/// Item returned by the gateway (schema meal_draft_v1). Carries no nutrient values.
public struct AnalysisItem: Codable, Equatable, Sendable {
    public var id: String
    public var query: String
    public var quantity: Decimal?
    public var unit: QuantityUnit?
    public var preparation: Preparation
    public var origin: QuantityOrigin
    public var needsReview: Bool

    public init(id: String, query: String, quantity: Decimal?, unit: QuantityUnit?, preparation: Preparation, origin: QuantityOrigin, needsReview: Bool) {
        self.id = id; self.query = query; self.quantity = quantity; self.unit = unit
        self.preparation = preparation; self.origin = origin; self.needsReview = needsReview
    }
}

public struct AnalysisResult: Codable, Equatable, Sendable {
    public var requestId: UUID
    public var revision: Int
    public var title: String?
    public var items: [AnalysisItem]
    public var question: String?

    public init(requestId: UUID, revision: Int, title: String?, items: [AnalysisItem], question: String?) {
        self.requestId = requestId; self.revision = revision; self.title = title; self.items = items; self.question = question
    }
}

public enum DraftIssue: Equatable, Sendable {
    case noMatch
    case ambiguous
    case quantityMissing
    case unitIncompatible
    case missingRequiredNutrients

    public var message: String {
        switch self {
        case .noMatch: return "Kein passender Eintrag – suche oder lege das Lebensmittel an."
        case .ambiguous: return "Bitte wähle den passenden Eintrag, z. B. roh oder gekocht."
        case .quantityMissing: return "Menge fehlt – bitte ergänzen."
        case .unitIncompatible: return "Für diese Einheit ist kein Gewicht hinterlegt. Bitte in Gramm angeben."
        case .missingRequiredNutrients: return "Energie oder Makros fehlen für diesen Eintrag."
        }
    }
}

public struct DraftItem: Identifiable, Equatable, Sendable {
    public var id: String
    public var query: String
    public var quantity: Decimal?
    public var unit: QuantityUnit?
    public var preparation: Preparation
    public var origin: QuantityOrigin
    public var needsReview: Bool
    public var food: FoodVersion?
    public var alternatives: [FoodVersion] = []
    public var recipeVersionRef: UUID?

    public init(id: String = UUID().uuidString, query: String, quantity: Decimal?, unit: QuantityUnit?,
                preparation: Preparation = .unknown, origin: QuantityOrigin = .manual, needsReview: Bool = false, food: FoodVersion? = nil) {
        self.id = id; self.query = query; self.quantity = quantity; self.unit = unit
        self.preparation = preparation; self.origin = origin; self.needsReview = needsReview; self.food = food
    }

    public var displayName: String { food?.name ?? query }
    public var isEstimated: Bool { origin == .estimated }

    public var normalizedQuantity: Decimal? {
        guard let food, let quantity, let unit else { return nil }
        return try? NutritionCalculator.normalize(quantity: quantity, unit: unit, food: food)
    }

    public var snapshot: NutrientSnapshot? {
        guard let food, let normalizedQuantity else { return nil }
        return NutrientSnapshot(food: food, normalizedQuantity: normalizedQuantity)
    }

    public var issue: DraftIssue? {
        guard let food else { return alternatives.isEmpty ? .noMatch : .ambiguous }
        guard quantity != nil, unit != nil else { return .quantityMissing }
        if normalizedQuantity == nil { return .unitIncompatible }
        if NutrientKey.required.contains(where: { food.value($0) == nil }) { return .missingRequiredNutrients }
        return nil
    }

    var asAnalysisItem: AnalysisItem {
        AnalysisItem(id: id, query: query, quantity: quantity, unit: unit, preparation: preparation, origin: origin, needsReview: needsReview)
    }
}

public struct DraftChange: Equatable, Sendable {
    public var changedIds: Set<String> = []
    public var addedIds: Set<String> = []
    public var removed: [DraftItem] = []
}

public enum DraftError: Error, Equatable {
    case staleResponse
    case alreadySaved
    case notSavable([String])
    case analysisInProgress
}

/// One meal draft: Entwurf → Analyse → Zuordnung → Prüfung → Speichern. Revision-guarded.
public struct MealDraft: Sendable {
    public let id: UUID
    public private(set) var revision: Int = 0
    public var title: String
    public var items: [DraftItem]
    public var question: String?
    public private(set) var lastChange = DraftChange()
    public private(set) var undoStack: [[DraftItem]] = []
    public private(set) var pendingRequestId: UUID?
    public private(set) var isSaved = false
    public var photoUploaded = false

    public init(id: UUID = UUID(), title: String = "", items: [DraftItem] = []) {
        self.id = id; self.title = title; self.items = items
    }

    public var canUndo: Bool { !undoStack.isEmpty }

    /// Items sent to /v1/parse for a correction: minimal ingredient list, no nutrients, no history.
    public var analysisItems: [AnalysisItem] { items.map(\.asAnalysisItem) }

    public mutating func beginAnalysis(requestId: UUID = UUID()) throws -> (requestId: UUID, revision: Int) {
        guard !isSaved else { throw DraftError.alreadySaved }
        pendingRequestId = requestId
        return (requestId, revision)
    }

    public mutating func cancelAnalysis() { pendingRequestId = nil }

    /// Applies a complete proposed item list. Unchanged rows keep their local match and manual values.
    @discardableResult
    public mutating func apply(_ result: AnalysisResult, matcher: FoodMatcher, imageEstimate: Bool = false) throws -> DraftChange {
        guard !isSaved else { throw DraftError.alreadySaved }
        guard result.requestId == pendingRequestId, result.revision == revision else { throw DraftError.staleResponse }
        pendingRequestId = nil
        var change = DraftChange()
        let existing = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        var next: [DraftItem] = []
        for proposed in result.items {
            var origin = proposed.origin
            if imageEstimate && origin == .stated && existing[proposed.id] == nil { origin = .estimated }
            if var current = existing[proposed.id] {
                if current.asAnalysisItem == proposed { next.append(current); continue }
                let sameFood = FoodMatcher.normalize(current.query) == FoodMatcher.normalize(proposed.query) && current.preparation == proposed.preparation
                current.query = proposed.query
                current.quantity = proposed.quantity
                current.unit = proposed.unit
                current.preparation = proposed.preparation
                current.origin = origin
                current.needsReview = proposed.needsReview
                if !sameFood { current.food = nil; current.alternatives = []; Self.resolve(&current, matcher: matcher) }
                change.changedIds.insert(current.id)
                next.append(current)
            } else {
                var item = DraftItem(id: proposed.id, query: proposed.query, quantity: proposed.quantity, unit: proposed.unit,
                                     preparation: proposed.preparation, origin: origin, needsReview: proposed.needsReview)
                Self.resolve(&item, matcher: matcher)
                change.addedIds.insert(item.id)
                next.append(item)
            }
        }
        let keptIds = Set(next.map(\.id))
        change.removed = items.filter { !keptIds.contains($0.id) }
        undoStack.append(items)
        items = next
        if let title = result.title, !title.isEmpty, title != self.title { self.title = title }
        question = result.question
        revision += 1
        lastChange = change
        return change
    }

    public static func resolve(_ item: inout DraftItem, matcher: FoodMatcher) {
        switch matcher.autoMatch(query: item.query, preparation: item.preparation) {
        case .unique(let food):
            item.food = food
            item.alternatives = []
        case .ambiguous(let options):
            item.food = nil
            item.alternatives = options
        case .none:
            item.food = nil
            item.alternatives = []
        }
    }

    public mutating func undo() {
        guard let previous = undoStack.popLast() else { return }
        items = previous
        revision += 1
        pendingRequestId = nil
        lastChange = DraftChange()
    }

    public mutating func edit(_ id: String, _ transform: (inout DraftItem) -> Void) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        undoStack.append(items)
        transform(&items[index])
        revision += 1
        pendingRequestId = nil
    }

    public mutating func add(_ item: DraftItem) {
        undoStack.append(items)
        items.append(item)
        revision += 1
        pendingRequestId = nil
    }

    public mutating func remove(_ id: String) {
        undoStack.append(items)
        items.removeAll { $0.id == id }
        revision += 1
        pendingRequestId = nil
    }

    public var blockingIssues: [String] {
        if items.isEmpty { return ["Füge mindestens eine Zutat hinzu."] }
        return items.compactMap { item in item.issue.map { "\(item.displayName): \($0.message)" } }
    }

    public var snapshots: [NutrientSnapshot] { items.compactMap(\.snapshot) }
    public var totals: [NutrientKey: NutrientTotal] { NutritionCalculator.totals(snapshots) }

    /// Allows exactly one save per draft.
    public mutating func markSaved() throws {
        guard !isSaved else { throw DraftError.alreadySaved }
        guard pendingRequestId == nil else { throw DraftError.analysisInProgress }
        let issues = blockingIssues
        guard issues.isEmpty else { throw DraftError.notSavable(issues) }
        isSaved = true
    }
}
