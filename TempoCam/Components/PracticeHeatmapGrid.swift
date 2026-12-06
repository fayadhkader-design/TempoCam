import SwiftUI

struct PracticeHeatmapGrid: View {
    let cells: [HeatmapDayCell]
    let weeks: Int

    init(cells: [HeatmapDayCell], weeks: Int = 12) {
        self.cells = cells
        self.weeks = max(4, weeks)
    }

    private var columns: [[HeatmapDayCell]] {
        let totalExpected = weeks * 7
        let slice = Array(cells.suffix(totalExpected))
        var result: [[HeatmapDayCell]] = []
        var index = 0
        while index < slice.count {
            let end = min(index + 7, slice.count)
            result.append(Array(slice[index..<end]))
            index = end
        }
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: TempoTheme.Spacing.sm) {
            GeometryReader { geo in
                let gap: CGFloat = 4
                let colCount = max(1, columns.count)
                let cellSize = max(8, floor((geo.size.width - CGFloat(colCount - 1) * gap) / CGFloat(colCount)))

                HStack(alignment: .top, spacing: gap) {
                    ForEach(Array(columns.enumerated()), id: \.offset) { _, week in
                        VStack(spacing: gap) {
                            ForEach(week) { day in
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(TempoTheme.heatmapCell(level: day.intensityLevel))
                                    .frame(width: cellSize, height: cellSize)
                                    .accessibilityLabel(accessibilityLabel(for: day))
                            }
                        }
                    }
                }
            }
            .frame(height: 112)

            HStack {
                Text("12 weeks")
                    .font(TempoType.caption)
                    .foregroundStyle(TempoTheme.textTertiary)

                Spacer()

                HStack(spacing: 4) {
                    Text("Less")
                        .font(TempoType.caption)
                        .foregroundStyle(TempoTheme.textTertiary)

                    ForEach(0..<5, id: \.self) { level in
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(TempoTheme.heatmapCell(level: level))
                            .frame(width: 9, height: 9)
                    }

                    Text("More")
                        .font(TempoType.caption)
                        .foregroundStyle(TempoTheme.textTertiary)
                }
            }
        }
    }

    private func accessibilityLabel(for day: HeatmapDayCell) -> String {
        let dateText = day.date.formatted(.dateTime.month(.abbreviated).day())
        let mins = Int(day.activeMinutes.rounded())
        return "\(dateText), \(mins) active minutes"
    }
}
