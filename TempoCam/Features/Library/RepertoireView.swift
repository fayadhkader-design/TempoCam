import SwiftData
import SwiftUI

struct RepertoireView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(ProEntitlementManager.self) private var entitlement
    @Environment(CloudKitGroupService.self) private var groupService

    @Query(
        filter: #Predicate<PracticePiece> { !$0.isArchived },
        sort: \PracticePiece.createdAt,
        order: .reverse
    )
    private var pieces: [PracticePiece]

    @Query(sort: \PracticeSession.startedAt, order: .reverse)
    private var allSessions: [PracticeSession]

    @AppStorage("dailyReminderEnabled") private var dailyReminderEnabled: Bool = false
    @AppStorage("dailyReminderHour") private var dailyReminderHour: Int = PracticeReminderManager.defaultHour
    @AppStorage("dailyReminderMinute") private var dailyReminderMinute: Int = PracticeReminderManager.defaultMinute

    @State private var selectedPieceID: UUID?
    @State private var showingNewPiece = false
    @State private var showingProSheet = false
    @State private var activeCameraPiece: PracticePiece?

    private var focusedPiece: PracticePiece? {
        if let id = selectedPieceID, let match = pieces.first(where: { $0.id == id }) {
            return match
        }
        return pieces.first
    }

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

    private var widgetSyncSignature: String {
        let totalSecs = Int(allSessions.reduce(0) { $0 + $1.activeSeconds })
        return "\(pieces.count)-\(allSessions.count)-\(totalSecs)-\(focusedPiece?.id.uuidString ?? "none")-\(focusedPiece?.title ?? "")"
    }

    var body: some View {
        NavigationStack {
            List {
                // Hero 1-Tap Studio Card (Latent-simple: pick song -> Start Practice)
                Section {
                    VStack(alignment: .leading, spacing: TempoTheme.Spacing.md) {
                        if let piece = focusedPiece {
                            HStack(spacing: 10) {
                                Image(systemName: piece.instrument.symbolName)
                                    .font(.body)
                                    .foregroundStyle(TempoTheme.textSecondary)

                                if pieces.count > 1 {
                                    Menu {
                                        ForEach(pieces) { item in
                                            Button {
                                                selectedPieceID = item.id
                                                HapticsManager.tick()
                                            } label: {
                                                if item.id == piece.id {
                                                    Label(item.title, systemImage: "checkmark")
                                                } else {
                                                    Text(item.title)
                                                }
                                            }
                                        }
                                    } label: {
                                        HStack(spacing: 5) {
                                            Text(piece.title)
                                                .font(TempoType.sectionTitle)
                                                .foregroundStyle(TempoTheme.textPrimary)
                                                .lineLimit(1)
                                            Image(systemName: "chevron.up.chevron.down")
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(TempoTheme.textTertiary)
                                        }
                                    }
                                } else {
                                    Text(piece.title)
                                        .font(TempoType.sectionTitle)
                                        .foregroundStyle(TempoTheme.textPrimary)
                                        .lineLimit(1)
                                }

                                Spacer()

                                Text("Day \(piece.dayCountSinceStart)")
                                    .font(TempoType.caption.monospacedDigit())
                                    .foregroundStyle(TempoTheme.textTertiary)
                            }

                            Button {
                                HapticsManager.tap()
                                activeCameraPiece = piece
                            } label: {
                                HStack(spacing: 8) {
                                    Circle()
                                        .fill(Color.white)
                                        .frame(width: 9, height: 9)
                                    Text("Start Practice")
                                        .font(TempoType.rowTitle.weight(.semibold))
                                }
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 52)
                                .background(
                                    RoundedRectangle(cornerRadius: TempoTheme.Radius.md, style: .continuous)
                                        .fill(TempoTheme.accent)
                                )
                            }
                            .buttonStyle(.plain)
                        } else {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Ready to practice")
                                    .font(TempoType.sectionTitle)
                                    .foregroundStyle(TempoTheme.textPrimary)
                                Text("Add your first song or vocal piece to open the camera.")
                                    .font(TempoType.secondary)
                                    .foregroundStyle(TempoTheme.textSecondary)
                                Button {
                                    HapticsManager.tap()
                                    showingNewPiece = true
                                } label: {
                                    Text("Add First Song")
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
                            }
                        }

                        Divider()

                        // Quiet Latent-style streak & heatmap
                        HStack(spacing: TempoTheme.Spacing.lg) {
                            compactStat(
                                value: "\(summary.currentStreakDays)",
                                label: summary.currentStreakDays == 1 ? "day streak" : "day streak"
                            )
                            compactStat(
                                value: PracticeStatsCalculator.formatDurationShort(summary.totalActiveMinutes * 60),
                                label: "practiced"
                            )
                            Spacer()
                        }

                        PracticeHeatmapGrid(cells: heatmapCells, weeks: 12)
                    }
                    .padding(.vertical, 6)
                    .listRowBackground(TempoTheme.surface)
                }

                // Clean Song List (no competing per-row record pills)
                if !pieces.isEmpty {
                    Section {
                        ForEach(pieces) { piece in
                            NavigationLink {
                                PieceDetailView(piece: piece)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: piece.instrument.symbolName)
                                        .font(.body)
                                        .foregroundStyle(TempoTheme.textSecondary)
                                        .frame(width: 22, alignment: .center)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(piece.title)
                                            .font(TempoType.rowTitle)
                                            .foregroundStyle(TempoTheme.textPrimary)
                                            .lineLimit(1)

                                        Text(rowSubtitle(for: piece))
                                            .font(TempoType.caption.monospacedDigit())
                                            .foregroundStyle(TempoTheme.textSecondary)
                                            .lineLimit(1)
                                    }

                                    Spacer()
                                }
                                .padding(.vertical, 4)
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
                    } header: {
                        Text("Songs")
                            .font(TempoType.sectionTitle)
                            .foregroundStyle(TempoTheme.textPrimary)
                            .textCase(nil)
                    }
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
                    .accessibilityLabel("Add song")
                }
            }
            .sheet(isPresented: $showingNewPiece) {
                PieceEditorSheet()
            }
            .sheet(isPresented: $showingProSheet) {
                TempoCamProSheet(reason: "Track unlimited songs and export watermark-free reels.")
            }
            .fullScreenCover(item: $activeCameraPiece) { piece in
                StudioCameraView(piece: piece)
                    .environment(entitlement)
                    .environment(groupService)
            }
            .task(id: widgetSyncSignature) {
                syncWidgetSnapshot()
                let currentSummary = summary
                await PracticeReminderManager.syncReminderSchedule(
                    enabled: dailyReminderEnabled,
                    hour: dailyReminderHour,
                    minute: dailyReminderMinute,
                    practicedToday: currentSummary.activeMinutesToday >= 1.0,
                    streakDays: currentSummary.currentStreakDays,
                    activePieceTitle: focusedPiece?.title
                )
            }
        }
    }

    private func syncWidgetSnapshot() {
        let currentSummary = summary
        let levels = heatmapCells.map(\.intensityLevel)
        let snapshot = TempoWidgetSnapshot(
            currentStreakDays: currentSummary.currentStreakDays,
            totalActiveMinutes: Int(currentSummary.totalActiveMinutes.rounded()),
            activeMinutesToday: Int(currentSummary.activeMinutesToday.rounded()),
            activePieceTitle: focusedPiece?.title ?? "Ready to practice",
            activePieceDay: focusedPiece?.dayCountSinceStart ?? 1,
            heatmapLevels: levels,
            updatedAt: .now
        )
        WidgetSnapshotStore.save(snapshot)
    }

    private func compactStat(value: String, label: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(value)
                .font(TempoType.metricValue)
                .foregroundStyle(TempoTheme.textPrimary)
            Text(label)
                .font(TempoType.caption)
                .foregroundStyle(TempoTheme.textSecondary)
        }
    }

    private func rowSubtitle(for piece: PracticePiece) -> String {
        let clipCount = piece.takes.count
        if clipCount == 0 {
            return "Day \(piece.dayCountSinceStart)"
        }
        return "Day \(piece.dayCountSinceStart) · \(clipCount) \(clipCount == 1 ? "clip" : "clips")"
    }
}
