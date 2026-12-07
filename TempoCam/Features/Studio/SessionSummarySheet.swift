import SwiftUI

struct SessionDraftSummary: Identifiable, Sendable {
    let id = UUID()
    let mode: StudioCaptureMode
    let dayNumber: Int
    let totalSeconds: TimeInterval
    let activeSeconds: TimeInterval
    let bpm: Int
    let intonationAccuracy: Double?
    let takeRelativePath: String?
    let timelapseRelativePath: String?
    let wasClapTriggered: Bool

    var activeRatio: Double {
        guard totalSeconds > 0 else { return 0 }
        return min(1.0, activeSeconds / totalSeconds)
    }
}

struct SessionSummarySheet: View {
    let piece: PracticePiece
    let draft: SessionDraftSummary
    let onSave: (String) -> Void
    let onDiscard: () -> Void

    @State private var note: String = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: TempoTheme.Spacing.md) {
                        Text("\(piece.title) · Day \(draft.dayNumber)")
                            .font(TempoType.sectionTitle)
                            .foregroundStyle(TempoTheme.textPrimary)

                        HStack(spacing: TempoTheme.Spacing.lg) {
                            metric("Practiced", value: PracticeStatsCalculator.formatClock(draft.activeSeconds))
                            if let acc = draft.intonationAccuracy {
                                metric("In tune", value: "\(Int((acc * 100).rounded()))%")
                            }
                        }
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(TempoTheme.surface)
                }

                Section {
                    TextField("Optional note", text: $note)
                        .font(TempoType.body)
                        .listRowBackground(TempoTheme.surface)
                }

                Section {
                    Button {
                        onSave(note.trimmingCharacters(in: .whitespacesAndNewlines))
                    } label: {
                        Text(draft.takeRelativePath != nil ? "Save Clip" : "Save Session")
                            .font(TempoType.rowTitle.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .background(
                                RoundedRectangle(cornerRadius: TempoTheme.Radius.md, style: .continuous)
                                    .fill(TempoTheme.accent)
                            )
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                    .listRowBackground(Color.clear)
                }
            }
            .scrollContentBackground(.hidden)
            .background(TempoTheme.canvas)
            .navigationTitle("Nice work")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Discard", role: .destructive) {
                        onDiscard()
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func metric(_ label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(TempoType.clockHero)
                .foregroundStyle(TempoTheme.textPrimary)
            Text(label)
                .font(TempoType.caption)
                .foregroundStyle(TempoTheme.textSecondary)
        }
    }
}
