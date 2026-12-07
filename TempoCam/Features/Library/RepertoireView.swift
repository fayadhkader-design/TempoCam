import SwiftData
import SwiftUI

struct RepertoireView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(ProEntitlementManager.self) private var entitlement

    @Query(
        filter: #Predicate<PracticePiece> { !$0.isArchived },
        sort: \PracticePiece.createdAt,
        order: .reverse
    )
    private var pieces: [PracticePiece]

    @Query(sort: \PracticeSession.startedAt, order: .reverse)
    private var allSessions: [PracticeSession]

    @State private var showingNewPiece = false
    @State private var showingProSheet = false
    @State private var activeCameraPiece: PracticePiece?
    @State private var selectedPieceForDetail: PracticePiece?

    private var metricInputs: [SessionMetricInput] {
        allSessions.map {
            SessionMetricInput(
                date: $0.startedAt,
                activeSeconds: $0.activeSeconds,
                totalSeconds: $0.totalSeconds
            )
        }
    }

    private var summary: PracticeSummarySnapshot {
        PracticeStatsCalculator.computeSummary(sessions: metricInputs)
    }

    private var heatmapCells: [HeatmapDayCell] {
        PracticeStatsCalculator.buildHeatmap(sessions: metricInputs, days: 84)
    }

    var body: some View {
        NavigationStack {
            List {
                // Quiet editorial practice consistency band (Latent-inspired)
                Section {
                    VStack(alignment: .leading, spacing: TempoTheme.Spacing.md) {
                        HStack(alignment: .firstTextBaseline, spacing: TempoTheme.Spacing.lg) {
                            statColumn(
                                value: "\(summary.currentStreakDays)",
                                unit: summary.currentStreakDays == 1 ? "day" : "days",
                                label: "Streak"
                            )

                            statColumn(
                                value: PracticeStatsCalculator.formatDurationShort(summary.totalActiveMinutes * 60),
                                unit: nil,
                                label: "Active"
                            )

                            statColumn(
                                value: "\(Int((summary.averageActiveRatio * 100).rounded()))%",
                                unit: nil,
                                label: "Playing"
                            )

                            Spacer(minLength: 0)
                        }

                        PracticeHeatmapGrid(cells: heatmapCells, weeks: 12)
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(TempoTheme.surface)
                }

                // Active repertoire
                Section {
                    if pieces.isEmpty {
                        emptyRepertoireRow
                            .listRowBackground(TempoTheme.surface)
                    } else {
                        ForEach(pieces) { piece in
                            NavigationLink {
                                PieceDetailView(piece: piece)
                            } label: {
                                PieceRowView(piece: piece) {
                                    HapticsManager.tap()
                                    activeCameraPiece = piece
                                }
                            }
                            .listRowBackground(TempoTheme.surface)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    modelContext.delete(piece)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                } header: {
                    HStack {
                        Text("Pieces")
                            .font(TempoType.sectionTitle)
                            .foregroundStyle(TempoTheme.textPrimary)
                            .textCase(nil)

                        Spacer()

                        if !entitlement.isPro {
                            Text(pieces.count > AppConstants.StoreKit.freePieceLimit
                                 ? "Free plan"
                                 : "\(pieces.count) of \(AppConstants.StoreKit.freePieceLimit) free")
                                .font(TempoType.caption)
                                .foregroundStyle(TempoTheme.textTertiary)
                                .textCase(nil)
                        }
                    }
                    .padding(.bottom, 2)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(TempoTheme.canvas)
            .navigationTitle("TempoCam")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        HapticsManager.tap()
                        if entitlement.canCreatePiece(currentActiveCount: pieces.count) {
                            showingNewPiece = true
                        } else {
                            showingProSheet = true
                        }
                    } label: {
                        Image(systemName: "plus")
                            .font(.body.weight(.semibold))
                    }
                    .accessibilityLabel("Add piece")
                }
            }
            .sheet(isPresented: $showingNewPiece) {
                PieceEditorSheet()
            }
            .sheet(isPresented: $showingProSheet) {
                TempoCamProSheet(reason: "Track unlimited pieces alongside watermark-free reels.")
            }
            .fullScreenCover(item: $activeCameraPiece) { piece in
                StudioCameraView(piece: piece)
            }
        }
    }

    private func statColumn(value: String, unit: String?, label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(TempoType.metricValue)
                    .foregroundStyle(TempoTheme.textPrimary)
                if let unit {
                    Text(unit)
                        .font(TempoType.caption)
                        .foregroundStyle(TempoTheme.textSecondary)
                }
            }
            Text(label)
                .font(TempoType.caption)
                .foregroundStyle(TempoTheme.textTertiary)
        }
    }

    private var emptyRepertoireRow: some View {
        VStack(alignment: .leading, spacing: TempoTheme.Spacing.sm) {
            Text("No pieces yet")
                .font(TempoType.rowTitle)
                .foregroundStyle(TempoTheme.textPrimary)

            Text("Add the song, riff, or vocal piece you are learning to start logging Day 1 takes.")
                .font(TempoType.secondary)
                .foregroundStyle(TempoTheme.textSecondary)

            Button("Add first piece") {
                HapticsManager.tap()
                showingNewPiece = true
            }
            .font(TempoType.rowTitle)
            .foregroundStyle(TempoTheme.accent)
            .padding(.top, 4)
        }
        .padding(.vertical, 8)
    }
}

private struct PieceRowView: View {
    let piece: PracticePiece
    let onRecordTap: () -> Void

    var body: some View {
        HStack(spacing: 11) {
            Image(systemName: piece.instrument.symbolName)
                .font(.body.weight(.regular))
                .foregroundStyle(TempoTheme.textSecondary)
                .frame(width: 22, alignment: .center)

            VStack(alignment: .leading, spacing: 3) {
                Text(piece.title)
                    .font(TempoType.rowTitle)
                    .foregroundStyle(TempoTheme.textPrimary)
                    .lineLimit(1)

                HStack(spacing: 5) {
                    Text("Day \(piece.dayCountSinceStart)")
                    Text("·")
                    Text("\(piece.currentBPM) BPM")
                    if !piece.takes.isEmpty {
                        Text("·")
                        Text("\(piece.takes.count)t")
                    }
                }
                .font(TempoType.caption.monospacedDigit())
                .foregroundStyle(TempoTheme.textSecondary)
                .lineLimit(1)
            }
            .layoutPriority(1)

            Spacer(minLength: 6)

            Button(action: onRecordTap) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(TempoTheme.accent)
                        .frame(width: 7, height: 7)
                    Text("Rec")
                        .font(TempoType.caption.weight(.semibold))
                        .foregroundStyle(TempoTheme.textPrimary)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(
                    Capsule(style: .continuous)
                        .fill(TempoTheme.surfaceElevated)
                )
            }
            .buttonStyle(.plain)
            .fixedSize()
            .accessibilityLabel("Open camera for \(piece.title)")
        }
        .padding(.vertical, 4)
    }
}
