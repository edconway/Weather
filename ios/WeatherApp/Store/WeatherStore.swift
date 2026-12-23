import Foundation
import Observation
import SwiftUI
import WeatherCore

/// The single screen-level store (§7.2, §8.1).
///
/// Loading is progressive, exactly like the web app: the forecast publishes as
/// soon as it lands so the hero renders, and the archive-derived pieces fill in
/// behind it. Every async result is tagged with the location key it was started
/// for and dropped if the user has since switched location (§14.9).
@Observable
@MainActor
final class WeatherStore {

    enum Phase: Equatable {
        case idle
        case locating
        case loading
        case loaded
        /// No data and no location — the web's `showSearchFirst`.
        case searchFirst(String?)
        /// No data at all — the web's `showErr`, full screen with Try Again.
        case failed(String)
    }

    // MARK: - Published state

    private(set) var phase: Phase = .idle
    private(set) var location: WeatherLocation?
    private(set) var forecast: ForecastResponse?
    private(set) var conditions: CurrentConditions?
    private(set) var tempBand: TempBand?
    private(set) var dailyRain: [DailyRainNormal] = []
    /// Normals for the seven days before today.
    private(set) var pastRain: [DailyRainNormal] = []
    private(set) var hourlyNormals: HourlyNormals?
    private(set) var climatology: Climatology?
    private(set) var ytdRain: YTDRain?
    private(set) var ytdProjection: [YTDRainBuilder.ProjectionPoint] = []

    /// Minute rain and alerts from on-device WeatherKit. Nil until the first reply.
    private(set) var appleWeather: AppleWeatherSnapshot?
    /// Neighbourhood, street, or coordinates for the point sent to WeatherKit.
    private(set) var applePointLabel: String?
    private(set) var forecastIsStale = false
    private(set) var forecastUpdatedAt: Date?
    /// The last attempt to replace the forecast failed, so what is on screen is saved data.
    private(set) var refreshFailed = false
    /// A history request failed and nothing is retrying it. The screen offers "Try again".
    private(set) var hourlyNormalsFailed = false
    private(set) var climatologyFailed = false
    private(set) var ytdFailed = false

    /// Set by a widget/complication deep link; `TodayScreen` observes this to
    /// scroll to the matching panel, then clears it.
    var pendingPanelJump: PanelID?

    /// Non-blocking message shown over existing data (stale cache, a failed
    /// background piece) — the web app's banner case.
    private(set) var banner: String?
    private(set) var isRefreshing = false

    /// Both known locations, so the source toggle can appear (§8.2).
    private(set) var geoLocation: WeatherLocation?
    private(set) var customLocation: WeatherLocation?
    private(set) var activeSource: WeatherLocation.Source = .geo

    var imperial: Bool {
        didSet {
            guard imperial != oldValue else { return }
            prefs.imperial = imperial
            onPrefsChanged?()
        }
    }

    var theme: Prefs.ThemeOverride {
        didSet {
            guard theme != oldValue else { return }
            prefs.theme = theme
        }
    }

    var formatter: UnitFormatter { UnitFormatter(imperial: imperial) }

    /// Set by the app to push prefs/normals to the watch (Phase 5).
    var onPrefsChanged: (() -> Void)?
    var onDataChanged: (() -> Void)?

    // MARK: - Collaborators

    private let repository: WeatherRepository
    private let locationProvider: LocationProvider
    private let geocoder: ReverseGeocoder
    private let prefs: Prefs
    private let appleClient: AppleWeatherClient
    private let now: () -> Date

    /// Guards against a slow response for a location the user has left.
    private var currentKey: String?
    private var loadTasks: [Task<Void, Never>] = []
    private var ytdRequested = false
    private var climatologyRequested = false

    init(
        repository: WeatherRepository = WeatherRepository(),
        locationProvider: LocationProvider = LocationProvider(),
        geocoder: ReverseGeocoder = ReverseGeocoder(),
        prefs: Prefs = Prefs(),
        appleClient: AppleWeatherClient = .shared,
        now: @escaping () -> Date = { Date() }
    ) {
        self.repository = repository
        self.locationProvider = locationProvider
        self.geocoder = geocoder
        self.prefs = prefs
        self.appleClient = appleClient
        self.now = now
        self.imperial = prefs.imperial
        self.theme = prefs.theme
        self.geoLocation = prefs.lastGeoLocation
        self.customLocation = prefs.customLocation
        self.activeSource = prefs.activeSource
    }

    /// Both sources exist, so the toggle capsule is worth showing.
    var showsSourceToggle: Bool { geoLocation != nil && customLocation != nil }

    /// The location's own timezone drives every "now" (§1.4.2).
    var locationTimeZone: TimeZone { forecast?.locationTimeZone ?? .current }

    var heroBadges: [Anomaly] {
        guard let conditions else { return [] }
        return AnomalyEngine.heroBadges(
            conditions: conditions, tempBand: tempBand, dailyRain: dailyRain,
            hourlyNormals: hourlyNormals, formatter: formatter)
    }

    // MARK: - Chart inputs
    //
    // Recomputed on demand rather than cached: SwiftUI only asks while the
    // relevant panel is on screen, and the arrays are small (72 / 14 points).
    // The YTD series is the exception — see `ytdSeries`.

    var hourlyPoints: [ChartSeries.HourlyPoint] {
        guard let forecast, let conditions else { return [] }
        return ChartSeries.hourly(
            forecast: forecast, conditions: conditions, normals: hourlyNormals)
    }

    var dailyPoints: [ChartSeries.DailyPoint] {
        guard let forecast, let conditions else { return [] }
        return ChartSeries.daily(
            forecast: forecast, conditions: conditions,
            tempBand: tempBand, dailyRain: dailyRain)
    }

    /// Built once when the YTD data lands rather than on every redraw — this is
    /// the ~365-point series and rebuilding it during a scroll is visible.
    private(set) var ytdSeries: ChartSeries.YTDSeries?

    /// Formatted date line under the location name.
    var dateLine: String {
        guard let forecast, let conditions,
              let date = DateKit(timeZone: forecast.locationTimeZone)
                .date(fromDayString: conditions.todayString)
        else { return "" }
        var style = Date.FormatStyle()
            .weekday(.wide).year(.defaultDigits).month(.wide).day(.defaultDigits)
        style.timeZone = forecast.locationTimeZone
        return date.formatted(style)
    }

    // MARK: - Boot (§8.1)

    func boot() async {
        // 1. A saved custom location loads straight away — no location prompt.
        if prefs.activeSource == .custom, let saved = prefs.customLocation {
            await load(saved)
            return
        }
        await loadFromDeviceLocation()
    }

    func loadFromDeviceLocation() async {
        // A place from last time: show its saved forecast now, and move only
        // if the phone has. A fix can take 15 seconds.
        if let saved = prefs.lastGeoLocation {
            await loadGeo(saved)
            return
        }
        phase = .locating
        do {
            let fix = try await locationProvider.currentLocation()
            let name = await geocoder.name(
                latitude: fix.coordinate.latitude, longitude: fix.coordinate.longitude)
            let resolved = WeatherLocation(
                latitude: fix.coordinate.latitude,
                longitude: fix.coordinate.longitude,
                name: name, source: .geo)
            geoLocation = resolved
            prefs.lastGeoLocation = resolved
            await load(resolved)
        } catch {
            // 3. No fix and no data → search-first. With data → banner.
            if forecast == nil {
                phase = .searchFirst(error.localizedDescription)
            } else {
                phase = .loaded
                banner = error.localizedDescription
            }
        }
    }

    /// Loads a known device location while checking whether the phone has moved.
    private func loadGeo(_ saved: WeatherLocation) async {
        async let moved = movedLocation(from: saved)
        await load(saved)
        await follow(moved, from: saved)
    }

    /// Switches to a new device location, unless the user has since picked another place.
    private func follow(_ moved: WeatherLocation?, from old: WeatherLocation) async {
        guard let moved, activeSource == .geo, currentKey == old.cacheKey else { return }
        await load(moved)
    }

    /// Where the phone is now, or nil if it is still near `old` or cannot say.
    private func movedLocation(from old: WeatherLocation) async -> WeatherLocation? {
        guard let fix = try? await locationProvider.currentLocation() else { return nil }
        let latitude = fix.coordinate.latitude, longitude = fix.coordinate.longitude
        let here = WeatherLocation(latitude: latitude, longitude: longitude, name: "", source: .geo)
        guard here.distance(to: old) > Self.movedMetres else { return nil }
        let name = await geocoder.name(latitude: latitude, longitude: longitude)
        return WeatherLocation(latitude: latitude, longitude: longitude, name: name, source: .geo)
    }

    /// Far enough for the forecast to differ. Less than this is GPS jitter or a short walk.
    private static let movedMetres: Double = 2_000

    // MARK: - Loading

    func load(_ target: WeatherLocation) async {
        cancelInFlight()
        resetDerivedData()

        location = target
        activeSource = target.source
        currentKey = target.cacheKey
        prefs.activeSource = target.source
        switch target.source {
        case .geo:
            geoLocation = target
            prefs.lastGeoLocation = target
        case .custom:
            customLocation = target
            prefs.customLocation = target
        }

        // Paint the last reading before the network. A fresh cache used to be
        // the whole answer, so a cold open kept the previous temperatures.
        if let cached = await repository.cachedForecast(for: target) {
            guard currentKey == target.cacheKey else { return }
            publishForecast(cached.value, isStale: cached.isStale, savedAt: cached.savedAt)
        } else {
            forecast = nil
            conditions = nil
            forecastIsStale = false
            forecastUpdatedAt = nil
            phase = .loading
        }
        startAppleWeather(for: target, bypassHoldOff: false)

        let refreshed = await refreshForecastFromNetwork(for: target)
        guard currentKey == target.cacheKey else { return }
        if refreshed || forecast != nil {
            startBackgroundLoads(for: target)
        }
    }

    /// Called when the app comes back from the background. The numbers already
    /// on screen stay up while this replaces them.
    func refreshAfterReturning() async {
        // Location was off and has since been allowed in Settings.
        if forecast == nil, case .searchFirst = phase {
            if locationProvider.isAuthorized { await loadFromDeviceLocation() }
            return
        }
        guard let location else { return }
        // Boot is still resolving a place. A loaded or failed screen can refresh
        // without clearing the numbers that are already up.
        if forecast == nil {
            guard case .failed = phase else { return }
        }
        // Minute rain covers one hour, and the phone may be somewhere else, so
        // both are as stale as the forecast.
        startAppleWeather(for: location, bypassHoldOff: false)
        if activeSource == .geo, locationProvider.isAuthorized {
            async let moved = movedLocation(from: location)
            await refreshForecastFromNetwork(for: location)
            retryHistory()
            await follow(moved, from: location)
        } else {
            await refreshForecastFromNetwork(for: location)
            retryHistory()
        }
    }

    /// Asks again for any history that failed. Does nothing when none did.
    func retryHistory() {
        guard let location, forecast != nil else { return }
        if hourlyNormalsFailed {
            hourlyNormalsFailed = false
            startBackgroundLoads(for: location)
        }
        if climatologyFailed { ensureClimatology() }
        if ytdFailed { ensureYTD() }
    }

    /// Replaces the visible forecast. A failure leaves the last good reading
    /// where it is; only a miss with nothing saved becomes the full-screen error.
    @discardableResult
    private func refreshForecastFromNetwork(for target: WeatherLocation) async -> Bool {
        do {
            let response = try await repository.refreshForecast(for: target)
            guard currentKey == target.cacheKey else { return false }
            publishForecast(response, isStale: false, savedAt: now())
            return true
        } catch {
            guard currentKey == target.cacheKey, !Self.isCancellation(error) else { return false }
            refreshFailed = true
            if forecast == nil {
                phase = .failed(error.localizedDescription)
            }
            return false
        }
    }

    private func publishForecast(
        _ response: ForecastResponse, isStale: Bool, savedAt: Date?
    ) {
        let previousDay = conditions?.todayString
        forecast = response
        conditions = CurrentConditions(forecast: response, now: now())
        forecastIsStale = isStale
        forecastUpdatedAt = savedAt ?? now()
        phase = .loaded
        if !isStale {
            banner = nil
            refreshFailed = false
        }
        deriveFromClimatology()
        if let previousDay, previousDay != conditions?.todayString { startNewDay() }
        onDataChanged?()
    }

    /// Left open past midnight: "today" has moved, so its normals must too.
    private func startNewDay() {
        guard let location else { return }
        if hourlyNormals != nil { startBackgroundLoads(for: location) }
        if ytdRain != nil {
            ytdRequested = false
            ensureYTD()
        }
    }

    private static func isCancellation(_ error: Error) -> Bool {
        error is CancellationError || (error as? URLError)?.code == .cancelled || Task.isCancelled
    }

    func retry() async {
        if let location {
            await load(location)
        } else {
            await boot()
        }
    }

    /// Pull-to-refresh: bypasses the forecast TTL.
    func refresh() async {
        guard let location else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        await refreshForecastFromNetwork(for: location)
        guard currentKey == location.cacheKey else { return }
        if refreshFailed, forecast != nil {
            banner = Self.staleBannerText(savedAt: forecastUpdatedAt)
        }
        retryHistory()
        await loadAppleWeather(for: location, bypassHoldOff: true)
    }

    private static func staleBannerText(savedAt: Date?) -> String {
        guard let savedAt else { return "Showing saved data — couldn't reach the network." }
        let relative = savedAt.formatted(.relative(presentation: .named))
        return "Showing data from \(relative) — couldn't reach the network."
    }

    // MARK: - Progressive archive loads (§7.2)

    private func startBackgroundLoads(for target: WeatherLocation) {
        // Hourly normals always start immediately — the mugginess badge and the
        // hourly chart overlays both want them, and they are cheap to cache.
        loadTasks.append(Task { [weak self] in
            await self?.loadHourlyNormals(for: target)
        })
    }

    private func startAppleWeather(for target: WeatherLocation, bypassHoldOff: Bool) {
        loadTasks.append(Task { [weak self] in
            await self?.loadAppleWeather(for: target, bypassHoldOff: bypassHoldOff)
        })
    }

    private func loadAppleWeather(for target: WeatherLocation, bypassHoldOff: Bool) async {
        // A refresh keeps the name already showing rather than flashing coordinates.
        if applePointLabel == nil {
            applePointLabel = PrecisePlaceLabel.coordinates(
                latitude: target.latitude, longitude: target.longitude)
        }
        async let snapshot = appleClient.fetch(
            latitude: target.latitude,
            longitude: target.longitude,
            bypassHoldOff: bypassHoldOff)
        async let label = geocoder.preciseLabel(
            latitude: target.latitude, longitude: target.longitude)
        let fetched = await snapshot
        let precise = await label
        guard !Task.isCancelled, currentKey == target.cacheKey else { return }
        appleWeather = fetched
        applePointLabel = precise
        onDataChanged?()
    }

    private func loadHourlyNormals(for target: WeatherLocation) async {
        let timeZone = forecast?.locationTimeZone ?? .current
        do {
            let normals = try await repository.hourlyNormals(
                for: target, now: now(), timeZone: timeZone)
            guard currentKey == target.cacheKey else { return }
            hourlyNormals = normals
            hourlyNormalsFailed = false
            onDataChanged?()
        } catch {
            guard currentKey == target.cacheKey, !Self.isCancellation(error) else { return }
            hourlyNormalsFailed = hourlyNormals == nil
        }
    }

    /// §1.4.7 — called from the temperature panel's `onAppear`, replacing the
    /// web's IntersectionObserver.
    func ensureClimatology() {
        guard !climatologyRequested, let target = location else { return }
        climatologyRequested = true
        climatologyFailed = false
        loadTasks.append(Task { [weak self] in
            await self?.loadClimatology(for: target)
        })
    }

    private func loadClimatology(for target: WeatherLocation) async {
        let timeZone = forecast?.locationTimeZone ?? .current
        do {
            let climate = try await repository.climatology(
                for: target, now: now(), timeZone: timeZone)
            guard currentKey == target.cacheKey else { return }
            climatology = climate
            deriveFromClimatology()
            onDataChanged?()
        } catch {
            guard currentKey == target.cacheKey, !Self.isCancellation(error) else { return }
            // The hero and forecast-only charts remain usable; the sections
            // that need history say so and offer another go.
            climatologyRequested = false
            climatologyFailed = true
        }
    }

    /// Everything that lines history up with "today". Runs when either side changes.
    private func deriveFromClimatology() {
        guard let climatology, let forecast, let conditions else { return }
        tempBand = TempBandDeriver.derive(
            climatology: climatology, now: now(), timeZone: forecast.locationTimeZone)
        dailyRain = DailyRainDeriver.derive(
            forecast: forecast, climatology: climatology, todayIndex: conditions.todayIndex)
        pastRain = DailyRainDeriver.derivePast(
            forecast: forecast, climatology: climatology, todayIndex: conditions.todayIndex)
    }

    /// Called from the YTD chart's `onAppear`.
    func ensureYTD() {
        guard !ytdRequested, let target = location else { return }
        ytdRequested = true
        ytdFailed = false
        loadTasks.append(Task { [weak self] in
            await self?.loadYTD(for: target)
        })
    }

    private func loadYTD(for target: WeatherLocation) async {
        let timeZone = forecast?.locationTimeZone ?? .current
        do {
            let ytd = try await repository.ytdRain(
                for: target, now: now(), timeZone: timeZone)
            guard currentKey == target.cacheKey else { return }
            ytdRain = ytd
            if let forecast {
                ytdProjection = YTDRainBuilder.projection(forecast: forecast, ytd: ytd)
            }
            rebuildYTDSeries()
        } catch {
            guard currentKey == target.cacheKey, !Self.isCancellation(error) else { return }
            ytdRequested = false
            ytdFailed = ytdRain == nil
        }
    }

    /// §8.4.7 — thin the heaviest chart once a year's worth of points would be
    /// indistinguishable anyway.
    private func rebuildYTDSeries() {
        guard let ytdRain else {
            ytdSeries = nil
            return
        }
        ytdSeries = ChartSeries.ytd(
            ytd: ytdRain,
            projection: ytdProjection,
            timeZone: forecast?.locationTimeZone ?? .current,
            thinning: ytdRain.labels.count > 240 ? 2 : 1)
    }

    // MARK: - Location switching

    func selectSearchResult(_ result: GeocodingResponse.Result) async {
        let picked = WeatherLocation(
            latitude: result.latitude, longitude: result.longitude,
            name: result.displayName, source: .custom)
        customLocation = picked
        prefs.customLocation = picked
        await load(picked)
    }

    func switchSource(to source: WeatherLocation.Source) async {
        guard source != activeSource else { return }
        switch source {
        case .geo:
            if let geoLocation {
                await loadGeo(geoLocation)
            } else {
                await loadFromDeviceLocation()
            }
        case .custom:
            guard let customLocation else { return }
            await load(customLocation)
        }
    }

    func dismissBanner() { banner = nil }

    // MARK: - Resetting

    private func cancelInFlight() {
        loadTasks.forEach { $0.cancel() }
        loadTasks.removeAll()
    }

    /// Port of `resetWeatherData` + `resetLazyState`.
    private func resetDerivedData() {
        tempBand = nil
        dailyRain = []
        pastRain = []
        hourlyNormals = nil
        climatology = nil
        ytdRain = nil
        ytdProjection = []
        ytdSeries = nil
        ytdRequested = false
        climatologyRequested = false
        appleWeather = nil
        applePointLabel = nil
        banner = nil
        refreshFailed = false
        hourlyNormalsFailed = false
        climatologyFailed = false
        ytdFailed = false
    }
}
