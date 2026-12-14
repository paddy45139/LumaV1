import Foundation
import LumaCore

enum AnalysisFailure: Error, Equatable {
    case notConfigured, offline, timeout, demoPhotoOnly, invalidResponse, cancelled
    case server(code: String, message: String, retryable: Bool)

    var message: String {
        switch self {
        case .notConfigured: return "Die Analyse ist nicht eingerichtet. Du kannst manuell weitermachen."
        case .offline: return "Keine Verbindung. Du kannst manuell weitermachen."
        case .timeout: return "Die Analyse hat zu lange gedauert."
        case .demoPhotoOnly: return "In der Demo kann nur das Beispielbild analysiert werden."
        case .invalidResponse: return "Die Antwort war unvollständig. Bitte prüfe die Zutaten manuell."
        case .cancelled: return "Abgebrochen."
        case .server(_, let message, _): return message
        }
    }

    var retryable: Bool {
        switch self {
        case .offline, .timeout: return true
        case .server(_, _, let retryable): return retryable
        default: return false
        }
    }
}

/// Port to the language/vision analysis. Implementations never return nutrient values.
protocol AnalysisClient: Sendable {
    func parse(requestId: UUID, revision: Int, text: String, items: [AnalysisItem]) async throws -> AnalysisResult
    func photo(requestId: UUID, revision: Int, jpeg: Data, hint: String?) async throws -> AnalysisResult
    func barcode(_ code: String) async throws -> FoodVersion?
}

struct GatewayConfig {
    var baseURL: URL?
    var token: () -> String?

    static func fromBundle(_ bundle: Bundle = .main) -> GatewayConfig {
        let raw = bundle.object(forInfoDictionaryKey: "LumaGatewayURL") as? String ?? ""
        return GatewayConfig(baseURL: raw.isEmpty ? nil : URL(string: raw), token: { Keychain.read(Keychain.betaToken) })
    }
}

/// Live client for the FastAPI gateway. One request per user action, no automatic retry.
struct GatewayClient: AnalysisClient {
    let config: GatewayConfig
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }()

    private struct ParseBody: Encodable {
        let requestId: UUID; let revision: Int; let locale = "de-DE"; let text: String; let items: [Item]
    }
    private struct Item: Codable {
        let id: String; let query: String; let quantity: Decimal?; let unit: String?; let preparation: String; let origin: String; let needsReview: Bool
        init(_ item: AnalysisItem) {
            id = item.id; query = item.query; quantity = item.quantity; unit = item.unit?.rawValue
            preparation = item.preparation.rawValue; origin = item.origin.rawValue; needsReview = item.needsReview
        }
        var analysisItem: AnalysisItem? {
            AnalysisItem(id: id, query: query, quantity: quantity, unit: unit.flatMap(QuantityUnit.init(rawValue:)),
                         preparation: Preparation(rawValue: preparation) ?? .unknown, origin: QuantityOrigin(rawValue: origin) ?? .unknown, needsReview: needsReview)
        }
    }
    private struct DraftBody: Decodable { let requestId: UUID; let revision: Int; let title: String; let items: [Item]; let question: String? }
    private struct ErrorBody: Decodable { let code: String; let message: String; let retryable: Bool }
    private struct BarcodeBody: Decodable { let food: FoodVersion }

    private func request(_ path: String, consent: String?, timeout: TimeInterval) throws -> URLRequest {
        guard let base = config.baseURL, let token = config.token(), !token.isEmpty else { throw AnalysisFailure.notConfigured }
        var request = URLRequest(url: base.appending(path: path), timeoutInterval: timeout)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let consent { request.setValue(consent, forHTTPHeaderField: "X-Luma-Consent") }
        return request
    }

    private func send(_ request: URLRequest) async throws -> Data {
        do {
            let (data, response) = try await Self.session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw AnalysisFailure.invalidResponse }
            guard (200..<300).contains(http.statusCode) else {
                if let error = try? JSONDecoder().decode(ErrorBody.self, from: data) {
                    throw AnalysisFailure.server(code: error.code, message: error.message, retryable: error.retryable)
                }
                throw AnalysisFailure.server(code: "http_\(http.statusCode)", message: "Die Analyse ist gerade nicht verfügbar.", retryable: http.statusCode >= 500)
            }
            return data
        } catch let error as URLError {
            switch error.code {
            case .timedOut: throw AnalysisFailure.timeout
            case .cancelled: throw CancellationError()
            default: throw AnalysisFailure.offline
            }
        }
    }

    private func decodeDraft(_ data: Data) throws -> AnalysisResult {
        guard let body = try? JSONDecoder().decode(DraftBody.self, from: data) else { throw AnalysisFailure.invalidResponse }
        return AnalysisResult(requestId: body.requestId, revision: body.revision, title: body.title, items: body.items.compactMap(\.analysisItem), question: body.question)
    }

    func parse(requestId: UUID, revision: Int, text: String, items: [AnalysisItem]) async throws -> AnalysisResult {
        var request = try request("v1/parse", consent: "text-v1", timeout: 15)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(ParseBody(requestId: requestId, revision: revision, text: text, items: items.map(Item.init)))
        return try decodeDraft(try await send(request))
    }

    func photo(requestId: UUID, revision: Int, jpeg: Data, hint: String?) async throws -> AnalysisResult {
        var request = try request("v1/photo", consent: "photo-v1", timeout: 30)
        request.httpMethod = "POST"
        let boundary = "luma-\(UUID().uuidString)"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        var body = Data()
        func field(_ name: String, _ value: String) {
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8))
        }
        field("requestId", requestId.uuidString)
        field("revision", String(revision))
        field("locale", "de-DE")
        if let hint, !hint.isEmpty { field("hint", hint) }
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"image\"; filename=\"meal.jpg\"\r\nContent-Type: image/jpeg\r\n\r\n".utf8))
        body.append(jpeg)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        request.httpBody = body
        return try decodeDraft(try await send(request))
    }

    func barcode(_ code: String) async throws -> FoodVersion? {
        let request = try request("v1/barcodes/\(code)", consent: nil, timeout: 10)
        do {
            let data = try await send(request)
            return (try? JSONDecoder().decode(BarcodeBody.self, from: data))?.food
        } catch AnalysisFailure.server(let code, _, _) where code == "barcode_unknown" {
            return nil
        }
    }
}

/// Demo mode ("Demo · Beispieldaten"): deterministic, offline, no network, no credentials.
/// Photos: only the bundled sample image is "analysed"; arbitrary photos are refused.
struct DemoAnalysisClient: AnalysisClient {
    let parser: DemoPhraseParser
    let sampleImage: Data?
    let catalogFoods: [FoodVersion]

    func parse(requestId: UUID, revision: Int, text: String, items: [AnalysisItem]) async throws -> AnalysisResult {
        try await Task.sleep(for: .milliseconds(450))
        var counter = items.count
        let result = parser.interpret(text, current: items, newId: { counter += 1; return "demo-\(counter)-\(UUID().uuidString.prefix(6))" })
        return AnalysisResult(requestId: requestId, revision: revision, title: result.title, items: result.items, question: result.question)
    }

    func photo(requestId: UUID, revision: Int, jpeg: Data, hint: String?) async throws -> AnalysisResult {
        try await Task.sleep(for: .milliseconds(900))
        guard let sampleImage, jpeg == sampleImage else { throw AnalysisFailure.demoPhotoOnly }
        let items = [
            AnalysisItem(id: "p1", query: "Lachs", quantity: 120, unit: .g, preparation: .cooked, origin: .estimated, needsReview: false),
            AnalysisItem(id: "p2", query: "Reis", quantity: 150, unit: .g, preparation: .cooked, origin: .estimated, needsReview: false),
            AnalysisItem(id: "p3", query: "Avocado", quantity: 100, unit: .g, preparation: .raw, origin: .estimated, needsReview: false),
            AnalysisItem(id: "p4", query: "Erbsen", quantity: 50, unit: .g, preparation: .cooked, origin: .estimated, needsReview: true)
        ]
        return AnalysisResult(requestId: requestId, revision: revision, title: "Lachs-Bowl", items: items, question: "Waren das Edamame oder Erbsen?")
    }

    func barcode(_ code: String) async throws -> FoodVersion? {
        catalogFoods.first { $0.barcode == code }
    }
}
