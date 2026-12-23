import Foundation

/// A whole day against its normal: the middle of the day's range less the
/// middle of the normal range, in °C. The same definition as
/// `AnomalyEngine.temperature`, so a chart and the headline cannot disagree
/// by comparing a high with an average.
public enum DayComparison {
    public static func delta(
        high: Double?, low: Double?, normalHigh: Double?, normalLow: Double?
    ) -> Double? {
        guard let high, let low, let normalHigh, let normalLow else { return nil }
        return (high + low) / 2 - (normalHigh + normalLow) / 2
    }

    /// `2° warmer than normal` / `near normal`.
    public static func phrase(delta: Double, formatter: UnitFormatter) -> String {
        guard abs(delta) > 0.5 else { return "near normal" }
        return "\(formatter.temperatureDeltaShort(delta)) \(delta > 0 ? "warmer" : "colder") than normal"
    }
}
