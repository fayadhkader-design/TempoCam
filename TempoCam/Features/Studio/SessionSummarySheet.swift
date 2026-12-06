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
    let onSave: (Int, String) -> Void
    let onDiscard: () -> Void

    @State private var bpm: Int
    @State private var note: String = ""

    init(
        piece: PracticePiece,
        draft: SessionDraftSummary,
        onSave: @escaping (Int, String) -> Void,
        onDiscard: @escaping () -> Void
    ) {
        self.piece = piece
        self.draft = draft
        self.onSave = onSave
        self.onDiscard = onDiscard
        _bpm = State(initialValue: draft.bpm)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: TempoTheme.Spacing.md) {
                        Text("\(piece.title) · Day \(draft.dayNumber)")
                            .font(TempoType.sectionTitle)
                            .foregroundStyle(TempoTheme.textPrimary)

                        HStack(spacing: TempoTheme.Spacing.lg) {
                            metric("Active", value: PracticeStatsCalculator.formatClock(draft.activeSeconds))
                            metric("Playing", value: "\(Int((draft.activeRatio * 100).rounded()))%")
                            if let acc = draft.intonationAccuracy {
                                metric("In tune", value: "\(Int((acc * 100).rounded()))%")
                            }
                        }
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(TempoTheme.surface)
                }

                Section("Log tempo") {
                    TactileBPMDial(bpm: $bpm)
                        .padding(.vertical, 4)
                        .listRowBackground(TempoTheme.surface)
                }

                Section("Session note") {
                    TextField("What felt cleaner today?", text: $note)
                        .font(TempoType.body)
                        .listRowBackground(TempoTheme.surface)
                }

                Section {
                    Button {
                        onSave(bpm, note.trimmingCharacters(in: .whitespacesAndNewlines))
                    } label: {
                        Text(draft.takeRelativePath != nil ? "Save Take & Session" : "Save Session")
                            .font(TempoType.rowTitle)
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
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
            .navigationTitle("Session Complete")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Discard", role: .destructive) {
                        onDiscard()
                    }
                }
            }
        }
    }

    private func metric(_ label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(TempoType.metricValue)
                .foregroundStyle(TempoTheme.textPrimary)
            Text(label)
                .font(TempoType.caption)
                .foregroundStyle(TempoTheme.textSecondary)
        }
    }
}
