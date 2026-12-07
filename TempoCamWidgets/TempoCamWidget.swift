import SwiftUI
import UIKit
import WidgetKit

private enum WidgetPalette {
    static func adaptive(light: UIColor, dark: UIColor) -> Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? dark : light
        })
    }

    static let canvas = adaptive(
        light: UIColor(red: 0.969, green: 0.961, blue: 0.941, alpha: 1.0), // #F7F5F0 warm paper
        dark: UIColor(red: 0.082, green: 0.082, blue: 0.090, alpha: 1.0)   // #151517 obsidian
    )

    static let textPrimary = adaptive(
        light: UIColor(red: 0.078, green: 0.078, blue: 0.075, alpha: 1.0),
        dark: UIColor(red: 0.957, green: 0.949, blue: 0.925, alpha: 1.0)
    )

    static let textSecondary = adaptive(
        light: UIColor(red: 0.420, green: 0.408, blue: 0.388, alpha: 1.0),
        dark: UIColor(red: 0.620, green: 0.616, blue: 0.600, alpha: 1.0)
    )

    static let accent = adaptive(
        light: UIColor(red: 0.839, green: 0.239, blue: 0.165, alpha: 1.0), // #D63D2A Studio Vermilion
        dark: UIColor(red: 0.941, green: 0.322, blue: 0.243, alpha: 1.0)   // #F0523E
    )

    static let emptyTile = adaptive(
        light: UIColor(red: 0.902, green: 0.886, blue: 0.855, alpha: 1.0),
        dark: UIColor(red: 0.145, green: 0.145, blue: 0.160, alpha: 1.0)
    )

    static func heatmapColor(level: Int) -> Color {
        switch level {
        case 1: return accent.opacity(0.28)
        case 2: return accent.opacity(0.52)
        case 3: return accent.opacity(0.76)
        case 4...: return accent
        default: return emptyTile
        }
    }
}

struct PracticeHeatmapEntry: TimelineEntry {
    let date: Date
    let snapshot: TempoWidgetSnapshot
}

struct PracticeHeatmapProvider: TimelineProvider {
    func placeholder(in context: Context) -> PracticeHeatmapEntry {
        PracticeHeatmapEntry(date: .now, snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (PracticeHeatmapEntry) -> Void) {
        let snapshot = context.isPreview ? .placeholder : (WidgetSnapshotStore.load() ?? .placeholder)
        completion(PracticeHeatmapEntry(date: .now, snapshot: snapshot))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PracticeHeatmapEntry>) -> Void) {
        let now = Date.now
        let snapshot = WidgetSnapshotStore.load() ?? TempoWidgetSnapshot(
            currentStreakDays: 0,
            totalActiveMinutes: 0,
            activeMinutesToday: 0,
            activePieceTitle: "Start Practicing",
            activePieceDay: 1,
            heatmapLevels: [],
            updatedAt: now
        )
        let entry = PracticeHeatmapEntry(date: now, snapshot: snapshot)

        // Refresh every 30 minutes or at next midnight so streaks stay current
        let thirtyMins = Calendar.current.date(byAdding: .minute, value: 30, to: now) ?? now.addingTimeInterval(1800)
        let nextMidnight = Calendar.current.nextDate(
            after: now,
            matching: DateComponents(hour: 0, minute: 1),
            matchingPolicy: .nextTime
        ) ?? thirtyMins
        let nextUpdate = min(thirtyMins, nextMidnight)

        completion(Timeline(entries: [entry], policy: .after(nextUpdate)))
    }
}

struct PracticeHeatmapWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: PracticeHeatmapEntry

    var body: some View {
        Group {
            switch family {
            case .systemMedium:
                mediumView
            default:
                smallView
            }
        }
        .widgetURL(TempoWidgetConstants.practiceDeepLinkURL)
        .containerBackground(WidgetPalette.canvas, for: .widget)
    }

    private var smallView: some View {
        let s = entry.snapshot
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Circle()
                    .fill(WidgetPalette.accent)
                    .frame(width: 7, height: 7)
                    .offset(y: -1)

                Text("\(s.currentStreakDays)d")
                    .font(.system(size: 16, weight: .bold).monospacedDigit())
                    .foregroundStyle(WidgetPalette.textPrimary)

                Spacer(minLength: 4)

                Text(s.formattedTotalDuration)
                    .font(.caption2.weight(.medium).monospacedDigit())
                    .foregroundStyle(WidgetPalette.textSecondary)
            }

            WidgetHeatmapGrid(
                levels: s.trailingLevels(days: TempoWidgetConstants.compactHeatmapDays),
                weeks: 6,
                spacing: 3,
                cornerRadius: 2.5
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack(spacing: 4) {
                Text(s.activePieceTitle.isEmpty ? "Practice" : s.activePieceTitle)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(WidgetPalette.textPrimary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                Text("Day \(s.activePieceDay)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(WidgetPalette.textSecondary)
            }
        }
        .padding(2)
    }

    private var mediumView: some View {
        let s = entry.snapshot
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 6) {
                Circle()
                    .fill(WidgetPalette.accent)
                    .frame(width: 7, height: 7)

                Text(s.currentStreakDays == 0 ? "Practice Streak" : "\(s.currentStreakDays) day streak")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(WidgetPalette.textPrimary)

                Text("· \(s.formattedTotalDuration)")
                    .font(.caption.weight(.medium).monospacedDigit())
                    .foregroundStyle(WidgetPalette.textSecondary)

                Spacer(minLength: 6)

                HStack(spacing: 4) {
                    Circle()
                        .fill(Color.white)
                        .frame(width: 5, height: 5)
                    Text("Practice")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(Capsule().fill(WidgetPalette.accent))
            }

            WidgetHeatmapGrid(
                levels: s.trailingLevels(days: TempoWidgetConstants.totalHeatmapDays),
                weeks: 12,
                spacing: 3,
                cornerRadius: 2.5
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack {
                Text("\(s.activePieceTitle.isEmpty ? "TempoCam" : s.activePieceTitle) · Day \(s.activePieceDay)")
                    .font(.caption.weight(.medium).monospacedDigit())
                    .foregroundStyle(WidgetPalette.textPrimary)
                    .lineLimit(1)

                Spacer()

                Text(s.activeMinutesToday > 0 ? "\(s.activeMinutesToday)m today" : "Tap to record")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(WidgetPalette.textSecondary)
            }
        }
        .padding(2)
    }
}

private struct WidgetHeatmapGrid: View {
    let levels: [Int]
    let weeks: Int
    let spacing: CGFloat
    let cornerRadius: CGFloat

    private var columns: [[Int]] {
        let normalized = TempoWidgetSnapshot.normalizedLevels(levels, count: weeks * 7)
        return stride(from: 0, to: normalized.count, by: 7).map { idx in
            Array(normalized[idx..<min(idx + 7, normalized.count)])
        }
    }

    var body: some View {
        HStack(spacing: spacing) {
            ForEach(Array(columns.enumerated()), id: \.offset) { _, week in
                VStack(spacing: spacing) {
                    ForEach(Array(week.enumerated()), id: \.offset) { _, level in
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(WidgetPalette.heatmapColor(level: level))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
    }
}

struct PracticeHeatmapWidget: Widget {
    let kind: String = TempoWidgetConstants.widgetKind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: PracticeHeatmapProvider()) { entry in
            PracticeHeatmapWidgetView(entry: entry)
        }
        .configurationDisplayName("Practice Heatmap")
        .description("Track your daily practice streak and launch straight into the camera.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct TempoCamWidgetBundle: WidgetBundle {
    var body: some Widget {
        PracticeHeatmapWidget()
    }
}
