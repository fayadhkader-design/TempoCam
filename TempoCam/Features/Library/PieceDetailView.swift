import AVKit
import SwiftData
import SwiftUI

struct PieceDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(ProEntitlementManager.self) private var entitlement
    @Environment(CloudKitGroupService.self) private var groupService
    @Bindable var piece: PracticePiece

    @State private var showingCamera = false
    @State private var showingEditor = false
    @State private var showingReelBuilder = false
    @State private var showTempoDial = false
    @State private var playingTake: PracticeTake?
    @State private var playingTimelapseSession: PracticeSession?

    private var sortedTakes: [PracticeTake] {
        piece.sortedTakes
    }

    private var sortedSessions: [PracticeSession] {
        piece.sortedSessions
    }

    var body: some View {
        List {
            // Single clear hero action block
            Section {
                VStack(alignment: .leading, spacing: TempoTheme.Spacing.md) {
                    Text(headerSubtitle)
                        .font(TempoType.secondary.monospacedDigit())
                        .foregroundStyle(TempoTheme.textSecondary)

                    HStack(spacing: 10) {
                        Button {
                            HapticsManager.tap()
                            showingCamera = true
                        } label: {
                            HStack(spacing: 7) {
                                Circle()
                                    .fill(Color.white)
                                    .frame(width: 8, height: 8)
                                Text("Practice")
                                    .font(TempoType.rowTitle.weight(.semibold))
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .background(
                                RoundedRectangle(cornerRadius: TempoTheme.Radius.md, style: .continuous)
                                    .fill(TempoTheme.accent)
                            )
                        }
                        .buttonStyle(.plain)

                        if sortedTakes.count >= 2 {
                            Button {
                                HapticsManager.tap()
                                showingReelBuilder = true
                            } label: {
                                Text("Split Reel")
                                    .font(TempoType.rowTitle)
                                    .foregroundStyle(TempoTheme.textPrimary)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 48)
                                    .background(
                                        RoundedRectangle(cornerRadius: TempoTheme.Radius.md, style: .continuous)
                                            .fill(TempoTheme.surfaceElevated)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.vertical, 4)
                .listRowBackground(TempoTheme.surface)
            }

            // Clips timeline (Day 1 -> Today)
            Section {
                if sortedTakes.isEmpty {
                    Text("Record a Clip in the camera to save your Day 1 baseline.")
                        .font(TempoType.secondary)
                        .foregroundStyle(TempoTheme.textSecondary)
                        .padding(.vertical, 4)
                        .listRowBackground(TempoTheme.surface)
                } else {
                    ForEach(sortedTakes) { take in
                        Button {
                            playingTake = take
                        } label: {
                            TakeRowView(take: take, isDayOne: take.id == sortedTakes.first?.id)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(TempoTheme.surface)
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                modelContext.delete(take)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                        .swipeActions(edge: .leading) {
                            Button {
                                Task {
                                    if let rel = await GhostFrameStore.extractAndSaveGhost(from: take.videoURL, pieceID: piece.id) {
                                        piece.ghostFrameRelativePath = rel
                                        HapticsManager.clapMarked()
                                    }
                                }
                            } label: {
                                Label("Set Ghost", systemImage: "square.on.square")
                            }
                            .tint(TempoTheme.inTune)
                        }
                    }
                }
            } header: {
                Text("Clips")
                    .font(TempoType.sectionTitle)
                    .foregroundStyle(TempoTheme.textPrimary)
                    .textCase(nil)
            }

            // Compact expandable Details (Tempo & Lyrics — out of the way until needed)
            Section {
                DisclosureGroup(isExpanded: $showTempoDial) {
                    TactileBPMDial(bpm: $piece.currentBPM)
                        .padding(.vertical, 6)
                } label: {
                    HStack {
                        Text("Tempo")
                            .foregroundStyle(TempoTheme.textPrimary)
                        Spacer()
                        Text("\(piece.currentBPM) BPM")
                            .font(TempoType.metricCompact)
                            .foregroundStyle(TempoTheme.textSecondary)
                    }
                }
                .listRowBackground(TempoTheme.surface)

                Button {
                    showingEditor = true
                } label: {
                    HStack {
                        Text("Lyrics & notes")
                            .foregroundStyle(TempoTheme.textPrimary)
                        Spacer()
                        Text(piece.lyricsOrNotes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Add" : "Edit")
                            .font(TempoType.secondary)
                            .foregroundStyle(TempoTheme.textSecondary)
                    }
                }
                .listRowBackground(TempoTheme.surface)
            } header: {
                Text("Details")
                    .font(TempoType.sectionTitle)
                    .foregroundStyle(TempoTheme.textPrimary)
                    .textCase(nil)
            }

            // Quiet session log (tap sessions with timelapses to replay/save)
            if !sortedSessions.isEmpty {
                Section {
                    ForEach(sortedSessions.prefix(6)) { session in
                        let hasTimelapse = session.timelapseURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
                        Button {
                            if hasTimelapse {
                                playingTimelapseSession = session
                            }
                        } label: {
                            HStack {
                                Text(session.startedAt.formatted(.dateTime.month(.abbreviated).day()))
                                    .font(TempoType.rowTitle)
                                    .foregroundStyle(TempoTheme.textPrimary)

                                Spacer()

                                if hasTimelapse {
                                    Image(systemName: "play.circle")
                                        .font(.subheadline)
                                        .foregroundStyle(TempoTheme.accent)
                                }

                                Text(PracticeStatsCalculator.formatClock(session.activeSeconds))
                                    .font(TempoType.metricCompact)
                                    .foregroundStyle(TempoTheme.textSecondary)
                            }
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(TempoTheme.surface)
                    }
                } header: {
                    Text("History")
                        .font(TempoType.sectionTitle)
                        .foregroundStyle(TempoTheme.textPrimary)
                        .textCase(nil)
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(TempoTheme.canvas)
        .navigationTitle(piece.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Edit") { showingEditor = true }
            }
        }
        .fullScreenCover(isPresented: $showingCamera) {
            StudioCameraView(piece: piece)
                .environment(entitlement)
                .environment(groupService)
        }
        .sheet(isPresented: $showingEditor) {
            PieceEditorSheet(existingPiece: piece)
        }
        .sheet(isPresented: $showingReelBuilder) {
            NavigationStack {
                ReelStudioView(preselectedPieceID: piece.id)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Done") { showingReelBuilder = false }
                        }
                    }
            }
        }
        .sheet(item: $playingTake) { take in
            TakePlayerSheet(take: take, pieceTitle: piece.title)
        }
        .sheet(item: $playingTimelapseSession) { session in
            if let url = session.timelapseURL {
                SessionVideoPlayerSheet(url: url, title: "\(piece.title) · Timelapse")
            }
        }
    }

    private var headerSubtitle: String {
        var parts: [String] = []
        if !piece.artistOrComposer.isEmpty {
            parts.append(piece.artistOrComposer)
        }
        parts.append("Day \(piece.dayCountSinceStart)")
        parts.append("\(PracticeStatsCalculator.formatDurationShort(piece.totalActiveSeconds)) practiced")
        return parts.joined(separator: " · ")
    }
}

private struct TakeRowView: View {
    let take: PracticeTake
    let isDayOne: Bool

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: TempoTheme.Radius.sm, style: .continuous)
                    .fill(TempoTheme.surfaceElevated)
                    .frame(width: 44, height: 60)

                if let image = GhostFrameStore.loadImage(at: take.thumbnailURL) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 44, height: 60)
                        .clipShape(RoundedRectangle(cornerRadius: TempoTheme.Radius.sm, style: .continuous))
                } else {
                    Image(systemName: "play.fill")
                        .font(.caption)
                        .foregroundStyle(TempoTheme.textSecondary)
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text("Day \(take.dayNumber)")
                        .font(TempoType.rowTitle.monospacedDigit())
                        .foregroundStyle(TempoTheme.textPrimary)

                    if isDayOne {
                        Text("Day 1")
                            .font(TempoType.micro)
                            .foregroundStyle(TempoTheme.accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(TempoTheme.accent.opacity(0.12)))
                    }
                }

                Text("\(Int(take.durationSeconds.rounded()))s · \(take.recordedAt.formatted(.dateTime.month(.abbreviated).day()))")
                    .font(TempoType.caption.monospacedDigit())
                    .foregroundStyle(TempoTheme.textSecondary)
            }

            Spacer()

            Image(systemName: "play.circle")
                .font(.title3)
                .foregroundStyle(TempoTheme.textTertiary)
        }
        .padding(.vertical, 2)
    }
}

private struct TakePlayerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let take: PracticeTake
    let pieceTitle: String

    @State private var player: AVPlayer?

    var body: some View {
        NavigationStack {
            ZStack {
                TempoTheme.viewfinderBlack.ignoresSafeArea()

                if FileManager.default.fileExists(atPath: take.videoURL.path) {
                    VideoPlayer(player: player)
                        .ignoresSafeArea(edges: .bottom)
                        .onAppear {
                            let av = AVPlayer(url: take.videoURL)
                            player = av
                            av.play()
                        }
                        .onDisappear {
                            player?.pause()
                        }
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "video.slash")
                            .font(.largeTitle)
                            .foregroundStyle(TempoTheme.viewfinderMuted)
                        Text("Clip unavailable")
                            .font(TempoType.rowTitle)
                            .foregroundStyle(TempoTheme.viewfinderInk)
                    }
                }
            }
            .navigationTitle("\(pieceTitle) · Day \(take.dayNumber)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
