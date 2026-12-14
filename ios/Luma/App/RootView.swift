import SwiftUI
import SwiftData

struct RootView: View {
    enum Tab { case today, recap }
    @Environment(AppModel.self) private var app
    @Query private var profiles: [ProfileRecord]
    @State private var tab: Tab = .today

    var body: some View {
        @Bindable var app = app
        Group {
            if profiles.first?.onboardingDone == true {
                main
            } else {
                OnboardingView()
            }
        }
        .sheet(isPresented: $app.isCapturing) {
            CaptureFlow(start: app.captureStart)
                .environment(app)
                .interactiveDismissDisabled()
        }
    }

    private var main: some View {
        ZStack {
            switch tab {
            case .today: NavigationStack { TodayView() }
            case .recap: NavigationStack { RecapView() }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
    }

    private var bottomBar: some View {
        HStack(alignment: .center) {
            tabButton("Heute", symbol: "sun.max", tab: .today)
            Button { app.startCapture() } label: {
                Label("Eintragen", systemImage: "plus")
                    .font(.headline)
                    .padding(.horizontal, 22).frame(height: 50)
                    .foregroundStyle(Theme.onForest)
                    .background(Theme.forest, in: Capsule())
            }
            .simultaneousGesture(LongPressGesture(minimumDuration: 0.5).onEnded { _ in app.startCapture(.speech) })
            .accessibilityHint("Gedrückt halten, um direkt zu sprechen")
            .accessibilityIdentifier("captureButton")
            tabButton("Rückblick", symbol: "chart.bar", tab: .recap)
        }
        .padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 6)
        .background(.bar)
    }

    private func tabButton(_ title: String, symbol: String, tab target: Tab) -> some View {
        Button { tab = target } label: {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.title3)
                Text(title).font(.caption2.weight(.medium))
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .foregroundStyle(tab == target ? Theme.forest : Theme.inkSecondary)
        }
        .accessibilityAddTraits(tab == target ? .isSelected : [])
        .accessibilityIdentifier("tab-\(title)")
    }
}
