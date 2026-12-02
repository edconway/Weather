import Charts
import SwiftUI
import WeatherCore

/// First watch page while the iPhone is showing WeatherKit rain.
/// Absent when that series has no falling rain.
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

    private var roomy: Bool { dynamicTypeSize > .large }

    var body: some View {
        // The scroll view is the page itself. A geometry reader around it made
        // the tab treat the clipped bottom as fitting, so the crown never scrolled.
        ScrollView {
            content
                .scenePadding(.horizontal)
                .containerRelativeFrame(.horizontal, alignment: .leading)
                .padding(.bottom, 8)
        }
        .containerBackground(WatchPalette.rain.opacity(0.22), for: .navigation)
        .navigationTitle("Rain")
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: roomy ? 6 : 2) {
            Text(summary.headline)
                .font(roomy ? .headline : .body.weight(.semibold))
                .foregroundStyle(WatchPalette.rain)
                .fixedSize(horizontal: false, vertical: true)
            Text(summary.detail)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            chart
                .frame(maxWidth: .infinity)
                .frame(height: roomy ? 78 : 56)

            if !rain.alerts.isEmpty {
                ForEach(rain.alerts) { alert in
                    // A plain link with its own background. The system button
                    // style is tall enough to be cut off on a 40mm screen.
                    Link(destination: alert.detailsURL) {
                        Label(alert.summary, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 6)
                            .padding(.horizontal, 8)
                            .background(
                                .white.opacity(0.16),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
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
        var sentence = "\(summary.headline). \(summary.detail). \(rain.serviceName)."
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
