import Foundation
import Observation
import SwiftData
import LumaCore

enum AppMode: String { case demo, live }

enum CaptureRoute: Hashable {
    case speech, photo, barcode, search, templates, text(String)
}

/// Composition root: all adapters are injected here (demo vs live), views never construct clients.
@Observable @MainActor
final class AppModel {
    let mode: AppMode
    let catalog: Catalog
    let analysis: AnalysisClient
    let store: MealStore
    let sampleImage: Data?
    var timeZone: TimeZone { .current }
    var now: Date { Date() }
    var today: LocalDay { LocalDay(date: now, timeZone: timeZone) }

    var selectedDay: LocalDay
    var isCapturing = false
    var captureStart: CaptureRoute?
    var dataVersion = 0

    init(mode: AppMode, context: ModelContext, bundle: Bundle = .main) {
        self.mode = mode
        let catalog = Catalog(bundle: bundle)
        self.catalog = catalog
        store = MealStore(context: context)
        sampleImage = bundle.url(forResource: "DemoMeal", withExtension: "jpg").flatMap { try? Data(contentsOf: $0) }
        switch mode {
        case .demo:
            analysis = DemoAnalysisClient(parser: DemoPhraseParser(matcher: catalog.matcher), sampleImage: sampleImage, catalogFoods: catalog.foods)
        case .live:
            analysis = GatewayClient(config: .fromBundle(bundle))
        }
        selectedDay = LocalDay(date: Date(), timeZone: .current)
        reloadCustomFoods()
    }

    func reloadCustomFoods() {
        let records = (try? store.context.fetch(FetchDescriptor<CustomFoodRecord>())) ?? []
        catalog.setCustom(records.compactMap(\.food))
    }

    func startCapture(_ route: CaptureRoute? = nil) {
        captureStart = route
        isCapturing = true
    }

    func changed() { dataVersion += 1 }

    static func resolveMode(_ bundle: Bundle = .main, arguments: [String] = ProcessInfo.processInfo.arguments) -> AppMode {
        if arguments.contains("-demo") { return .demo }
        return AppMode(rawValue: bundle.object(forInfoDictionaryKey: "LumaMode") as? String ?? "") ?? .demo
    }
}
