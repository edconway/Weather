import Charts
import SwiftUI
import WeatherCore

/// First watch page while WeatherKit says rain is falling now.
/// Absent otherwise — the caller does not insert it for a dry or later hour.
struct RainNowPage: View {
    let rain: WatchRainNow
    let formatter: UnitFormatter
    let timeZone: TimeZone

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var summary: (headline: String, detail: String) {
        AppleWeatherStatus.summary(
            minutes: rain.minutes, timeZone: timeZone, formatter: formatter)
    }

    private var peak: Double {
        rain.minutes.map(\.intensityMillimetresPerHour).max() ?? 0
    }

    private var yTop: Double {
        let displayed = formatter.precipitationValue(peak)
        return max(displayed * 1.25, formatter.precipitationValue(0.5))
    }

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                content
                    .scenePadding(.horizontal)
                    .frame(width: geo.size.width, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .containerBackground(WatchPalette.rain.opacity(0.22), for: .navigation)
        .navigationTitle("Rain")
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: dynamicTypeSize > .large ? 6 : 3) {
            Text("Rain now")
                .font(.headline)
                .foregroundStyle(WatchPalette.rain)
            Text(summary.detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            chart
                .frame(maxWidth: .infinity)
                .frame(height: 78)

            if !rain.alerts.isEmpty {
                ForEach(rain.alerts) { alert in
                    Link(destination: alert.detailsURL) {
                        Label(alert.summary, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption2)
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }

            attribution
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySentence)
    }

    private var chart: some View {
        Chart(rain.minutes) { point in
            AreaMark(
                x: .value("Time", point.date),
                y: .value("Rate", formatter.precipitationValue(point.intensityMillimetresPerHour))
            )
            .foregroundStyle(WatchPalette.rain.opacity(0.28))
            LineMark(
                x: .value("Time", point.date),
                y: .value("Rate", formatter.precipitationValue(point.intensityMillimetresPerHour))
            )
            .foregroundStyle(WatchPalette.rain)
            .lineStyle(StrokeStyle(lineWidth: 1.5))
        }
        .chartYScale(domain: 0 ... yTop)
        .chartXAxis {
            AxisMarks(values: axisDates) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let date = value.as(Date.self) {
                        Text(axisLabel(date))
                            .font(.system(size: 9))
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: [0, yTop]) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let number = value.as(Double.self) {
                        Text(formatter.precipitationAxis(displayValue: number))
                            .font(.system(size: 9))
                    }
                }
            }
        }
        .chartPlotStyle { plot in
            plot.frame(maxWidth: .infinity)
        }
    }

    private var axisDates: [Date] {
        guard let first = rain.minutes.first?.date, let last = rain.minutes.last?.date else { return [] }
        let mid = first.addingTimeInterval(last.timeIntervalSince(first) / 2)
        return [first, mid, last]
    }

    private func axisLabel(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    @ViewBuilder
    private var attribution: some View {
        if let url = rain.legalPageURL {
            Link(destination: url) {
                Text(rain.serviceName)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        } else {
            Text(rain.serviceName)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private var accessibilitySentence: String {
        var sentence = "Rain now. \(summary.detail). \(rain.serviceName)."
        for alert in rain.alerts {
            sentence += " \(alert.summary)."
        }
        return sentence
    }
}

/// `-WatchRainPreview` on launch. The watch does not call WeatherKit, so a
/// simulator uses this sample instead of a phone-synced series.
enum WatchRainPreview {
    static let argument = "-WatchRainPreview"

    static var isEnabled: Bool {
        ProcessInfo.processInfo.arguments.contains(argument)
    }

    static func sample(now: Date) -> WatchRainNow {
        let start = now.addingTimeInterval(-60)
        let minutes = (0..<60).map { minute in
            let intensity: Double
            if minute < 18 {
                intensity = 1.6
            } else if minute < 35 {
                intensity = 0.6
            } else {
                intensity = 0
            }
            return AppleMinutePoint(
                date: start.addingTimeInterval(Double(minute) * 60),
                intensityMillimetresPerHour: intensity,
                chance: intensity > 0 ? 0.9 : 0.1)
        }
        return WatchRainNow(
            minutes: minutes,
            alerts: [
                AppleWeatherAlert(
                    summary: "Heavy rain",
                    detailsURL: URL(string: "https://weatherkit.apple.com/legal-attribution.html")!)
            ],
            serviceName: "Apple Weather",
            legalPageURL: URL(string: "https://weatherkit.apple.com/legal-attribution.html"),
            fetchedAt: now,
            expiresAt: now.addingTimeInterval(10 * 60))
    }
}
