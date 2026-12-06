import Foundation

struct HeatmapDayCell: Identifiable, Hashable, Sendable {
    let date: Date
    let activeMinutes: Double
    let intensityLevel: Int // 0...4

    var id: Date { date }
}

struct PracticeSummarySnapshot: Sendable, Equatable {
    let currentStreakDays: Int
    let longestStreakDays: Int
    let totalActiveMinutes: Double
    let averageActiveRatio: Double
    let sessionsThisWeek: Int
    let activeMinutesToday: Double
}

struct SessionMetricInput: Sendable {
    let date: Date
    let activeSeconds: TimeInterval
    let totalSeconds: TimeInterval
}

enum PracticeStatsCalculator {
    static func intensityLevel(forActiveMinutes minutes: Double) -> Int {
        switch minutes {
        case ..<1: return 0
        case 1..<15: return 1
        case 15..<30: return 2
        case 30..<60: return 3
        default: return 4
        }
    }

    static func buildHeatmap(
        sessions: [SessionMetricInput],
        days: Int = 84,
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> [HeatmapDayCell] {
        let clampedDays = max(7, days)
        let todayStart = calendar.startOfDay(for: referenceDate)

        var minutesByDay: [Date: Double] = [:]
        for session in sessions {
            let day = calendar.startOfDay(for: session.date)
            minutesByDay[day, default: 0] += max(0, session.activeSeconds) / 60.0
        }

        return (0..<clampedDays).reversed().compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: -offset, to: todayStart) else {
                return nil
            }
            let mins = minutesByDay[date, default: 0]
            return HeatmapDayCell(
                date: date,
                activeMinutes: mins,
                intensityLevel: intensityLevel(forActiveMinutes: mins)
            )
        }
    }

    static func computeSummary(
        sessions: [SessionMetricInput],
        referenceDate: Date = .now,
        calendar: Calendar = .current
    ) -> PracticeSummarySnapshot {
        let todayStart = calendar.startOfDay(for: referenceDate)
        var activeMinutesByDay: [Date: Double] = [:]

        var totalActiveSeconds: TimeInterval = 0
        var totalElapsedSeconds: TimeInterval = 0
        var sessionsThisWeek = 0

        let weekStart = calendar.date(byAdding: .day, value: -6, to: todayStart) ?? todayStart

        for session in sessions {
            let day = calendar.startOfDay(for: session.date)
            let clampedActive = max(0, session.activeSeconds)
            let clampedTotal = max(clampedActive, session.totalSeconds)
            activeMinutesByDay[day, default: 0] += clampedActive / 60.0
            totalActiveSeconds += clampedActive
            totalElapsedSeconds += clampedTotal

            if day >= weekStart && day <= todayStart {
                sessionsThisWeek += 1
            }
        }

        let practicedDays = activeMinutesByDay
            .filter { $0.value >= 1.0 }
            .map(\.key)
            .sorted()

        let currentStreak = calculateCurrentStreak(
            practicedDays: Set(practicedDays),
            todayStart: todayStart,
            calendar: calendar
        )
        let longestStreak = calculateLongestStreak(
            sortedPracticedDays: practicedDays,
            calendar: calendar
        )

        let avgRatio = totalElapsedSeconds > 0
            ? min(1.0, totalActiveSeconds / totalElapsedSeconds)
            : 0

        return PracticeSummarySnapshot(
            currentStreakDays: currentStreak,
            longestStreakDays: longestStreak,
            totalActiveMinutes: totalActiveSeconds / 60.0,
            averageActiveRatio: avgRatio,
            sessionsThisWeek: sessionsThisWeek,
            activeMinutesToday: activeMinutesByDay[todayStart, default: 0]
        )
    }

    static func dayNumber(from startDate: Date, to targetDate: Date, calendar: Calendar = .current) -> Int {
        let start = calendar.startOfDay(for: startDate)
        let target = calendar.startOfDay(for: targetDate)
        let diff = calendar.dateComponents([.day], from: start, to: target).day ?? 0
        return max(1, diff + 1)
    }

    static func formatClock(_ seconds: TimeInterval) -> String {
        let clamped = max(0, Int(seconds.rounded(.down)))
        let hrs = clamped / 3600
        let mins = (clamped % 3600) / 60
        let secs = clamped % 60
        if hrs > 0 {
            return String(format: "%d:%02d:%02d", hrs, mins, secs)
        }
        return String(format: "%02d:%02d", mins, secs)
    }

    static func formatDurationShort(_ seconds: TimeInterval) -> String {
        let totalMinutes = max(0, Int((seconds / 60.0).rounded()))
        if totalMinutes < 60 {
            return "\(totalMinutes)m"
        }
        let hours = Double(totalMinutes) / 60.0
        if hours < 10 {
            return String(format: "%.1fh", hours)
        }
        return "\(Int(hours.rounded()))h"
    }

    private static func calculateCurrentStreak(
        practicedDays: Set<Date>,
        todayStart: Date,
        calendar: Calendar
    ) -> Int {
        guard !practicedDays.isEmpty else { return 0 }
        var cursor = todayStart
        if !practicedDays.contains(cursor) {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: todayStart),
                  practicedDays.contains(yesterday) else {
                return 0
            }
            cursor = yesterday
        }

        var streak = 0
        while practicedDays.contains(cursor) {
            streak += 1
            guard let prev = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = prev
        }
        return streak
    }

    private static func calculateLongestStreak(
        sortedPracticedDays: [Date],
        calendar: Calendar
    ) -> Int {
        guard !sortedPracticedDays.isEmpty else { return 0 }
        var longest = 1
        var current = 1
        for i in 1..<sortedPracticedDays.count {
            let prev = sortedPracticedDays[i - 1]
            let curr = sortedPracticedDays[i]
            if let expected = calendar.date(byAdding: .day, value: 1, to: prev),
               calendar.isDate(expected, inSameDayAs: curr) {
                current += 1
                longest = max(longest, current)
            } else {
                current = 1
            }
        }
        return longest
    }
}
