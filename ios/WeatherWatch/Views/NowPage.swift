import SwiftUI
import WeatherCore

/// §9.1 — location, condition, big temperature, hi/lo, feels-like, a glyph row,
/// and the single highest-priority anomaly badge.
struct NowPage: View {
    let store: WatchStore

    var body: some View {
        // A 40mm TabView page has 141pt of content height. This stack is sized
        // to that, so the gauge is on screen without scrolling.
        VStack(alignment: .leading, spacing: 1) {
            if let name = store.location?.shortName, !name.isEmpty {
                Text(name)
                    .id(name)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            if let conditions = store.conditions {
                let tint = temperatureColor(conditions.temperature)
                HStack(alignment: .center, spacing: 4) {
                    Text(degree(conditions.temperature))
                        .font(.system(size: 18, weight: .semibold, design: .rounded))
                        .foregroundStyle(tint)
                        .minimumScaleFactor(0.7)
                        .lineLimit(1)
                        .accessibilityLabel(
                            "\(store.formatter.temperature(conditions.temperature)), "
                            + conditions.condition.label)
                    unitsToggle
                    Spacer(minLength: 0)
                    Image(systemName: conditions.symbolName)
                        .symbolRenderingMode(.monochrome)
                        .font(.system(size: 16))
                        .foregroundStyle(tint)
                        .accessibilityHidden(true)
                }

                // Condition and the range share one line. A second line pushed
                // the footer into the 28pt bottom inset on a 40mm screen.
                Text(detailLine(conditions))
                    .font(.system(size: 11))
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)

                if let gauge = store.todayGauge {
                    TemperatureRangeGauge(
                        data: gauge,
                        style: .widget,
                        unit: store.imperial ? .fahrenheit : .celsius,
                        weatherBackground: Color(red: 0.05, green: 0.12, blue: 0.28),
                        seed: TemperatureGaugeSeed(
                            locationID: store.location?.cacheKey ?? "",
                            day: conditions.todayString))
                }

                footer(conditions)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .containerBackground(.blue.gradient.opacity(0.25), for: .navigation)
        .navigationTitle("Now")
    }

    /// Feels-like and the anomaly, then rain, wind, and UV. Each is one
    /// `Text`, so a long badge scales instead of turning into an ellipsis.
    /// A 40mm screen is 162pt wide; one shared row was wider than that.
    private func footer(_ conditions: CurrentConditions) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let summary = summaryText(conditions) {
                summary
                    .font(.system(size: 9))
                    .lineLimit(1)
                    .minimumScaleFactor(0.45)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            statsText(conditions)
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func summaryText(_ conditions: CurrentConditions) -> Text? {
        let feels: Text? = conditions.feelsLike.map {
            Text("Feels \(store.formatter.temperatureShort($0))")
                .foregroundStyle(.secondary)
        }
        let badge: Text? = {
            if let anomaly = store.badge {
                return Text(anomaly.text)
                    .foregroundStyle(badgeColor(anomaly.kind, temperature: conditions.temperature))
            }
            if !store.hasContext {
                return Text("Open iPhone").foregroundStyle(.secondary)
            }
            return nil
        }()
        switch (feels, badge) {
        case let (feels?, badge?): return feels + Text(" ") + badge
        case let (feels?, nil): return feels
        case let (nil, badge?): return badge
        default: return nil
        }
    }

    private func statsText(_ conditions: CurrentConditions) -> Text {
        let rain = store.formatter.rainChance(conditions.rainChance)
        let wind = store.formatter.wind(conditions.windSpeed)
        let uv = store.formatter.uvIndexCompact(conditions.uvIndex)
        let ink = Color.secondary
        return Text(Image(systemName: "drop.fill")).foregroundStyle(ink)
            + Text(" \(rain)  ").foregroundStyle(ink)
            + Text(Image(systemName: "wind")).foregroundStyle(ink)
            + Text(" \(wind)  ").foregroundStyle(ink)
            + Text(Image(systemName: "sun.max.fill")).foregroundStyle(ink)
            + Text(" \(uv)").foregroundStyle(ink)
    }

    private func degree(_ celsius: Double?) -> String {
        guard let celsius, let number = store.formatter.temperatureNumber(celsius) else { return "—" }
        return "\(number)°"
    }

    private func temperatureColor(_ celsius: Double?) -> Color {
        guard let celsius else { return .white }
        let rgb = TemperatureColorScale.color(celsius: celsius)
        return Color(red: rgb.red, green: rgb.green, blue: rgb.blue)
    }

    /// Condition, today's low–high, and the usual range, on one line.
    private func detailLine(_ conditions: CurrentConditions) -> String {
        let range = rangeLine(conditions)
        guard range != "—" else { return conditions.condition.label }
        return "\(conditions.condition.label) · \(range)"
    }

    /// Today's low–high, then the usual range when the phone has sent it.
    private func rangeLine(_ conditions: CurrentConditions) -> String {
        let today = span(conditions.low, conditions.high)
        guard let gauge = store.todayGauge,
              let low = gauge.averageLow,
              let high = gauge.averageHigh else { return today }
        return "\(today) · usual \(span(low, high))"
    }

    private func span(_ low: Double?, _ high: Double?) -> String {
        guard let low, let high,
              let a = store.formatter.temperatureNumber(low),
              let b = store.formatter.temperatureNumber(high) else { return "—" }
        return "\(a)–\(b)°"
    }

    /// Sits on the temperature row. The next phone sync overwrites this choice.
    private var unitsToggle: some View {
        Button {
            store.imperial.toggle()
        } label: {
            Text(store.imperial ? "°F" : "°C")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(store.imperial ? "Fahrenheit" : "Celsius")
        .accessibilityHint("Changes temperature and wind units")
    }

    private func badgeColor(_ kind: AnomalyKind, temperature: Double?) -> Color {
        switch kind {
        case .warm: return temperatureColor(temperature)
        case .cold: return temperatureColor(temperature.map { min($0, 8) })
        default: return badgeTint(kind)
        }
    }

    private func badgeTint(_ kind: AnomalyKind) -> Color {
        switch kind {
        case .warm: return .orange
        case .cold: return .blue
        case .wet: return .teal
        case .dry: return .gray
        case .muggy: return .purple
        case .muggyLow: return .mint
        case .neutral: return .secondary
        }
    }
}
