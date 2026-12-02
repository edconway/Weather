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
}
