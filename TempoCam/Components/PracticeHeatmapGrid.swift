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
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 4) {
                ForEach(Array(columns.enumerated()), id: \.offset) { _, week in
                    VStack(spacing: 4) {
                        ForEach(week) { day in
                            RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                .fill(TempoTheme.heatmapCell(level: day.intensityLevel))
                                .aspectRatio(1, contentMode: .fit)
                                .accessibilityLabel(accessibilityLabel(for: day))
                        }
                    }
                }
            }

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
