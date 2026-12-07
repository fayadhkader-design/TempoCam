import Foundation
#if canImport(WidgetKit)
import WidgetKit
#endif

enum TempoWidgetConstants {
    static let appGroupID = "group.com.fayadhkader.tempocam"
    static let snapshotKey = "tempocam.widget.snapshot.v1"
    static let widgetKind = "com.fayadhkader.tempocam.heatmap"
    static let practiceDeepLinkURL = URL(string: "tempocam://practice")!
    static let totalHeatmapDays = 84
    static let compactHeatmapDays = 42
}

struct TempoWidgetSnapshot: Codable, Sendable, Equatable {
    let currentStreakDays: Int
    let totalActiveMinutes: Int
    let activeMinutesToday: Int
    let activePieceTitle: String
    let activePieceDay: Int
    /// Chronological daily intensity levels (0...4) ending today. Normalized to 84 entries (12 weeks).
    let heatmapLevels: [Int]
    let updatedAt: Date

    init(
        currentStreakDays: Int,
        totalActiveMinutes: Int,
        activeMinutesToday: Int,
        activePieceTitle: String,
        activePieceDay: Int,
        heatmapLevels: [Int],
        updatedAt: Date = .now
    ) {
        self.currentStreakDays = max(0, currentStreakDays)
        self.totalActiveMinutes = max(0, totalActiveMinutes)
        self.activeMinutesToday = max(0, activeMinutesToday)
        self.activePieceTitle = activePieceTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        self.activePieceDay = max(1, activePieceDay)
        self.heatmapLevels = Self.normalizedLevels(heatmapLevels, count: TempoWidgetConstants.totalHeatmapDays)
        self.updatedAt = updatedAt
    }

    var formattedTotalDuration: String {
        if totalActiveMinutes < 60 {
            return "\(totalActiveMinutes)m"
        }
        let hours = Double(totalActiveMinutes) / 60.0
        if hours < 10 {
            return String(format: "%.1fh", hours)
        }
        return "\(Int(hours.rounded()))h"
    }

    func trailingLevels(days: Int) -> [Int] {
        Self.normalizedLevels(heatmapLevels, count: max(7, days))
    }

    static func normalizedLevels(_ levels: [Int], count: Int) -> [Int] {
        let clamped = levels.map { min(max(0, $0), 4) }
        if clamped.count >= count {
            return Array(clamped.suffix(count))
        }
        return Array(repeating: 0, count: count - clamped.count) + clamped
    }

    static let placeholder = TempoWidgetSnapshot(
        currentStreakDays: 5,
        totalActiveMinutes: 145,
        activeMinutesToday: 24,
        activePieceTitle: "Neon",
        activePieceDay: 14,
        heatmapLevels: [
            0, 1, 0, 2, 1, 0, 0,
            1, 2, 0, 1, 3, 2, 1,
            0, 1, 2, 2, 0, 1, 2,
            2, 1, 0, 3, 2, 1, 0,
            1, 2, 3, 1, 2, 0, 1,
            0, 2, 1, 3, 2, 2, 1,
            1, 0, 2, 2, 1, 3, 2,
            2, 1, 1, 0, 2, 3, 2,
            1, 2, 2, 3, 1, 0, 2,
            2, 3, 1, 2, 2, 1, 3,
            1, 2, 3, 2, 1, 2, 2,
            0, 1, 2, 3, 2, 4, 3,
        ],
        updatedAt: .now
    )
}

enum WidgetSnapshotStore {
    static func sharedDefaults(suiteName: String = TempoWidgetConstants.appGroupID) -> UserDefaults {
        UserDefaults(suiteName: suiteName) ?? .standard
    }

    static func save(_ snapshot: TempoWidgetSnapshot, defaults: UserDefaults? = nil, reloadTimelines: Bool = true) {
        let store = defaults ?? sharedDefaults()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(snapshot) {
            store.set(data, forKey: TempoWidgetConstants.snapshotKey)
        }
        if reloadTimelines {
            #if canImport(WidgetKit)
            WidgetCenter.shared.reloadAllTimelines()
            #endif
        }
    }

    static func load(defaults: UserDefaults? = nil) -> TempoWidgetSnapshot? {
        let store = defaults ?? sharedDefaults()
        guard let data = store.data(forKey: TempoWidgetConstants.snapshotKey) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(TempoWidgetSnapshot.self, from: data)
    }
}
