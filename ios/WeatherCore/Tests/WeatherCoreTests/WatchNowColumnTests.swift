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

    func testSpareHeightIsSpreadBetweenRows() {
        // A 42mm glass has room under a block that already fits a 40mm page.
        // The measured content is 122 of rows plus four minimum gaps.
        let gap = WatchNowColumn.spreadGap(contentHeight: 126, containerHeight: 170, gaps: 4, minimum: 1)
        XCTAssertEqual(gap, 12, accuracy: 0.01)
        let used = 122 + gap * 4
        XCTAssertEqual(used, 170, accuracy: 0.01)
    }

    func testLondonSitsJustUnderTheClockOn42mm() {
        // A 50/32 safe area is the letterbox. London still starts just under the time.
        let span = WatchVerticalSpan(
            reportedHeight: 223, screenHeight: 223, safeTop: 50, safeBottom: 32)
        XCTAssertEqual(span.top, 30, accuracy: 0.01)
        XCTAssertEqual(span.bottom, 12, accuracy: 0.01)
        XCTAssertEqual(span.top + span.content + span.bottom, 223, accuracy: 0.01)
    }

    func testFortySixKeepsTheSunInsideTheCurve() {
        let small = WatchVerticalSpan(
            reportedHeight: 223, screenHeight: 223, safeTop: 0, safeBottom: 0)
        let large = WatchVerticalSpan(
            reportedHeight: 248, screenHeight: 248, safeTop: 0, safeBottom: 0)
        // 8px at 2x is 4pt. The taller glass keeps at least that much extra.
        XCTAssertGreaterThanOrEqual(large.bottom, small.bottom + 4)
        XCTAssertEqual(large.top + large.content + large.bottom, 248, accuracy: 0.01)
    }

    func testAnAlreadyInsetReaderDoesNotAddTheClockAgain() {
        let span = WatchVerticalSpan(
            reportedHeight: 155, screenHeight: 223, safeTop: 34, safeBottom: 20)
        XCTAssertEqual(span.top, 0, accuracy: 0.01)
        XCTAssertEqual(span.bottom, 0, accuracy: 0.01)
        XCTAssertEqual(span.content, 155, accuracy: 0.01)
    }

    func testAStackTallerThanTheGlassKeepsTheMinimumGap() {
        let gap = WatchNowColumn.spreadGap(contentHeight: 180, containerHeight: 141, gaps: 4, minimum: 1)
        XCTAssertEqual(gap, 1, accuracy: 0.01)
    }

    func testSafeAreaThatAlreadyHoldsTheDotsIsNotInsetTwice() {
        let column = WatchNowColumn(
            reportedWidth: 166, screenWidth: 187, safeLeading: 1, safeTrailing: 20)
        XCTAssertEqual(column.trailing, column.leading)
        XCTAssertLessThanOrEqual(column.outer, 187)
    }
}
