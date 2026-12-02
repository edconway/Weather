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

/// Where the Now page's rows sit vertically. A reader that covers the whole
/// glass includes the clock and the bottom curve, so the rows use the band
/// between those. A reader that is already inside that band fills the height
/// it was given.
public struct WatchVerticalSpan: Equatable, Sendable {
    public var top: CGFloat
    public var bottom: CGFloat
    public var content: CGFloat

    public init(reportedHeight: CGFloat, screenHeight: CGFloat, safeTop: CGFloat, safeBottom: CGFloat) {
        let screen = max(screenHeight, 1)
        let reported = max(reportedHeight, 1)
        let coversGlass = reported + 2 >= screen
        if coversGlass {
            top = safeTop >= 8 ? safeTop : Self.fallbackTop(screenHeight: screen)
            bottom = safeBottom >= 8 ? safeBottom : Self.fallbackBottom(screenHeight: screen)
        } else {
            top = 0
            bottom = 0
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

    /// Just under the clock when the system did not report a top inset.
    public static func fallbackTop(screenHeight: CGFloat) -> CGFloat {
        switch screenHeight {
        case ..<200: return 28 // 40mm
        case ..<230: return 32 // 41mm, 42mm, 44mm
        default: return 34
        }
    }

    /// Clears the bottom curve without leaving a band under the stats.
    /// A 40mm watch's bottom inset is 28pt; shorter than that clips the stats.
    public static func fallbackBottom(screenHeight: CGFloat) -> CGFloat {
        switch screenHeight {
        case ..<200: return 28 // 40mm
        case ..<230: return 22
        default: return 24
        }
    }
}
