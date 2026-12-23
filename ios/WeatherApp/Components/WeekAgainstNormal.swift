import SwiftUI
import WeatherCore

/// Today and the next six days, each drawn over the usual range for its date.
/// The grey bar is the normal low to high, so a warm or cold day stands out of it.
struct WeekAgainstNormal: View {
    let points: [ChartSeries.DailyPoint]
    let formatter: UnitFormatter
    let timeZone: TimeZone

    @Environment(\.dynamicTypeSize) private var typeSize

    private var days: [ChartSeries.DailyPoint] {
        Array(points.filter { !$0.isPast }.prefix(7))
    }

    private var hasNormals: Bool {
        days.contains { $0.normal?.tMin != nil && $0.normal?.tMax != nil }
    }

    private var span: ClosedRange<Double> {
        let values = days.flatMap { [$0.low, $0.high, $0.normal?.tMin, $0.normal?.tMax] }.compactMap { $0 }
        guard let low = values.min(), let high = values.max(), high > low else { return 0...1 }
        return low...high
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text(hasNormals ? "Next 7 days against normal" : "Next 7 days")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
                .tracking(0.4)
            ForEach(days) { row($0) }
            if hasNormals {
                HStack(spacing: 6) {
                    normalBar.frame(width: 18, height: 10)
                    Text("Usual range for the date")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .accessibilityHidden(true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func row(_ day: ChartSeries.DailyPoint) -> some View {
        let large = typeSize >= .xxLarge
        let layout = large
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            HStack(spacing: 8) {
                Text(day.label(timeZone: timeZone))
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .frame(width: large ? nil : 50, alignment: .leading)
                Image(systemName: day.symbolName)
                    .font(.subheadline)
                    .foregroundStyle(Color.primary.opacity(0.7))
                    .frame(minWidth: 24)
                Text(day.probability.map { $0 > 0 ? "\($0)%" : "" } ?? "")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.rainSeries)
                    .lineLimit(1)
                    .frame(width: large ? nil : 36, alignment: .leading)
            }
            HStack(spacing: 8) {
                Text(formatter.temperatureShort(day.low))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(minWidth: 32, alignment: .trailing)
                bars(day).frame(height: 20)
                Text(formatter.temperatureShort(day.high))
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .frame(minWidth: 32, alignment: .trailing)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(sentence(day))
    }

    private var normalBar: some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.primary.opacity(0.14))
    }

    private func bars(_ day: ChartSeries.DailyPoint) -> some View {
        GeometryReader { geo in
            let span = span
            let x = { (value: Double) -> CGFloat in
                CGFloat((value - span.lowerBound) / (span.upperBound - span.lowerBound)) * geo.size.width
            }
            ZStack(alignment: .leading) {
                if let low = day.normal?.tMin, let high = day.normal?.tMax {
                    normalBar
                        .frame(width: max(4, x(high) - x(low)), height: 18)
                        .offset(x: x(low))
                }
                if let low = day.low, let high = day.high {
                    let width = max(6, x(high) - x(low))
                    Capsule()
                        .fill(LinearGradient(
                            colors: [Palette.cold, Palette.hot], startPoint: .leading, endPoint: .trailing))
                        .frame(width: width, height: 6)
                        .offset(x: min(x(low), geo.size.width - width))
                }
            }
            .frame(maxHeight: .infinity)
        }
    }

    private func sentence(_ day: ChartSeries.DailyPoint) -> String {
        var parts = [
            day.label(timeZone: timeZone),
            day.condition.label,
            "low \(formatter.temperatureShort(day.low)), high \(formatter.temperatureShort(day.high))",
        ]
        if let delta = DayComparison.delta(
            high: day.high, low: day.low, normalHigh: day.normal?.tMax, normalLow: day.normal?.tMin) {
            parts.append(DayComparison.phrase(delta: delta, formatter: formatter))
        }
        if let chance = day.probability, chance > 0 { parts.append("\(chance)% chance of rain") }
        return parts.joined(separator: ", ")
    }
}
