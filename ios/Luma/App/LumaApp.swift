import SwiftUI
import SwiftData

@main
struct LumaApp: App {
    private let container: ModelContainer
    @State private var model: AppModel

    init() {
        let arguments = ProcessInfo.processInfo.arguments
        let mode = AppModel.resolveMode(arguments: arguments)
        let uiTesting = arguments.contains("-uiTesting")
        let container: ModelContainer
        do {
            container = try LumaStore.container(demo: mode == .demo, inMemory: uiTesting)
            UserDefaults.standard.set(false, forKey: "luma.storeFailed")
        } catch {
            // Never silently drop user data: fall back to memory and tell the user via the banner below.
            container = try! LumaStore.container(demo: true, inMemory: true)
            UserDefaults.standard.set(true, forKey: "luma.storeFailed")
        }
        self.container = container
        _model = State(initialValue: AppModel(mode: mode, context: container.mainContext))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .modelContainer(container)
                .tint(Theme.forest)
        }
    }
}
