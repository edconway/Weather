import SwiftUI
import WeatherCore

/// Day or night sky, the anomaly line, today's range against normal, and rain / wind / UV.
struct HeroView: View {
    let placeName: String
    let showsGPS: Bool
    let conditions: CurrentConditions
    let voice: ScreenPresentation.HeroVoice?
    let gauge: TemperatureRangeData?
    let gaugeSeed: TemperatureGaugeSeed
    let temperatureUnit: UnitTemperature
    let sun: TodaySun?
    let outlook: ScreenPresentation.RainOutlook
    let topInset: CGFloat
    let formatter: UnitFormatter
    /// `Updated 17:48`, or `Not updated since 12:48` after a failed refresh.
    let updated: String
    let refreshFailed: Bool
    let onSearch: () -> Void
    let onSettings: () -> Void
    let onVoice: (PanelID) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    /// Larger text: the five figures become a list instead of five thin columns.
    private var stacked: Bool { typeSize >= .xLarge }

    private var atmosphere: Atmosphere.Colors {
        Atmosphere.colors(code: conditions.conditionCode, isDay: conditions.isDay)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            chrome
            if stacked { updatedLine.padding(.top, 6) }
            temperatureRow
            if let gauge {
                TemperatureRangeGauge(
                    data: gauge,
                    style: .hero,
                    unit: temperatureUnit,
                    weatherBackground: atmosphere.mid,
                    ink: .chalk,
                    seed: gaugeSeed)
                    // Its labels share one line, so they stop growing here.
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .padding(.top, 10)
            }
            stats
            voiceButton
        }
        .padding(.horizontal, 20)
        .padding(.top, topInset + 8)
        .padding(.bottom, 48)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(atmosphere.foreground)
        .background {
            AtmosphereBackground(colors: atmosphere)
                .ignoresSafeArea(edges: [.horizontal, .top])
        }
    }

    private var chrome: some View {
        HStack {
            Button(action: onSearch) {
                HStack(spacing: 6) {
                    Image(systemName: showsGPS ? "location.fill" : "mappin")
                        .font(.caption.weight(.semibold))
                    Text(placeName)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(stacked ? 2 : 1)
                        .multilineTextAlignment(.leading)
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.bold))
                        .opacity(0.8)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            .buttonStyle(.plain)
            .layoutPriority(1)
            .accessibilityLabel("Location: \(placeName)")
            .accessibilityHint("Search for a different location")

            Spacer(minLength: 8)

            if !stacked { updatedLine }

            Button(action: onSettings) {
                Image(systemName: "gearshape.fill")
                    .font(.body.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .background(Color.white.opacity(0.14), in: Circle())
            }
            .buttonStyle(.plain)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .accessibilityLabel("Settings")
        }
    }

    private var updatedLine: some View {
        HStack(spacing: 4) {
            if refreshFailed { Image(systemName: "exclamationmark.arrow.circlepath") }
            Text(updated)
                .lineLimit(stacked ? nil : 1)
                .minimumScaleFactor(0.8)
        }
        .font(.caption.weight(refreshFailed ? .semibold : .regular))
        .foregroundStyle(refreshFailed ? Color(red: 1, green: 0.84, blue: 0.5) : atmosphere.secondaryForeground)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(updated)
    }

    private var temperatureRow: some View {
        let feels = conditions.feelsLike.map { " · feels \(formatter.temperatureShort($0))" } ?? ""
        return HStack(alignment: .center, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(formatter.temperatureNumber(conditions.temperature).map(String.init) ?? "—")
                    .font(.system(size: 64, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                Text("°")
                    .font(.system(size: 32, weight: .semibold, design: .rounded))
            }
            // The temperature is never the part that gives way; the words wrap.
            .fixedSize()
            Text(conditions.condition.label + feels)
                .font(.title3.weight(.semibold))
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .layoutPriority(1)
            Spacer(minLength: 4)
            Image(systemName: conditions.symbolName)
                .symbolRenderingMode(.hierarchical)
                .font(.system(size: 34))
                .foregroundStyle(atmosphere.foreground.opacity(0.95))
                .accessibilityHidden(true)
        }
        .padding(.top, 10)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Currently \(formatter.temperature(conditions.temperature)), "
                            + conditions.condition.label + feels)
    }

    @ViewBuilder
    private var voiceButton: some View {
        if let voice {
            Button {
                onVoice(voice.panel)
            } label: {
                Text(voice.headline)
                    .font(.subheadline.weight(.semibold))
                    .multilineTextAlignment(.leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Color.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.top, 14)
            .accessibilityLabel(voice.detail.isEmpty ? voice.headline : "\(voice.headline). \(voice.detail)")
            .accessibilityHint("Shows the \(Self.panelName(voice.panel)) section")
        }
    }

    private static func panelName(_ panel: PanelID) -> String {
        switch panel {
        case .temperature: return "temperature"
        case .wetBulb: return "wet bulb"
        case .rain: return "rain"
        case .climate: return "climate"
        }
    }

    private var stats: some View {
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 6))
        return layout {
            stat("Rain", outlook.heroValue)
            stat("Wind", formatter.wind(conditions.windSpeed))
            stat(conditions.isDay ? "UV" : "UV peak", formatter.uvIndexCompact(conditions.uvIndex))
            if let sun {
                stat("Sunrise", sun.sunrise)
                stat("Sunset", sun.sunset)
            }
        }
        .padding(.top, 16)
    }

    private func stat(_ label: String, _ value: String) -> some View {
        let layout = stacked
            ? AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
        return layout {
            Text(label)
                .font(.caption)
                .foregroundStyle(atmosphere.secondaryForeground)
                .lineLimit(1)
            if stacked { Spacer(minLength: 0) }
            Text(value)
                .font(.subheadline.weight(.semibold))
                .lineLimit(2)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(value)")
    }
}

