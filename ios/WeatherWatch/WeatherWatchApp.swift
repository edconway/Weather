import SwiftUI
import WeatherCore
import WidgetKit

@main
struct WeatherWatchApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var store = WatchStore()
    @State private var session: WatchSessionManager?
    @State private var wasInBackground = false

    var body: some Scene {
        WindowGroup {
            WatchRootView(store: store)
                .task {
                    // The session must be live before boot so a context that is
                    // already waiting can supply a location.
                    startSession()
                    await store.boot()
                    WatchBackgroundRefresh.schedule()
                }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { wasInBackground = true }
            // Boot already refreshes a cold open. Raising the watch again
            // does not re-run that task, so the suspended screen would stay.
            // The scene passes through `.inactive` on the way, so the previous
            // phase is never `.background` here.
            guard phase == .active, wasInBackground else { return }
            wasInBackground = false
            Task { await store.refresh() }
        }
        // §7.4 — refresh the forecast, reload complications, then queue the next.
        // PLAN DEVIATION §7.4: the watchOS `.appRefresh` task carries the
        // scheduler's `userInfo` string, so the action takes `String?`, not `Void`.
        .backgroundTask(.appRefresh) { (_: String?) in
            await WatchBackgroundRefresh.run()
        }
    }

    private func startSession() {
        guard session == nil else { return }
        let store = self.store
        let manager = WatchSessionManager { payload in
            Task { @MainActor in
                await store.applySyncedPayload(payload)
            }
        }
        manager.activate()
        session = manager
    }
}

/// §9 — vertical paging across the three pages.
struct WatchRootView: View {
    let store: WatchStore

    var body: some View {
        // The launch argument shows the rain page even before a forecast
        // loads, so a simulator can open the raining case on its own.
        if WatchRainPreview.isEnabled, store.phase != .loaded {
            TabView {
                RainNowPage(
                    rain: WatchRainPreview.sample(now: Date()),
                    formatter: store.formatter,
                    timeZone: .current)
            }
            .tabViewStyle(.verticalPage)
        } else {
            loadedBody
        }
    }

    @ViewBuilder
    private var loadedBody: some View {
        switch store.phase {
        case .loading:
            ProgressView()
        case .needsLocation:
            emptyState
        case .failed(let message):
            VStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text(message)
                    .font(.caption2)
                    .multilineTextAlignment(.center)
                Button("Retry") { Task { await store.refresh() } }
                    .font(.caption2)
            }
            .padding()
        case .loaded:
            TabView {
                if let rain = store.currentRain {
                    RainNowPage(
                        rain: rain,
                        formatter: store.formatter,
                        timeZone: store.locationTimeZone)
                }
                NowPage(store: store)
                HourlyPage(store: store)
                DailyPage(store: store)
            }
            .tabViewStyle(.verticalPage)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "location.slash")
                .font(.title3)
                .foregroundStyle(.secondary)
            Text("Open the iPhone app to set a location")
                .font(.caption2)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
        }
        .padding()
    }
}
