import Foundation

/// Decodes nutrient maps through Double's shortest representation so values like 13.8 stay exact as Decimal.
enum DecimalMapCoding {
    static func decode<K: CodingKey>(_ container: KeyedDecodingContainer<K>, _ key: K) throws -> [String: Decimal] {
        let raw = try container.decodeIfPresent([String: Double?].self, forKey: key) ?? [:]
        var result: [String: Decimal] = [:]
        for (name, value) in raw { if let value { result[name] = Decimal(exactly: value) } }
        return result
    }

    static func decimal<K: CodingKey>(_ container: KeyedDecodingContainer<K>, _ key: K) throws -> Decimal {
        Decimal(exactly: try container.decode(Double.self, forKey: key))
    }
}

extension FoodVersion {
    enum CodingKeys: String, CodingKey {
        case source, externalId, version, name, brand, barcode, preparation, basisAmount, basisUnit, aliases, portions, nutrients, attribution, category
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        source = try c.decode(String.self, forKey: .source)
        externalId = try c.decode(String.self, forKey: .externalId)
        version = try c.decodeIfPresent(String.self, forKey: .version) ?? "1"
        name = try c.decode(String.self, forKey: .name)
        brand = try c.decodeIfPresent(String.self, forKey: .brand)
        barcode = try c.decodeIfPresent(String.self, forKey: .barcode)
        preparation = try c.decodeIfPresent(Preparation.self, forKey: .preparation) ?? .unknown
        basisAmount = try DecimalMapCoding.decimal(c, .basisAmount)
        basisUnit = try c.decode(BasisUnit.self, forKey: .basisUnit)
        aliases = try c.decodeIfPresent([String].self, forKey: .aliases) ?? []
        portions = try c.decodeIfPresent([Portion].self, forKey: .portions) ?? []
        nutrients = try DecimalMapCoding.decode(c, .nutrients)
        attribution = try c.decode(String.self, forKey: .attribution)
        category = try c.decodeIfPresent(String.self, forKey: .category)
    }
}

extension NutrientSnapshot {
    enum CodingKeys: String, CodingKey {
        case foodRef, sourceId, attribution, basisAmount, basisUnit, basisValues, contributions
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        foodRef = try c.decode(String.self, forKey: .foodRef)
        sourceId = try c.decode(String.self, forKey: .sourceId)
        attribution = try c.decode(String.self, forKey: .attribution)
        basisAmount = try DecimalMapCoding.decimal(c, .basisAmount)
        basisUnit = try c.decode(BasisUnit.self, forKey: .basisUnit)
        basisValues = try DecimalMapCoding.decode(c, .basisValues)
        contributions = try DecimalMapCoding.decode(c, .contributions)
    }
}

/// Bundled catalog file (versioned, with source manifest).
public struct CatalogFile: Codable, Sendable {
    public var schemaVersion: Int
    public var source: String
    public var version: String
    public var license: String
    public var isDemo: Bool
    public var foods: [FoodVersion]

    public init(schemaVersion: Int, source: String, version: String, license: String, isDemo: Bool, foods: [FoodVersion]) {
        self.schemaVersion = schemaVersion; self.source = source; self.version = version
        self.license = license; self.isDemo = isDemo; self.foods = foods
    }

    public static func load(from data: Data) throws -> CatalogFile {
        let file = try JSONDecoder().decode(CatalogFile.self, from: data)
        for food in file.foods { try FoodValidator.validate(food) }
        return file
    }
}
