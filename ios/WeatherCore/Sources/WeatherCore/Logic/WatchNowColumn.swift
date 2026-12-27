import CoreGraphics
import Foundation

/// The Now page column. A vertical watch page is offered the full glass, and
/// that rectangle includes the rounded corners and the page-indicator column.
/// The stack is laid out in the width that is left, and never wider than the glass.
public struct WatchNowColumn: Equatable, Sendable {
    public var outer: CGFloat
    public var leading: CGFloat
    public var trailing: CGFloat
    public var content: CGFloat

    public init(reportedWidth: CGFloat, screenWidth: CGFloat, safeLeading: CGFloat, safeTrailing: CGFloat) {
        let screen = max(screenWidth, 1)
        let reported = max(reportedWidth, 1)
        // A reader can be handed a width wider than the glass. Never lay out past it.
        outer = min(reported, screen)
        let fillsGlass = reported + safeLeading + safeTrailing >= screen - 2
        let dotsAlreadyReserved = safeTrailing > safeLeading + 4
        if fillsGlass {
            leading = Self.cornerInset(screenWidth: screen)
            trailing = leading + (dotsAlreadyReserved ? 0 : Self.indicatorInset(screenWidth: screen))
        } else {
            leading = 0
            trailing = dotsAlreadyReserved ? 0 : Self.indicatorInset(screenWidth: screen)
        }
        let used = leading + trailing
        if used > outer - 80 {
            let spare = max(0, outer - 80)
            let scale = used > 0 ? spare / used : 0
            leading *= scale
            trailing *= scale
        }
        content = max(1, outer - leading - trailing)
    }

    /// Margin that keeps text off the rounded corners, on every current size.
    public static func cornerInset(screenWidth: CGFloat) -> CGFloat {
        switch screenWidth {
        case ..<170: return 14 // 40mm, 162pt
        case ..<190: return 15 // 41mm, 42mm, 44mm
        case ..<206: return 16 // 45mm, 49mm
        default: return 17 // 46mm
        }
    }

    /// Trailing column for the vertical page dots. They sit on the glass and
    /// are not part of the safe area.
    public static func indicatorInset(screenWidth: CGFloat) -> CGFloat {
        screenWidth >= 200 ? 14 : 12
    }

    /// Space between rows when a stack is shorter than the glass. The extra
    /// height is shared across the gaps, so the first row stays at the top and
    /// the last row sits at the bottom. A stack that is already too tall keeps
    /// `minimum` and scrolls instead of overflowing.
    public static func spreadGap(
        contentHeight: CGFloat,
        containerHeight: CGFloat,
        gaps: Int,
        minimum: CGFloat
    ) -> CGFloat {
        guard gaps > 0 else { return 0 }
        let extra = containerHeight - contentHeight
        guard extra > 0 else { return minimum }
        return minimum + extra / CGFloat(gaps)
    }
}

/// Where the Now page's rows sit vertically, measured from the glass.
/// London starts just under the time. The stats sit at the bottom of the
/// area the rounded corner still contains, and the spare height is the gap
/// between the rows. A large safe area is not used: on a watchOS 10 build
/// that area is the letterbox, which left 22pt under the clock and 32pt
/// under the stats.
public struct WatchVerticalSpan: Equatable, Sendable {
    public var top: CGFloat
    public var bottom: CGFloat
    public var content: CGFloat

    public init(reportedHeight: CGFloat, screenHeight: CGFloat, safeTop: CGFloat, safeBottom: CGFloat) {
        let screen = max(screenHeight, 1)
        let reported = max(reportedHeight, 1)
        let clock = Self.underTheClock(screenHeight: screen)
        let curve = Self.aboveTheCurve(screenHeight: screen)
        let coversGlass = reported + 2 >= screen
        if coversGlass {
            top = clock
            bottom = curve
        } else {
            // The reader already starts below the glass. Only add the part of
            // the clock and curve clearance it has not already applied.
            top = max(0, clock - max(safeTop, 0))
            bottom = max(0, curve - max(safeBottom, 0))
        }
        let limit = min(reported, screen)
        let used = top + bottom
        if used > limit - 80 {
            let spare = max(0, limit - 80)
            let scale = used > 0 ? spare / used : 0
            top *= scale
            bottom *= scale
        }
        content = max(1, limit - top - bottom)
    }

    /// Top of London. The time ends just above this.
    public static func underTheClock(screenHeight: CGFloat) -> CGFloat {
        screenHeight < 240 ? 30 : 32
    }

    /// Bottom of the stats row. The 46mm sun was crossing the corner by 8px,
    /// so the taller glasses keep an extra 4pt inside the curve.
    public static func aboveTheCurve(screenHeight: CGFloat) -> CGFloat {
        switch screenHeight {
        case ..<210: return 14 // 40mm
        case ..<240: return 12 // 41mm, 42mm, 44mm
        default: return 16 // 45mm, 46mm, 49mm
        }
    }
}
