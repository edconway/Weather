import Foundation

/// The y-axis for minute-by-minute rain. The top is fixed at a downpour, so
/// drizzle stays low and two different hours can be compared by eye. Only rain
/// heavier than that stretches it. Charts draw it on a square-root scale, which
/// keeps light rain visible under a 10 mm/h ceiling.
public struct RainRateScale: Equatable, Sendable {
    /// Rates in mm/h.
    public static let moderateFrom = 2.5
    public static let heavyFrom = 7.5
    public static let downpour = 10.0

    public struct Band: Equatable, Sendable {
        public let name: String
        /// Where the label sits: the visual middle of the band.
        public let middle: Double
    }

    public let top: Double

    public init(peak: Double) {
        top = max(Self.downpour, peak)
    }

    public var bands: [Band] {
        [
            Band(name: "Light", middle: Self.middle(0, Self.moderateFrom)),
            Band(name: "Moderate", middle: Self.middle(Self.moderateFrom, Self.heavyFrom)),
            Band(name: "Heavy", middle: Self.middle(Self.heavyFrom, top)),
        ]
    }

    private static func middle(_ low: Double, _ high: Double) -> Double {
        let root = (low.squareRoot() + high.squareRoot()) / 2
        return root * root
    }
}
