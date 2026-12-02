import SwiftUI
import WatchKit
import WeatherCore

/// §9.1 — location, condition, big temperature, hi/lo, feels-like, a glyph row,
/// and the single highest-priority anomaly badge.
struct NowPage: View {
    let store: WatchStore
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Default text size fits a 40mm page (141pt under the title). Larger
    /// sizes use the text styles and the page scrolls.
    private var roomy: Bool { dynamicTypeSize > .large }

    var body: some View {
        // The tab offers the full glass. That width includes the rounded
        // corners and the page-indicator column, so laying the stack out at
        // it stretches the page past the real content area.
        GeometryReader { geo in
            let column = WatchNowColumn(
                reportedWidth: geo.size.width,
                screenWidth: WKInterfaceDevice.current().screenBounds.width,
                safeLeading: geo.safeAreaInsets.leading,
                safeTrailing: geo.safeAreaInsets.trailing)
            // At the default size the stack fits the page, so it is not in a
            // scroll view. Larger text is taller than the page and scrolls.
            ViewThatFits(in: .vertical) {
                fitted(column)
                ScrollView {
                    fitted(column)
                }
                .contentMargins(.vertical, 0, for: .scrollContent)
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .containerBackground(.blue.gradient.opacity(0.25), for: .navigation)
        .navigationTitle("Now")
    }

    private func fitted(_ column: WatchNowColumn) -> some View {
        page
            .frame(width: column.content, alignment: .leading)
            .padding(.leading, column.leading)
            .padding(.trailing, column.trailing)
            .frame(width: column.outer, alignment: .topLeading)
    }

    private var page: some View {
        VStack(alignment: .leading, spacing: roomy ? 2 : 1) {
            if let name = store.location?.shortName, !name.isEmpty {
                Text(name)
                    .id(name)
                    .font(roomy ? .caption2 : .system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(roomy ? 2 : 1)
                    .minimumScaleFactor(roomy ? 1 : 0.5)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if let conditions = store.conditions {
                let tint = temperatureColor(conditions.temperature)
                HStack(alignment: .center, spacing: 4) {
                    Text(degree(conditions.temperature))
                        .font(roomy
                              ? .system(.title3, design: .rounded, weight: .semibold)
                              : .system(size: 18, weight: .semibold, design: .rounded))
                        .foregroundStyle(tint)
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                        .accessibilityLabel(
                            "\(store.formatter.temperature(conditions.temperature)), "
                            + conditions.condition.label)
                    unitsToggle
                    Spacer(minLength: 0)
                    Image(systemName: conditions.symbolName)
                        .symbolRenderingMode(.monochrome)
                        .font(roomy ? .title3 : .system(size: 16))
                        .foregroundStyle(tint)
                        .accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Text(detailLine(conditions))
                    .font(roomy ? .caption2 : .system(size: 11))
                    .lineLimit(roomy ? 4 : 1)
                    .minimumScaleFactor(roomy ? 1 : 0.5)
                    .frame(maxWidth: .infinity, alignment: .leading)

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
    }

    /// Feels-like and the anomaly, then rain, wind, and UV. Each is one
    /// `Text`, so a long badge scales instead of turning into an ellipsis.
    /// A 40mm screen is 162pt wide; one shared row was wider than that.
    private func footer(_ conditions: CurrentConditions) -> some View {
        // 9pt keeps feels-like and the stats inside the 40mm page. Larger
        // text sizes wrap onto more lines and the page scrolls.
        let font: Font = roomy ? .caption2 : .system(size: 9)
        let lines = roomy ? 4 : 1
        let scale = roomy ? 1.0 : 0.5
        return VStack(alignment: .leading, spacing: 0) {
            if let summary = summaryText(conditions) {
                summary
                    .font(font)
                    .lineLimit(lines)
                    .minimumScaleFactor(scale)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            statsText(conditions)
                .font(font)
                .foregroundStyle(.secondary)
                .lineLimit(lines)
                .minimumScaleFactor(scale)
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
                .font(.caption2.weight(.semibold))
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
