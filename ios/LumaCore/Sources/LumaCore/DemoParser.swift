import Foundation

/// Deterministic, offline phrase interpreter used ONLY in demo mode ("Demo · Beispieldaten").
/// Live mode uses the gateway (GPT-6 Luna). Understands simple German meal sentences and corrections.
public struct DemoPhraseParser: Sendable {
    public var matcher: FoodMatcher

    public init(matcher: FoodMatcher) { self.matcher = matcher }

    static let numberWords: [String: Decimal] = [
        "ein": 1, "eine": 1, "einen": 1, "einem": 1, "einer": 1, "zwei": 2, "drei": 3, "vier": 4, "fünf": 5,
        "sechs": 6, "halbe": 0.5, "halben": 0.5, "halb": 0.5, "viertel": 0.25
    ]
    static let units: [String: QuantityUnit] = [
        "g": .g, "gramm": .g, "gr": .g, "ml": .ml, "milliliter": .ml, "scheibe": .piece, "scheiben": .piece,
        "stück": .piece, "el": .tbsp, "esslöffel": .tbsp, "tl": .tsp, "teelöffel": .tsp,
        "tasse": .portion, "tassen": .portion, "glas": .portion, "portion": .portion, "portionen": .portion, "handvoll": .portion
    ]
    static let preparations: [String: Preparation] = ["gekocht": .cooked, "gekochte": .cooked, "gekochten": .cooked, "roh": .raw, "rohe": .raw, "gebraten": .fried, "gebratene": .fried, "trocken": .dry]
    static let additionMarkers: Set<String> = ["zusätzlich", "noch", "außerdem", "dazu", "plus"]
    static let removalMarkers: Set<String> = ["ohne", "keine", "kein", "keinen"]
    static let filler: Set<String> = [
        "ich", "hatte", "habe", "hab", "heute", "morgen", "morgens", "mittag", "mittags", "abend", "abends", "zum", "frühstück",
        "mittagessen", "abendessen", "es", "war", "waren", "doch", "nur", "auf", "ändern", "ändere", "die", "der", "das", "den",
        "dem", "mit", "gegessen", "getrunken", "bitte", "statt", "von", "etwa", "ca", "circa", "so", "also", "eigentlich", "sondern"
    ]

    struct Segment { var quantity: Decimal?; var unit: QuantityUnit?; var preparation: Preparation; var words: [String]; var isAddition: Bool; var isRemoval: Bool; var relative: Bool }

    func segments(_ text: String) -> [Segment] {
        var cleaned = text.lowercased()
        for mark in [".", "!", "?", ";", "„", "“", "\"", ":"] { cleaned = cleaned.replacingOccurrences(of: mark, with: " , ") }
        cleaned = cleaned.replacingOccurrences(of: ",", with: " , ")
        let tokens = cleaned.split(whereSeparator: \.isWhitespace).map(String.init)
        var result: [Segment] = []
        var current: [String] = []
        func flush() {
            if !current.isEmpty, let segment = parseSegment(current) { result.append(segment) }
            current = []
        }
        for token in tokens {
            if token == "," || token == "und" || token == "sowie" { flush(); continue }
            if Self.additionMarkers.contains(token) && !current.isEmpty && current.contains(where: { !Self.filler.contains($0) }) { flush() }
            current.append(token)
        }
        flush()
        return result
    }

    func parseSegment(_ tokens: [String]) -> Segment? {
        var segment = Segment(quantity: nil, unit: nil, preparation: .unknown, words: [], isAddition: false, isRemoval: false, relative: false)
        var index = 0
        while index < tokens.count {
            let token = tokens[index]
            if Self.additionMarkers.contains(token) { segment.isAddition = true }
            else if Self.removalMarkers.contains(token) { segment.isRemoval = true }
            else if let number = LumaFormat.parseDecimal(token), number > 0, segment.quantity == nil || segment.quantity == 1 {
                segment.quantity = number
            } else if let word = Self.numberWords[token] {
                if word == 0.5 { segment.relative = segment.quantity == nil || segment.quantity == 1; segment.quantity = (segment.quantity ?? 1) * word }
                else if segment.quantity == nil { segment.quantity = word }
            } else if let unit = Self.units[token], segment.unit == nil, segment.quantity != nil || index + 1 < tokens.count {
                segment.unit = unit
            } else if let prep = Self.preparations[token] {
                segment.preparation = prep
            } else if !Self.filler.contains(token), token.contains(where: \.isLetter) {
                segment.words.append(token)
            }
            index += 1
        }
        return segment.words.isEmpty ? nil : segment
    }

    private func food(for words: [String]) -> FoodVersion? {
        let phrase = words.joined(separator: " ")
        return matcher.search(phrase, limit: 1).first ?? words.lazy.compactMap { matcher.search($0, limit: 1).first }.first
    }

    /// Returns the complete proposed item list (same semantics as the gateway response).
    public func interpret(_ text: String, current: [AnalysisItem], newId: () -> String) -> (title: String?, items: [AnalysisItem], question: String?) {
        var items = current
        let parsed = segments(text)
        if parsed.isEmpty { return (nil, items, current.isEmpty ? "Ich habe keine Lebensmittel erkannt. Beschreibe das Essen kurz." : nil) }
        for segment in parsed {
            let match = food(for: segment.words)
            let query = match?.name ?? segment.words.joined(separator: " ").capitalized
            let existingIndex = items.firstIndex { item in
                if let match, let other = matcher.search(item.query, limit: 1).first { return other.stableSourceId == match.stableSourceId }
                return FoodMatcher.normalize(item.query) == FoodMatcher.normalize(query)
            }
            if segment.isRemoval, let existingIndex { items.remove(at: existingIndex); continue }
            var unit = segment.unit
            if unit == nil, segment.quantity != nil, let match {
                unit = match.portions.first?.unit ?? (segment.quantity! >= 10 ? QuantityUnit(rawValue: match.basisUnit.rawValue) : .piece)
            }
            let preparation = segment.preparation != .unknown ? segment.preparation : (match?.preparation ?? .unknown)
            if let existingIndex, !segment.isAddition || current.isEmpty {
                var item = items[existingIndex]
                if segment.relative, segment.unit == nil, let quantity = item.quantity, let factor = segment.quantity {
                    item.quantity = quantity * factor
                } else {
                    item.quantity = segment.quantity ?? item.quantity
                    item.unit = unit ?? item.unit
                }
                if segment.preparation != .unknown { item.preparation = segment.preparation }
                item.origin = .stated
                item.needsReview = item.quantity == nil
                items[existingIndex] = item
            } else {
                items.append(AnalysisItem(id: newId(), query: query, quantity: segment.quantity, unit: segment.quantity == nil ? nil : unit,
                                          preparation: preparation, origin: segment.quantity == nil ? .unknown : .stated,
                                          needsReview: segment.quantity == nil || match == nil))
            }
        }
        let title = current.isEmpty ? items.prefix(2).map(\.query).joined(separator: " mit ") : nil
        return (title, items, nil)
    }
}
