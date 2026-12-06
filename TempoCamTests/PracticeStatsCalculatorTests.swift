import XCTest
@testable import TempoCam

final class PracticeStatsCalculatorTests: XCTestCase {
    func testComputesStreakAndActiveRatio() {
        let cal = Calendar(identifier: .gregorian)
        let ref = cal.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 18))!

        let inputs: [SessionMetricInput] = [
            SessionMetricInput(date: ref, activeSeconds: 1200, totalSeconds: 1500),
            SessionMetricInput(date: cal.date(byAdding: .day, value: -1, to: ref)!, activeSeconds: 900, totalSeconds: 1000),
            SessionMetricInput(date: cal.date(byAdding: .day, value: -2, to: ref)!, activeSeconds: 600, totalSeconds: 900),
            SessionMetricInput(date: cal.date(byAdding: .day, value: -5, to: ref)!, activeSeconds: 1800, totalSeconds: 2000),
        ]

        let summary = PracticeStatsCalculator.computeSummary(sessions: inputs, referenceDate: ref, calendar: cal)
        XCTAssertEqual(summary.currentStreakDays, 3)
        XCTAssertEqual(summary.longestStreakDays, 3)
        XCTAssertEqual(summary.sessionsThisWeek, 4)
        XCTAssertEqual(Int(summary.totalActiveMinutes.rounded()), 75)
        XCTAssertEqual(summary.averageActiveRatio, 4500.0 / 5400.0, accuracy: 0.001)
    }

    func testBuildsFixedLengthHeatmapWithIntensityLevels() {
        let cal = Calendar(identifier: .gregorian)
        let ref = cal.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 12))!
        let inputs = [
            SessionMetricInput(date: ref, activeSeconds: 65 * 60, totalSeconds: 70 * 60)
        ]

        let grid = PracticeStatsCalculator.buildHeatmap(sessions: inputs, days: 84, referenceDate: ref, calendar: cal)
        XCTAssertEqual(grid.count, 84)
        XCTAssertEqual(grid.last?.intensityLevel, 4)
        XCTAssertEqual(grid.first?.intensityLevel, 0)
    }

    func testClockAndDurationFormatting() {
        XCTAssertEqual(PracticeStatsCalculator.formatClock(0), "00:00")
        XCTAssertEqual(PracticeStatsCalculator.formatClock(252), "04:12")
        XCTAssertEqual(PracticeStatsCalculator.formatClock(3665), "1:01:05")
        XCTAssertEqual(PracticeStatsCalculator.formatDurationShort(45 * 60), "45m")
        XCTAssertEqual(PracticeStatsCalculator.formatDurationShort(150 * 60), "2.5h")
    }
}
