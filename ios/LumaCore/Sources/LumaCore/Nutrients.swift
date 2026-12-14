import Foundation

public enum NutrientUnit: String, Codable, Sendable {
    case kcal, g, mg, ug

    public var symbol: String {
        switch self {
        case .kcal: return "kcal"
        case .g: return "g"
        case .mg: return "mg"
        case .ug: return "µg"
        }
    }

    /// Fraction digits used for display after summation.
    public var displayScale: Int {
        switch self {
        case .kcal: return 0
        case .g: return 1
        case .mg, .ug: return 2
        }
    }
}

public enum NutrientGroup: String, Codable, Sendable, CaseIterable {
    case energy, macros, fiber, vitamins, minerals

    public var title: String {
        switch self {
        case .energy: return "Energie"
        case .macros: return "Makronährstoffe"
        case .fiber: return "Ballaststoffe & Zucker"
        case .vitamins: return "Vitamine"
        case .minerals: return "Mineralstoffe"
        }
    }
}

/// Core nutrient register (spec 4.3). Extend by adding cases; order defines display order.
public enum NutrientKey: String, Codable, Sendable, CaseIterable, Identifiable {
    case energyKcal = "energy_kcal"
    case proteinG = "protein_g"
    case carbsG = "carbs_g"
    case fatG = "fat_g"
    case fiberG = "fiber_g"
    case sugarsG = "sugars_g"
    case saturatedFatG = "saturated_fat_g"
    case saltG = "salt_g"
    case calciumMg = "calcium_mg"
    case magnesiumMg = "magnesium_mg"
    case ironMg = "iron_mg"
    case potassiumMg = "potassium_mg"
    case zincMg = "zinc_mg"
    case vitaminCMg = "vitamin_c_mg"
    case vitaminB12Ug = "vitamin_b12_ug"
    case vitaminDUg = "vitamin_d_ug"

    public var id: String { rawValue }

    public static let required: [NutrientKey] = [.energyKcal, .proteinG, .carbsG, .fatG]

    public var title: String {
        switch self {
        case .energyKcal: return "Energie"
        case .proteinG: return "Protein"
        case .carbsG: return "Kohlenhydrate"
        case .fatG: return "Fett"
        case .fiberG: return "Ballaststoffe"
        case .sugarsG: return "Zucker"
        case .saturatedFatG: return "Gesättigte Fettsäuren"
        case .saltG: return "Salz"
        case .calciumMg: return "Calcium"
        case .magnesiumMg: return "Magnesium"
        case .ironMg: return "Eisen"
        case .potassiumMg: return "Kalium"
        case .zincMg: return "Zink"
        case .vitaminCMg: return "Vitamin C"
        case .vitaminB12Ug: return "Vitamin B12"
        case .vitaminDUg: return "Vitamin D"
        }
    }

    public var unit: NutrientUnit {
        switch self {
        case .energyKcal: return .kcal
        case .proteinG, .carbsG, .fatG, .fiberG, .sugarsG, .saturatedFatG, .saltG: return .g
        case .calciumMg, .magnesiumMg, .ironMg, .potassiumMg, .zincMg, .vitaminCMg: return .mg
        case .vitaminB12Ug, .vitaminDUg: return .ug
        }
    }

    public var group: NutrientGroup {
        switch self {
        case .energyKcal: return .energy
        case .proteinG, .carbsG, .fatG: return .macros
        case .fiberG, .sugarsG, .saturatedFatG, .saltG: return .fiber
        case .vitaminCMg, .vitaminB12Ug, .vitaminDUg: return .vitamins
        case .calciumMg, .magnesiumMg, .ironMg, .potassiumMg, .zincMg: return .minerals
        }
    }

    /// Upper plausibility bound per 100 g / 100 ml.
    public var plausibleMaxPer100: Decimal {
        switch unit {
        case .kcal: return 900
        case .g: return 100
        case .mg: return 100_000
        case .ug: return 100_000
        }
    }
}

public enum BasisUnit: String, Codable, Sendable { case g, ml }

public enum QuantityUnit: String, Codable, Sendable, CaseIterable {
    case g, ml, piece, tsp, tbsp, portion

    public var label: String {
        switch self {
        case .g: return "g"
        case .ml: return "ml"
        case .piece: return "Stück"
        case .tsp: return "TL"
        case .tbsp: return "EL"
        case .portion: return "Portion"
        }
    }
}

public enum Preparation: String, Codable, Sendable, CaseIterable {
    case raw, cooked, dry, fried, unknown

    public var label: String {
        switch self {
        case .raw: return "roh"
        case .cooked: return "gekocht"
        case .dry: return "trocken"
        case .fried: return "gebraten"
        case .unknown: return "Zubereitung offen"
        }
    }
}

public enum QuantityOrigin: String, Codable, Sendable {
    case stated, estimated, unknown, manual
}

public struct Portion: Codable, Hashable, Sendable {
    public var label: String
    public var unit: QuantityUnit
    public var count: Decimal
    public var equivalentAmount: Decimal
    public var equivalentUnit: BasisUnit
    public var source: String

    public init(label: String, unit: QuantityUnit, count: Decimal = 1, equivalentAmount: Decimal, equivalentUnit: BasisUnit, source: String) {
        self.label = label; self.unit = unit; self.count = count
        self.equivalentAmount = equivalentAmount; self.equivalentUnit = equivalentUnit; self.source = source
    }
}

/// Immutable, versioned catalog entry. Missing nutrient = key absent (unknown); measured zero = 0.
public struct FoodVersion: Codable, Hashable, Sendable, Identifiable {
    public var source: String
    public var externalId: String
    public var version: String
    public var name: String
    public var brand: String?
    public var barcode: String?
    public var preparation: Preparation
    public var basisAmount: Decimal
    public var basisUnit: BasisUnit
    public var aliases: [String]
    public var portions: [Portion]
    public var nutrients: [String: Decimal]
    public var attribution: String
    public var category: String?

    public var id: String { "\(source):\(externalId)@\(version)" }
    public var stableSourceId: String { "\(source):\(externalId)" }

    public init(source: String, externalId: String, version: String = "1", name: String, brand: String? = nil,
                barcode: String? = nil, preparation: Preparation = .unknown, basisAmount: Decimal = 100,
                basisUnit: BasisUnit = .g, aliases: [String] = [], portions: [Portion] = [],
                nutrients: [NutrientKey: Decimal], attribution: String, category: String? = nil) {
        self.source = source; self.externalId = externalId; self.version = version; self.name = name
        self.brand = brand; self.barcode = barcode; self.preparation = preparation
        self.basisAmount = basisAmount; self.basisUnit = basisUnit; self.aliases = aliases
        self.portions = portions
        self.nutrients = Dictionary(uniqueKeysWithValues: nutrients.map { ($0.key.rawValue, $0.value) })
        self.attribution = attribution; self.category = category
    }

    public func value(_ key: NutrientKey) -> Decimal? { nutrients[key.rawValue] }
}

public extension Decimal {
    /// Converts via the shortest decimal representation to avoid binary artefacts (0.1 → 0.1).
    init(exactly double: Double) {
        self = Decimal(string: "\(double)", locale: Locale(identifier: "en_US_POSIX")) ?? Decimal(double)
    }

    func rounded(scale: Int) -> Decimal {
        var input = self
        var result = Decimal()
        NSDecimalRound(&result, &input, scale, .plain)
        return result
    }

    var doubleValue: Double { NSDecimalNumber(decimal: self).doubleValue }
}
