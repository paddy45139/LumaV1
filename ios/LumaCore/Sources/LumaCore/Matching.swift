import Foundation

public enum MatchOutcome: Equatable, Sendable {
    case unique(FoodVersion)
    case ambiguous([FoodVersion])
    case none
}

public struct FoodMatcher: Sendable {
    public var foods: [FoodVersion]
    public var favorites: Set<String>

    public static let synonyms: [String: [String]] = [
        "karotte": ["mohre", "mohren", "karotten"],
        "mohre": ["karotte"],
        "sahne": ["rahm"],
        "kartoffel": ["erdapfel"],
        "tomate": ["paradeiser"],
        "quark": ["topfen"]
    ]

    public init(foods: [FoodVersion], favorites: Set<String> = []) {
        self.foods = foods; self.favorites = favorites
    }

    public static func normalize(_ text: String) -> String {
        text.replacingOccurrences(of: "ß", with: "ss")
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "de_DE"))
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private func terms(for food: FoodVersion) -> [String] {
        ([food.name] + food.aliases + [food.brand].compactMap { $0 }).map(Self.normalize)
    }

    private func expanded(_ query: String) -> [String] {
        let normalized = Self.normalize(query)
        return [normalized] + (Self.synonyms[normalized] ?? [])
    }

    /// Ranking: exact barcode, exact name, favorite, prefix, similar.
    public func search(_ query: String, limit: Int = 30) -> [FoodVersion] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return [] }
        let queries = expanded(trimmed)
        var scored: [(FoodVersion, Int)] = []
        for food in foods {
            let names = terms(for: food)
            var score: Int?
            if let code = food.barcode, code == trimmed { score = 0 }
            else if names.contains(where: { queries.contains($0) }) { score = 1 }
            else if favorites.contains(food.stableSourceId), names.contains(where: { n in queries.contains { n.contains($0) } }) { score = 2 }
            else if names.contains(where: { n in queries.contains { n.hasPrefix($0) || n.split(separator: " ").contains { $0.hasPrefix(queries[0]) } } }) { score = 3 }
            else if names.contains(where: { n in queries.contains { n.contains($0) } }) { score = 4 }
            if let score { scored.append((food, score)) }
        }
        return scored.sorted { $0.1 != $1.1 ? $0.1 < $1.1 : $0.0.name.localizedCompare($1.0.name) == .orderedAscending }
            .prefix(limit).map(\.0)
    }

    /// Preselects only a unique, state-compatible match. Raw vs. cooked is never resolved silently.
    public func autoMatch(query: String, preparation: Preparation) -> MatchOutcome {
        let candidates = search(query, limit: 10)
        guard !candidates.isEmpty else { return .none }
        let queries = expanded(query)
        let exact = candidates.filter { terms(for: $0).contains(where: { queries.contains($0) }) }
        let pool = exact.isEmpty ? candidates : exact
        let compatible: [FoodVersion]
        if preparation == .unknown {
            compatible = pool
        } else {
            compatible = pool.filter { $0.preparation == preparation || $0.preparation == .unknown }
        }
        let states = Set(compatible.map(\.preparation))
        if exact.count >= 1, compatible.count == 1 { return .unique(compatible[0]) }
        if compatible.count > 1, states.count == 1, exact.count == 1 { return .unique(compatible[0]) }
        let alternatives = Array((compatible.isEmpty ? pool : compatible).prefix(3))
        return alternatives.isEmpty ? .none : .ambiguous(alternatives)
    }
}

public enum Barcode {
    /// Validates EAN-8, UPC-A and EAN-13 check digits. Codes stay strings (leading zeros preserved).
    public static func isValid(_ code: String) -> Bool {
        guard [8, 12, 13].contains(code.count), code.allSatisfy(\.isASCII), code.allSatisfy(\.isNumber) else { return false }
        let digits = code.compactMap { $0.wholeNumberValue }
        let body = digits.dropLast()
        var sum = 0
        for (index, digit) in body.reversed().enumerated() {
            sum += digit * (index % 2 == 0 ? 3 : 1)
        }
        return (10 - sum % 10) % 10 == digits.last
    }
}
