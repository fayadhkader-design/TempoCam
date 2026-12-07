import AVKit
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

    var recordedVideoURL: URL? {
        if let rel = takeRelativePath {
            let url = AppConstants.Storage.takesDirectory.appendingPathComponent(rel)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        if let rel = timelapseRelativePath {
            let url = AppConstants.Storage.timelapsesDirectory.appendingPathComponent(rel)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return nil
    }

    var isTimelapse: Bool {
        timelapseRelativePath != nil && takeRelativePath == nil
    }
}

struct SessionSummarySheet: View {
    @Environment(CloudKitGroupService.self) private var groupService
    @Environment(ProEntitlementManager.self) private var entitlement

    let piece: PracticePiece
    let draft: SessionDraftSummary
    let onSave: (String, String?) -> Void // (note, optional groupID)
    let onDiscard: () -> Void

    @State private var note: String = ""
    @State private var selectedGroupID: String = ""
    @State private var showingVideoPreview = false
    @State private var isExportingOverlay = false
    @State private var renderedOverlayURL: URL?
    @State private var stickerURL: URL?
    @State private var statusMessage: String?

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

                        // Instant Watch, Burn-In Save & Story Sticker (Latent moment)
                        if let videoURL = draft.recordedVideoURL {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    Button {
                                        HapticsManager.tap()
                                        showingVideoPreview = true
                                    } label: {
                                        Label(draft.isTimelapse ? "Watch" : "Watch Clip", systemImage: "play.fill")
                                            .font(TempoType.caption.weight(.semibold))
                                            .foregroundStyle(TempoTheme.textPrimary)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 9)
                                            .background(Capsule().fill(TempoTheme.surfaceElevated))
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        Task { await exportAndSaveToPhotos(videoURL) }
                                    } label: {
                                        HStack(spacing: 5) {
                                            if isExportingOverlay {
                                                ProgressView().controlSize(.mini)
                                            } else {
                                                Image(systemName: "arrow.down.to.line")
                                                    .font(.caption.weight(.semibold))
                                            }
                                            Text(isExportingOverlay ? "Rendering…" : "Save Video")
                                                .font(TempoType.caption.weight(.semibold))
                                        }
                                        .foregroundStyle(TempoTheme.textPrimary)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 9)
                                        .background(Capsule().fill(TempoTheme.surfaceElevated))
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(isExportingOverlay)

                                    Button {
                                        copyStorySticker()
                                    } label: {
                                        Label("Story Sticker", systemImage: "doc.on.doc")
                                            .font(TempoType.caption.weight(.semibold))
                                            .foregroundStyle(TempoTheme.textPrimary)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 9)
                                            .background(Capsule().fill(TempoTheme.surfaceElevated))
                                    }
                                    .buttonStyle(.plain)

                                    ShareLink(item: renderedOverlayURL ?? videoURL) {
                                        Image(systemName: "square.and.arrow.up")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(TempoTheme.textPrimary)
                                            .frame(width: 34, height: 34)
                                            .background(Circle().fill(TempoTheme.surfaceElevated))
                                    }
                                }
                            }

                            if let statusMessage {
                                Text(statusMessage)
                                    .font(TempoType.caption)
                                    .foregroundStyle(TempoTheme.inTune)
                            }
                        } else {
                            // Even without camera video, allow copying a crisp Story Sticker
                            HStack(spacing: 8) {
                                Button {
                                    copyStorySticker()
                                } label: {
                                    Label("Copy Story Sticker", systemImage: "doc.on.doc")
                                        .font(TempoType.caption.weight(.semibold))
                                        .foregroundStyle(TempoTheme.textPrimary)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 9)
                                        .background(Capsule().fill(TempoTheme.surfaceElevated))
                                }
                                .buttonStyle(.plain)

                                if let stickerURL {
                                    ShareLink(item: stickerURL) {
                                        Label("Share", systemImage: "square.and.arrow.up")
                                            .font(TempoType.caption.weight(.semibold))
                                            .foregroundStyle(TempoTheme.textPrimary)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 9)
                                            .background(Capsule().fill(TempoTheme.surfaceElevated))
                                    }
                                }
                            }

                            if let statusMessage {
                                Text(statusMessage)
                                    .font(TempoType.caption)
                                    .foregroundStyle(TempoTheme.inTune)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(TempoTheme.surface)
                }

                // Optional private friend-group sharing (off by default — private on device)
                if !groupService.groups.isEmpty {
                    Section {
                        Picker("Share with group", selection: $selectedGroupID) {
                            Text("Private only").tag("")
                            ForEach(groupService.groups) { group in
                                Text(group.name).tag(group.id)
                            }
                        }
                        .listRowBackground(TempoTheme.surface)
                    } footer: {
                        Text("Only members of that group can view shared clips.")
                    }
                }

                Section {
                    TextField("Optional note", text: $note)
                        .font(TempoType.body)
                        .listRowBackground(TempoTheme.surface)
                }

                Section {
                    Button {
                        let chosenGroup = selectedGroupID.isEmpty ? nil : selectedGroupID
                        onSave(note.trimmingCharacters(in: .whitespacesAndNewlines), chosenGroup)
                    } label: {
                        Text(saveButtonTitle)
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
            .sheet(isPresented: $showingVideoPreview) {
                if let videoURL = draft.recordedVideoURL {
                    SessionVideoPlayerSheet(
                        url: videoURL,
                        title: draft.isTimelapse ? "\(piece.title) · Timelapse" : "\(piece.title) · Day \(draft.dayNumber)"
                    )
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var saveButtonTitle: String {
        if !selectedGroupID.isEmpty {
            return draft.isTimelapse ? "Save & Share Timelapse" : "Save & Share Clip"
        }
        return draft.takeRelativePath != nil ? "Save Clip" : "Save Session"
    }

    private func exportAndSaveToPhotos(_ sourceURL: URL) async {
        isExportingOverlay = true
        statusMessage = nil
        defer { isExportingOverlay = false }

        do {
            let finalURL: URL
            if draft.isTimelapse {
                let cfg = TimelapseExportConfig(
                    sourceVideoURL: sourceURL,
                    pieceTitle: piece.title,
                    dayNumber: draft.dayNumber,
                    activeSeconds: draft.activeSeconds,
                    streakDays: max(1, piece.dayCountSinceStart),
                    includeWatermark: entitlement.shouldWatermarkExports
                )
                finalURL = try await TimelapseOverlayExporter.exportWithHUD(config: cfg)
                renderedOverlayURL = finalURL
            } else {
                finalURL = sourceURL
            }
            try await SplitReelExporter.saveToPhotoLibrary(videoURL: finalURL)
            statusMessage = draft.isTimelapse ? "Timelapse saved to Photos with clock overlay." : "Clip saved to Photos."
            HapticsManager.clapMarked()
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    private func copyStorySticker() {
        let cfg = StoryStickerConfig(
            pieceTitle: piece.title,
            dayNumber: draft.dayNumber,
            activeSeconds: draft.activeSeconds,
            streakDays: max(1, piece.dayCountSinceStart),
            includeWatermark: entitlement.shouldWatermarkExports
        )
        let image = StoryStickerRenderer.renderImage(config: cfg)
        UIPasteboard.general.image = image
        stickerURL = try? StoryStickerRenderer.writePNG(config: cfg)
        statusMessage = "Sticker copied — paste directly onto Instagram or TikTok."
        HapticsManager.clapMarked()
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

struct SessionVideoPlayerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let url: URL
    let title: String

    @State private var player: AVPlayer?
    @State private var saveStatus: String?

    var body: some View {
        NavigationStack {
            ZStack {
                TempoTheme.viewfinderBlack.ignoresSafeArea()
                VideoPlayer(player: player)
                    .ignoresSafeArea(edges: .bottom)
                    .onAppear {
                        let av = AVPlayer(url: url)
                        player = av
                        av.play()
                    }
                    .onDisappear {
                        player?.pause()
                    }

                if let saveStatus {
                    VStack {
                        Spacer()
                        Text(saveStatus)
                            .font(TempoType.caption.weight(.medium))
                            .foregroundStyle(TempoTheme.viewfinderInk)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(Color.black.opacity(0.75)))
                            .padding(.bottom, 32)
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        Task {
                            do {
                                try await SplitReelExporter.saveToPhotoLibrary(videoURL: url)
                                saveStatus = "Saved to Photos"
                                HapticsManager.clapMarked()
                            } catch {
                                saveStatus = error.localizedDescription
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.down.to.line")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: url) {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
