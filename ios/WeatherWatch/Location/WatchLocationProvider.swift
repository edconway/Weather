import CoreLocation
import Foundation

/// The watch's own CoreLocation fix (§9.1).
///
/// watchOS transparently falls back to the paired phone's fix when the watch
/// itself cannot get one, so there is nothing extra to do for that case.
/// Returns `nil` rather than throwing — the watch always has a fallback chain.
final class WatchLocationProvider: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    /// Returning to the app can ask again while the first request is waiting.
    private var waiters: [CheckedContinuation<CLLocation?, Never>] = []
    private var timeoutTask: Task<Void, Never>?

    static let timeout: Duration = .seconds(10)
    /// How long an unanswered permission prompt can hold the loading screen.
    static let permissionTimeout: Duration = .seconds(60)

    private var isAuthorized: Bool {
        manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways
    }

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    func currentLocation() async -> CLLocation? {
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
        // Undecided is not a refusal: the prompt has only just gone up.
        guard isAuthorized || manager.authorizationStatus == .notDetermined else { return nil }

        if isAuthorized, let cached = manager.location,
           Date().timeIntervalSince(cached.timestamp) <= 15 * 60 {
            return cached
        }

        return await withCheckedContinuation { continuation in
            waiters.append(continuation)
            guard waiters.count == 1 else { return }
            if isAuthorized {
                requestFix()
            } else {
                startTimeout(Self.permissionTimeout)
            }
        }
    }

    private func requestFix() {
        manager.requestLocation()
        startTimeout(Self.timeout)
    }

    private func startTimeout(_ duration: Duration) {
        timeoutTask?.cancel()
        timeoutTask = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            self?.finish(nil)
        }
    }

    private func finish(_ location: CLLocation?) {
        timeoutTask?.cancel()
        timeoutTask = nil
        let waiting = waiters
        waiters.removeAll()
        waiting.forEach { $0.resume(returning: location) }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        // The answer to the prompt.
        guard !waiters.isEmpty else { return }
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways: requestFix()
        case .denied, .restricted: finish(nil)
        default: break
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        finish(locations.last)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        finish(nil)
    }
}
