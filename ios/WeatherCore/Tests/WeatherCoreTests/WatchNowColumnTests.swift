import CoreGraphics
import XCTest
import WeatherCore

final class WatchNowColumnTests: XCTestCase {
    /// Glass widths in points: 40, 41, 42 (Series 10), 44, 45, 46, 49mm.
    private let glasses: [CGFloat] = [162, 176, 187, 184, 198, 208, 205]

    func testColumnFitsInsideEveryGlass() {
        for glass in glasses {
            let column = WatchNowColumn(
                reportedWidth: glass, screenWidth: glass, safeLeading: 0.5, safeTrailing: 0.5)
            XCTAssertLessThanOrEqual(column.outer, glass)
            XCTAssertEqual(column.leading + column.content + column.trailing, column.outer, accuracy: 0.01)
            XCTAssertGreaterThan(column.leading, 0)
            XCTAssertGreaterThan(column.trailing, column.leading, "the page dots take the trailing side")
            XCTAssertLessThan(column.content, glass)
            XCTAssertGreaterThan(column.content, 100)
        }
    }

    func testLargerWatchesGetAWiderColumn() {
        let small = WatchNowColumn(reportedWidth: 162, screenWidth: 162, safeLeading: 0, safeTrailing: 0)
        let series10 = WatchNowColumn(reportedWidth: 187, screenWidth: 187, safeLeading: 0, safeTrailing: 0)
        let large = WatchNowColumn(reportedWidth: 208, screenWidth: 208, safeLeading: 0, safeTrailing: 0)
        XCTAssertLessThan(small.content, series10.content)
        XCTAssertLessThan(series10.content, large.content)
    }

    func testAReportedWidthPastTheGlassIsClamped() {
        let column = WatchNowColumn(
            reportedWidth: 374, screenWidth: 187, safeLeading: 0, safeTrailing: 0)
        XCTAssertEqual(column.outer, 187)
        XCTAssertLessThan(column.content, 187)
    }

    func testSafeAreaThatAlreadyHoldsTheDotsIsNotInsetTwice() {
        let column = WatchNowColumn(
            reportedWidth: 166, screenWidth: 187, safeLeading: 1, safeTrailing: 20)
        XCTAssertEqual(column.trailing, column.leading)
        XCTAssertLessThanOrEqual(column.outer, 187)
    }
}
