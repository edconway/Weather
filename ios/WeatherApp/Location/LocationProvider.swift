import CoreLocation
import Foundation
import WeatherCore

/// One-shot when-in-use location fix (§8.1 step 2).
///
/// Mirrors the web app's `getPos`: a 15 s timeout, and a cached fix up to 5
/// minutes old is good enough (the browser's `maximumAge: 300000`).
final class LocationProvider: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    /// Several callers can wait on one fix: the app can come back to the front
    /// while the first launch is still waiting for permission.
    private var waiters: [CheckedContinuation<CLLocation, Error>] = []
    private var timeoutTask: Task<Void, Never>?

    static let maximumCachedFixAge: TimeInterval = 5 * 60
    static let timeout: Duration = .seconds(15)
    /// How long an unanswered permission prompt can hold the loading screen.
    static let permissionTimeout: Duration = .seconds(60)

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    var authorizationStatus: CLAuthorizationStatus { manager.authorizationStatus }

    var isDenied: Bool {
        manager.authorizationStatus == .denied || manager.authorizationStatus == .restricted
    }

    var isAuthorized: Bool {
        manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways
    }

    /// Requests authorization if needed, then resolves one fix.
    func currentLocation() async throws -> CLLocation {
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
        if isDenied { throw WeatherErrorBridge.denied }

        // A recent cached fix avoids spinning up the radio at all.
        if let cached = manager.location,
           Date().timeIntervalSince(cached.timestamp) <= Self.maximumCachedFixAge {
            return cached
        }

        return try await withCheckedThrowingContinuation { continuation in
            waiters.append(continuation)
            guard waiters.count == 1 else { return }
            if manager.authorizationStatus == .notDetermined {
                // Asking for a fix while the prompt is up fails with `.denied`
                // before the person has answered. Wait for the answer.
                startTimeout(Self.permissionTimeout)
            } else {
                requestFix()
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
            self?.finish(.failure(WeatherErrorBridge.timedOut))
        }
    }

    private func finish(_ result: Result<CLLocation, Error>) {
        timeoutTask?.cancel()
        timeoutTask = nil
        let waiting = waiters
        waiters.removeAll()
        waiting.forEach { $0.resume(with: result) }
    }

    // MARK: - CLLocationManagerDelegate

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else {
            finish(.failure(WeatherErrorBridge.unavailable))
            return
        }
        finish(.success(location))
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let code = (error as? CLError)?.code
        finish(.failure(code == .denied ? WeatherErrorBridge.denied : WeatherErrorBridge.unavailable))
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        // The answer to the prompt: ask for the fix the caller is waiting on.
        guard !waiters.isEmpty else { return }
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            requestFix()
        case .denied, .restricted:
            finish(.failure(WeatherErrorBridge.denied))
        default:
            break
        }
    }
}

/// `WeatherError` lives in WeatherCore, which does not import CoreLocation's
/// error vocabulary; this keeps the mapping in one place.
enum WeatherErrorBridge {
    static let denied = WeatherError.locationDenied
    static let unavailable = WeatherError.locationUnavailable
    static let timedOut = WeatherError.locationTimeout
}
