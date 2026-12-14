import Foundation

public enum NutritionError: Error, Equatable, Sendable {
    case nonPositiveQuantity
    case incompatibleUnit(QuantityUnit, BasisUnit)
    case missingRequiredNutrient(NutrientKey)
    case implausibleValue(NutrientKey)
    case invalidBasis
    case noMatch
}

/// Nutrient snapshot frozen into a meal item at save time.
public struct NutrientSnapshot: Codable, Hashable, Sendable {
    public var foodRef: String
    public var sourceId: String
    public var attribution: String
    public var basisAmount: Decimal
    public var basisUnit: BasisUnit
    public var basisValues: [String: Decimal]
    public var contributions: [String: Decimal]

    public init(food: FoodVersion, normalizedQuantity: Decimal) {
        foodRef = food.id
        sourceId = food.stableSourceId
        attribution = food.attribution
        basisAmount = food.basisAmount
        basisUnit = food.basisUnit
        basisValues = food.nutrients
        contributions = NutritionCalculator.contributions(basisValues: food.nutrients, basisAmount: food.basisAmount, normalizedQuantity: normalizedQuantity)
    }

    public func recalculated(normalizedQuantity: Decimal) -> NutrientSnapshot {
        var copy = self
        copy.contributions = NutritionCalculator.contributions(basisValues: basisValues, basisAmount: basisAmount, normalizedQuantity: normalizedQuantity)
        return copy
    }

    public func contribution(_ key: NutrientKey) -> Decimal? { contributions[key.rawValue] }
}

public struct NutrientTotal: Equatable, Sendable {
    public var known: Decimal = 0
    public var knownCount = 0
    public var missingCount = 0
    public var isComplete: Bool { missingCount == 0 && knownCount > 0 }
    public var hasData: Bool { knownCount > 0 }
    public init() {}
}

public enum NutritionCalculator {
    /// Beitrag = Basiswert × normalisierte Menge / Basismenge.
    public static func contributions(basisValues: [String: Decimal], basisAmount: Decimal, normalizedQuantity: Decimal) -> [String: Decimal] {
        guard basisAmount > 0 else { return [:] }
        return basisValues.mapValues { $0 * normalizedQuantity / basisAmount }
    }

    /// Converts a stated quantity into the food's basis unit. Never equates ml and g without a portion definition.
    public static func normalize(quantity: Decimal, unit: QuantityUnit, food: FoodVersion) throws -> Decimal {
        guard quantity > 0 else { throw NutritionError.nonPositiveQuantity }
        if unit.rawValue == food.basisUnit.rawValue { return quantity }
        if let portion = food.portions.first(where: { $0.unit == unit && $0.equivalentUnit == food.basisUnit && $0.count > 0 }) {
            return quantity / portion.count * portion.equivalentAmount
        }
        throw NutritionError.incompatibleUnit(unit, food.basisUnit)
    }

    public static func totals(_ snapshots: [NutrientSnapshot], keys: [NutrientKey] = NutrientKey.allCases) -> [NutrientKey: NutrientTotal] {
        var result: [NutrientKey: NutrientTotal] = [:]
        for key in keys {
            var total = NutrientTotal()
            for snapshot in snapshots {
                if let value = snapshot.contribution(key) {
                    total.known += value
                    total.knownCount += 1
                } else {
                    total.missingCount += 1
                }
            }
            result[key] = total
        }
        return result
    }

    /// Recipe portion: ingredient shares are scaled, the parent sum is never counted separately.
    public static func scaleForRecipe(normalizedQuantities: [Decimal], servings: Decimal, portions: Decimal) -> [Decimal] {
        guard servings > 0, portions > 0 else { return [] }
        return normalizedQuantities.map { $0 * portions / servings }
    }

    public static func percent(actual: Decimal, target: Decimal) -> Int? {
        guard target > 0 else { return nil }
        return NSDecimalNumber(decimal: (actual * 100 / target).rounded(scale: 0)).intValue
    }
}

public enum FoodValidator {
    public static func validate(_ food: FoodVersion) throws {
        guard food.basisAmount > 0 else { throw NutritionError.invalidBasis }
        for key in NutrientKey.required where food.value(key) == nil {
            throw NutritionError.missingRequiredNutrient(key)
        }
        for (raw, value) in food.nutrients {
            guard let key = NutrientKey(rawValue: raw) else { continue }
            let per100 = value * 100 / food.basisAmount
            if value < 0 || per100 > key.plausibleMaxPer100 || !value.isFinite {
                throw NutritionError.implausibleValue(key)
            }
        }
        let macros = [NutrientKey.proteinG, .carbsG, .fatG].compactMap { food.value($0) }.reduce(0, +)
        if macros * 100 / food.basisAmount > 100 { throw NutritionError.implausibleValue(.fatG) }
    }
}
