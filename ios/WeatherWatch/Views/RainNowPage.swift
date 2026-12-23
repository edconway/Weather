import Charts
import SwiftUI
import WatchKit
import WeatherCore

/// First watch page while the iPhone is showing WeatherKit rain.
/// Absent when that series has no falling rain.
struct RainNowPage: View {
    let rain: WatchRainNow
    let formatter: UnitFormatter
    let timeZone: TimeZone

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorScheme) private var colorScheme

    private var summary: (headline: String, detail: String) {
        AppleWeatherStatus.summary(
            minutes: rain.minutes, timeZone: timeZone, formatter: formatter)
    }

    private var peak: Double {
        rain.minutes.map(\.intensityMillimetresPerHour).max() ?? 0
    }

    private var scale: RainRateScale { RainRateScale(peak: peak) }

    /// The ends only: three names do not fit beside a chart this short.
    private var labelledBands: [RainRateScale.Band] {
        scale.bands.filter { $0.name != "Moderate" }
    }

    private var roomy: Bool { dynamicTypeSize > .large }

    private var markURL: URL? {
        colorScheme == .dark
            ? (rain.markDarkURL ?? rain.markLightURL)
            : (rain.markLightURL ?? rain.markDarkURL)
    }

    var body: some View {
        // Same glass measurement as the Now page: under the clock, above the
        // curve, and clear of the page dots. The chart takes the spare height.
        // Larger text is taller than a 40mm glass and scrolls.
        GeometryReader { geo in
            let screen = WKInterfaceDevice.current().screenBounds
            let column = WatchNowColumn(
                reportedWidth: geo.size.width,
                screenWidth: screen.width,
                safeLeading: geo.safeAreaInsets.leading,
                safeTrailing: geo.safeAreaInsets.trailing)
            let span = WatchVerticalSpan(
                reportedHeight: geo.size.height,
                screenHeight: screen.height,
                safeTop: geo.safeAreaInsets.top,
                safeBottom: geo.safeAreaInsets.bottom)
            ViewThatFits(in: .vertical) {
                fitted(column, span: span, minChart: roomy ? 52 : 64)
                ScrollView {
                    fitted(column, span: span, minChart: roomy ? 72 : 96)
                }
                .contentMargins(.vertical, 0, for: .scrollContent)
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea(edges: .vertical)
        .containerBackground(WatchPalette.rain.opacity(0.22), for: .navigation)
        .navigationTitle("Rain")
    }

    private func fitted(
        _ column: WatchNowColumn, span: WatchVerticalSpan, minChart: CGFloat
    ) -> some View {
        RainChartColumn(
            spacing: roomy ? 4 : 2,
            minChart: minChart,
            top: span.top,
            bottom: span.bottom
        ) {
            Text(summary.headline)
                .font(roomy ? .headline : .system(size: 16, weight: .semibold))
                .foregroundStyle(WatchPalette.rain)
                .fixedSize(horizontal: false, vertical: true)
            Text(summary.detail)
                .font(roomy ? .caption2 : .system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            chart
            alerts
            sourceLine
        }
        .frame(width: column.content, alignment: .leading)
        .padding(.leading, column.leading)
        .padding(.trailing, column.trailing)
        .frame(width: column.outer, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySentence)
    }

    @ViewBuilder
    private var alerts: some View {
        if !rain.alerts.isEmpty {
            VStack(alignment: .leading, spacing: roomy ? 4 : 2) {
                ForEach(rain.alerts) { alert in
                    Link(destination: alert.detailsURL) {
                        Label(alert.summary, systemImage: "exclamationmark.triangle.fill")
                            .font(roomy ? .caption2.weight(.semibold) : .system(size: 12, weight: .semibold))
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, roomy ? 5 : 4)
                            .padding(.horizontal, 8)
                            .background(
                                .white.opacity(0.16),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    /// The iPhone source line: the Apple Weather mark, or the logo and the
    /// service name. Not a button.
    private var sourceLine: some View {
        HStack(spacing: 3) {
            if let markURL {
                AsyncImage(url: markURL) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFit()
                    default:
                        appleWordmark
                    }
                }
                .frame(height: 14, alignment: .leading)
                .frame(maxWidth: 120, alignment: .leading)
            } else {
                appleWordmark
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityHidden(true)
    }

    private var appleWordmark: some View {
        HStack(spacing: 3) {
            Image(systemName: "apple.logo")
                .font(.system(size: 11))
            Text(rain.serviceName)
                .font(.system(size: 11))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundStyle(.secondary)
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
        .chartYScale(domain: 0 ... formatter.precipitationValue(scale.top), type: .squareRoot)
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
            AxisMarks(
                position: .leading,
                values: [0, RainRateScale.moderateFrom, RainRateScale.heavyFrom]
                    .map(formatter.precipitationValue)
            ) { _ in
                AxisGridLine()
            }
            AxisMarks(
                position: .leading,
                values: labelledBands.map { formatter.precipitationValue($0.middle) }
            ) { value in
                AxisValueLabel {
                    Text(labelledBands[value.index].name)
                        .font(.system(size: 9))
                }
            }
        }
        .chartPlotStyle { plot in
            plot.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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

    private var accessibilitySentence: String {
        var sentence = "\(summary.headline). \(summary.detail). \(rain.serviceName)."
        for alert in rain.alerts {
            sentence += " \(alert.summary)."
        }
        return sentence
    }
}

/// Headline, peak, chart, alert, and the source line. Extra glass height is
/// given to the chart. The alert and the source line keep their own height,
/// so a short watch does not crop them to make the chart taller.
private struct RainChartColumn: Layout {
    var spacing: CGFloat
    var minChart: CGFloat
    var top: CGFloat
    var bottom: CGFloat

    private let chartIndex = 2

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 0
        let needed = top + bottom + rowHeight(subviews, width: width, chart: minChart)
        let height: CGFloat
        if let offered = proposal.height, offered.isFinite, needed <= offered {
            height = offered
        } else {
            height = needed
        }
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let width = bounds.width
        let others = rowHeight(subviews, width: width, chart: 0)
        let inner = max(0, bounds.height - top - bottom)
        let chart = max(minChart, inner - others)
        var y = bounds.minY + top
        var placed = false
        for index in subviews.indices {
            let height = index == chartIndex ? chart : measured(subviews[index], width: width)
            guard height > 0.5 else { continue }
            if placed { y += spacing }
            subviews[index].place(
                at: CGPoint(x: bounds.minX, y: y),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: width, height: height))
            y += height
            placed = true
        }
    }

    /// Heights of the rows, plus the gaps between the ones that are visible.
    /// A chart height of 0 still keeps its gap, so the remainder math matches
    /// the placed stack.
    private func rowHeight(_ subviews: Subviews, width: CGFloat, chart: CGFloat) -> CGFloat {
        var total: CGFloat = 0
        var seen = false
        for index in subviews.indices {
            let height = index == chartIndex ? chart : measured(subviews[index], width: width)
            let visible = index == chartIndex || height > 0.5
            guard visible else { continue }
            if seen { total += spacing }
            total += max(height, 0)
            seen = true
        }
        return total
    }

    private func measured(_ subview: LayoutSubview, width: CGFloat) -> CGFloat {
        subview.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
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
