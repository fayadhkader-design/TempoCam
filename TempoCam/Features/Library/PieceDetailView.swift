import AVKit
import SwiftData
import SwiftUI

struct PieceDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Bindable var piece: PracticePiece

    @State private var showingCamera = false
    @State private var showingEditor = false
    @State private var showingReelBuilder = false
    @State private var playingTake: PracticeTake?

    private var sortedTakes: [PracticeTake] {
        piece.sortedTakes
    }

    private var sortedSessions: [PracticeSession] {
        piece.sortedSessions
    }

    var body: some View {
        List {
            // Primary studio actions & piece metadata
            Section {
                VStack(alignment: .leading, spacing: TempoTheme.Spacing.md) {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            if !piece.artistOrComposer.isEmpty {
                                Text(piece.artistOrComposer)
                                    .font(TempoType.secondary)
                                    .foregroundStyle(TempoTheme.textSecondary)
                            }
                            Text("\(piece.instrument.rawValue) · Day \(piece.dayCountSinceStart) · \(PracticeStatsCalculator.formatDurationShort(piece.totalActiveSeconds)) active")
                                .font(TempoType.caption.monospacedDigit())
                                .foregroundStyle(TempoTheme.textTertiary)
                        }
                        Spacer()
                    }

                    HStack(spacing: 10) {
                        Button {
                            HapticsManager.tap()
                            showingCamera = true
                        } label: {
                            HStack(spacing: 7) {
                                Circle()
                                    .fill(Color.white)
                                    .frame(width: 8, height: 8)
                                Text("Open Studio")
                                    .font(TempoType.rowTitle)
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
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
                                    .frame(height: 46)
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

            // Tactile BPM dial
            Section {
                VStack(alignment: .leading, spacing: TempoTheme.Spacing.sm) {
                    HStack {
                        Text("Current tempo")
                            .font(TempoType.secondary)
                            .foregroundStyle(TempoTheme.textSecondary)
                        Spacer()
                        Text("Goal \(piece.targetBPM) BPM")
                            .font(TempoType.caption.monospacedDigit())
                            .foregroundStyle(TempoTheme.textTertiary)
                    }

                    TactileBPMDial(bpm: $piece.currentBPM)
                }
                .padding(.vertical, 4)
                .listRowBackground(TempoTheme.surface)
            }

            // Clean takes timeline (Day 1 -> Today)
            Section {
                if sortedTakes.isEmpty {
                    Text("Record your first Clean Take in the Studio to establish your Day 1 baseline and Ghost frame.")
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
                Text("Takes")
                    .font(TempoType.sectionTitle)
                    .foregroundStyle(TempoTheme.textPrimary)
                    .textCase(nil)
            }

            // Lyrics / chords sheet for Singing Mode
            Section {
                if piece.lyricsOrNotes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button("Add lyrics or chord cues") {
                        showingEditor = true
                    }
                    .font(TempoType.secondary)
                    .foregroundStyle(TempoTheme.accent)
                    .listRowBackground(TempoTheme.surface)
                } else {
                    Text(piece.lyricsOrNotes)
                        .font(TempoType.body)
                        .foregroundStyle(TempoTheme.textPrimary)
                        .lineSpacing(4)
                        .padding(.vertical, 4)
                        .listRowBackground(TempoTheme.surface)
                }
            } header: {
                Text("Lyrics & Cues")
                    .font(TempoType.sectionTitle)
                    .foregroundStyle(TempoTheme.textPrimary)
                    .textCase(nil)
            }

            // Session log
            if !sortedSessions.isEmpty {
                Section {
                    ForEach(sortedSessions.prefix(10)) { session in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(session.startedAt.formatted(.dateTime.month(.abbreviated).day().hour().minute()))
                                    .font(TempoType.rowTitle)
                                    .foregroundStyle(TempoTheme.textPrimary)

                                HStack(spacing: 6) {
                                    Text(session.mode.rawValue)
                                    Text("·")
                                    Text("\(session.bpm) BPM")
                                    if let acc = session.avgIntonationAccuracy {
                                        Text("·")
                                        Text("\(Int((acc * 100).rounded()))% in tune")
                                    }
                                }
                                .font(TempoType.caption.monospacedDigit())
                                .foregroundStyle(TempoTheme.textSecondary)
                            }

                            Spacer()

                            VStack(alignment: .trailing, spacing: 2) {
                                Text(PracticeStatsCalculator.formatClock(session.activeSeconds))
                                    .font(TempoType.metricCompact)
                                    .foregroundStyle(TempoTheme.textPrimary)

                                Text("\(Int((session.activeRatio * 100).rounded()))% active")
                                    .font(TempoType.caption.monospacedDigit())
                                    .foregroundStyle(TempoTheme.inTune)
                            }
                        }
                        .padding(.vertical, 2)
                        .listRowBackground(TempoTheme.surface)
                    }
                } header: {
                    Text("Recent Sessions")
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
                Button("Edit") {
                    showingEditor = true
                }
            }
        }
        .fullScreenCover(isPresented: $showingCamera) {
            StudioCameraView(piece: piece)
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
                    .frame(width: 46, height: 64)

                if let image = GhostFrameStore.loadImage(at: take.thumbnailURL) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 46, height: 64)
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
                        Text("Baseline")
                            .font(TempoType.micro)
                            .foregroundStyle(TempoTheme.accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(TempoTheme.accent.opacity(0.12)))
                    }

                    if take.wasClapTriggered {
                        Image(systemName: "hands.clap")
                            .font(.caption2)
                            .foregroundStyle(TempoTheme.textTertiary)
                    }
                }

                Text("\(take.bpm) BPM · \(Int(take.durationSeconds.rounded()))s · \(take.recordedAt.formatted(.dateTime.month(.abbreviated).day()))")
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
                    VStack(spacing: 12) {
                        Image(systemName: "video.slash")
                            .font(.largeTitle)
                            .foregroundStyle(TempoTheme.viewfinderMuted)
                        Text("Sample take preview")
                            .font(TempoType.rowTitle)
                            .foregroundStyle(TempoTheme.viewfinderInk)
                        Text("Record a live take in the Studio to play back full camera video.")
                            .font(TempoType.secondary)
                            .foregroundStyle(TempoTheme.viewfinderMuted)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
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
