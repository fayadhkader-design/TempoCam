import SwiftData
import SwiftUI

struct ReelStudioView: View {
    @Environment(ProEntitlementManager.self) private var entitlement
    @Query(
        filter: #Predicate<PracticePiece> { !$0.isArchived },
        sort: \PracticePiece.createdAt,
        order: .reverse
    )
    private var pieces: [PracticePiece]

    var preselectedPieceID: UUID?

    @State private var selectedPieceID: UUID?
    @State private var firstTakeID: UUID?
    @State private var latestTakeID: UUID?
    @State private var layoutStyle: ReelLayoutStyle = .sideBySide
    @State private var isExporting = false
    @State private var exportedURL: URL?
    @State private var statusBanner: String?
    @State private var errorMessage: String?
    @State private var showingProSheet = false

    private var activePiece: PracticePiece? {
        if let id = selectedPieceID ?? preselectedPieceID,
           let match = pieces.first(where: { $0.id == id }) {
            return match
        }
        return pieces.first(where: { $0.takes.count >= 2 }) ?? pieces.first
    }

    private var takes: [PracticeTake] {
        activePiece?.sortedTakes ?? []
    }

    private var firstTake: PracticeTake? {
        if let id = firstTakeID, let match = takes.first(where: { $0.id == id }) {
            return match
        }
        return takes.first
    }

    private var latestTake: PracticeTake? {
        if let id = latestTakeID, let match = takes.first(where: { $0.id == id }) {
            return match
        }
        return takes.last
    }

    private var canExportVideo: Bool {
        guard let firstTake, let latestTake, firstTake.id != latestTake.id else { return false }
        return FileManager.default.fileExists(atPath: firstTake.videoURL.path)
            && FileManager.default.fileExists(atPath: latestTake.videoURL.path)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: TempoTheme.Spacing.lg) {
                    if let piece = activePiece {
                        // Piece & Layout Controls
                        VStack(spacing: TempoTheme.Spacing.sm) {
                            if pieces.count > 1 {
                                HStack {
                                    Text("Piece")
                                        .font(TempoType.secondary)
                                        .foregroundStyle(TempoTheme.textSecondary)
                                    Spacer()
                                    Menu {
                                        ForEach(pieces) { item in
                                            Button {
                                                selectedPieceID = item.id
                                                firstTakeID = nil
                                                latestTakeID = nil
                                                exportedURL = nil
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
                                        HStack(spacing: 4) {
                                            Text(piece.title)
                                                .font(TempoType.rowTitle)
                                                .foregroundStyle(TempoTheme.textPrimary)
                                                .lineLimit(1)
                                            Image(systemName: "chevron.up.chevron.down")
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(TempoTheme.textTertiary)
                                        }
                                    }
                                }
                                .padding(.horizontal, TempoTheme.Spacing.md)
                                .padding(.vertical, 12)
                                .background(
                                    RoundedRectangle(cornerRadius: TempoTheme.Radius.md, style: .continuous)
                                        .fill(TempoTheme.surface)
                                )
                            }

                            Picker("Layout", selection: $layoutStyle) {
                                ForEach(ReelLayoutStyle.allCases) { style in
                                    Text(style.rawValue).tag(style)
                                }
                            }
                            .pickerStyle(.segmented)
                        }

                        // True 9:16 Editorial Split-Screen Preview
                        ReelFramePreview(
                            piece: piece,
                            firstTake: firstTake,
                            latestTake: latestTake,
                            layout: layoutStyle,
                            showWatermark: entitlement.shouldWatermarkExports
                        )
                        .frame(width: 224, height: 398)
                        .shadow(color: Color.black.opacity(0.14), radius: 16, x: 0, y: 8)

                        // Take slot selectors
                        if takes.count >= 2 {
                            VStack(spacing: 0) {
                                takePickerRow(
                                    label: "Before",
                                    selection: Binding(
                                        get: { firstTake?.id ?? takes[0].id },
                                        set: { firstTakeID = $0; exportedURL = nil }
                                    )
                                )

                                Divider().padding(.leading, TempoTheme.Spacing.md)

                                takePickerRow(
                                    label: "After",
                                    selection: Binding(
                                        get: { latestTake?.id ?? takes[takes.count - 1].id },
                                        set: { latestTakeID = $0; exportedURL = nil }
                                    )
                                )
                            }
                            .background(
                                RoundedRectangle(cornerRadius: TempoTheme.Radius.md, style: .continuous)
                                    .fill(TempoTheme.surface)
                            )
                        } else {
                            Text("Record at least 2 Clean Takes on this piece to render a vertical Day 1 vs. Day N video.")
                                .font(TempoType.secondary)
                                .foregroundStyle(TempoTheme.textSecondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, TempoTheme.Spacing.md)
                        }

                        // Watermark removal hint for free tier
                        if entitlement.shouldWatermarkExports {
                            Button {
                                HapticsManager.tap()
                                showingProSheet = true
                            } label: {
                                HStack {
                                    Text("Remove TempoCam watermark")
                                        .font(TempoType.secondary)
                                        .foregroundStyle(TempoTheme.textPrimary)
                                    Spacer()
                                    Text("Pro")
                                        .font(TempoType.caption.weight(.semibold))
                                        .foregroundStyle(TempoTheme.accent)
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(TempoTheme.textTertiary)
                                }
                                .padding(.horizontal, TempoTheme.Spacing.md)
                                .padding(.vertical, 12)
                                .background(
                                    RoundedRectangle(cornerRadius: TempoTheme.Radius.md, style: .continuous)
                                        .fill(TempoTheme.surface)
                                )
                            }
                            .buttonStyle(.plain)
                        }

                        // Export Actions
                        VStack(spacing: 10) {
                            Button {
                                Task { await runExport(for: piece) }
                            } label: {
                                HStack(spacing: 8) {
                                    if isExporting {
                                        ProgressView()
                                            .tint(.white)
                                    } else {
                                        Image(systemName: "square.and.arrow.up")
                                            .font(.subheadline.weight(.semibold))
                                    }
                                    Text(isExporting ? "Rendering 9:16 Reel…" : "Export 9:16 Reel")
                                        .font(TempoType.rowTitle)
                                }
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 50)
                                .background(
                                    RoundedRectangle(cornerRadius: TempoTheme.Radius.md, style: .continuous)
                                        .fill(canExportVideo ? TempoTheme.accent : TempoTheme.textTertiary.opacity(0.4))
                                )
                            }
                            .buttonStyle(.plain)
                            .disabled(!canExportVideo || isExporting)

                            if let exportedURL {
                                HStack(spacing: 10) {
                                    Button {
                                        Task { await saveExportToPhotos(exportedURL) }
                                    } label: {
                                        Label("Save to Photos", systemImage: "photo")
                                            .font(TempoType.rowTitle)
                                            .foregroundStyle(TempoTheme.textPrimary)
                                            .frame(maxWidth: .infinity)
                                            .frame(height: 46)
                                            .background(
                                                RoundedRectangle(cornerRadius: TempoTheme.Radius.md, style: .continuous)
                                                    .fill(TempoTheme.surface)
                                            )
                                    }
                                    .buttonStyle(.plain)

                                    ShareLink(item: exportedURL) {
                                        Label("Share", systemImage: "paperplane")
                                            .font(TempoType.rowTitle)
                                            .foregroundStyle(TempoTheme.textPrimary)
                                            .frame(maxWidth: .infinity)
                                            .frame(height: 46)
                                            .background(
                                                RoundedRectangle(cornerRadius: TempoTheme.Radius.md, style: .continuous)
                                                    .fill(TempoTheme.surface)
                                            )
                                    }
                                }
                            }

                            if let statusBanner {
                                Text(statusBanner)
                                    .font(TempoType.caption)
                                    .foregroundStyle(TempoTheme.inTune)
                            }
                            if let errorMessage {
                                Text(errorMessage)
                                    .font(TempoType.caption)
                                    .foregroundStyle(TempoTheme.accent)
                            }
                        }
                    } else {
                        ContentUnavailableView(
                            "No Reels Yet",
                            systemImage: "film.stack",
                            description: Text("Add a piece and record Day 1 and later Clean Takes to compare them side-by-side.")
                        )
                        .padding(.top, 48)
                    }
                }
                .padding(.horizontal, TempoTheme.Spacing.md)
                .padding(.vertical, TempoTheme.Spacing.md)
            }
            .background(TempoTheme.canvas)
            .navigationTitle("Reels")
            .navigationBarTitleDisplayMode(.large)
            .sheet(isPresented: $showingProSheet) {
                TempoCamProSheet(reason: "Export clean, watermark-free Day 1 vs. Day N reels.")
            }
        }
    }

    private func takePickerRow(label: String, selection: Binding<UUID>) -> some View {
        HStack {
            Text(label)
                .font(TempoType.secondary)
                .foregroundStyle(TempoTheme.textSecondary)
            Spacer()
            Picker(label, selection: selection) {
                ForEach(takes) { take in
                    Text("Day \(take.dayNumber) · \(take.bpm) BPM").tag(take.id)
                }
            }
            .pickerStyle(.menu)
            .tint(TempoTheme.textPrimary)
        }
        .padding(.horizontal, TempoTheme.Spacing.md)
        .padding(.vertical, 10)
    }

    private func runExport(for piece: PracticePiece) async {
        guard let firstTake, let latestTake else { return }
        isExporting = true
        statusBanner = nil
        errorMessage = nil
        defer { isExporting = false }

        let config = SplitReelConfig(
            pieceTitle: piece.title,
            instrumentName: piece.instrument.rawValue,
            layout: layoutStyle,
            firstClipURL: firstTake.videoURL,
            firstDayNumber: firstTake.dayNumber,
            firstBPM: firstTake.bpm,
            latestClipURL: latestTake.videoURL,
            latestDayNumber: latestTake.dayNumber,
            latestBPM: latestTake.bpm,
            totalActiveHoursText: PracticeStatsCalculator.formatDurationShort(piece.totalActiveSeconds),
            includeWatermark: entitlement.shouldWatermarkExports
        )

        do {
            let url = try await SplitReelExporter.exportReel(config: config)
            exportedURL = url
            statusBanner = "9:16 reel ready to save or share."
            HapticsManager.clapMarked()
        } catch {
            errorMessage = error.localizedDescription
            HapticsManager.warning()
        }
    }

    private func saveExportToPhotos(_ url: URL) async {
        do {
            try await SplitReelExporter.saveToPhotoLibrary(videoURL: url)
            statusBanner = "Saved to Photos."
            HapticsManager.clapMarked()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct ReelFramePreview: View {
    let piece: PracticePiece
    let firstTake: PracticeTake?
    let latestTake: PracticeTake?
    let layout: ReelLayoutStyle
    let showWatermark: Bool

    var body: some View {
        ZStack {
            TempoTheme.viewfinderBlack

            // Split or Stacked visual panes
            if layout == .sideBySide {
                HStack(spacing: 1) {
                    slotPane(take: firstTake, tint: Color(red: 0.14, green: 0.13, blue: 0.15), fallbackDay: 1, fallbackBPM: piece.startingBPM)
                    slotPane(take: latestTake, tint: Color(red: 0.10, green: 0.12, blue: 0.13), fallbackDay: piece.dayCountSinceStart, fallbackBPM: piece.currentBPM)
                }
            } else {
                VStack(spacing: 1) {
                    slotPane(take: firstTake, tint: Color(red: 0.14, green: 0.13, blue: 0.15), fallbackDay: 1, fallbackBPM: piece.startingBPM)
                    slotPane(take: latestTake, tint: Color(red: 0.10, green: 0.12, blue: 0.13), fallbackDay: piece.dayCountSinceStart, fallbackBPM: piece.currentBPM)
                }
            }

            // Editorial dark-glass HUD burn-in preview
            VStack {
                VStack(spacing: 3) {
                    Text(piece.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(TempoTheme.viewfinderInk)
                        .lineLimit(1)

                    let d1 = firstTake?.dayNumber ?? 1
                    let d2 = latestTake?.dayNumber ?? piece.dayCountSinceStart
                    let b1 = firstTake?.bpm ?? piece.startingBPM
                    let b2 = latestTake?.bpm ?? piece.currentBPM
                    Text("Day \(d1) (\(b1) BPM) → Day \(d2) (\(b2) BPM)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(TempoTheme.viewfinderMuted)
                }
                .padding(.top, 18)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity)
                .background(
                    LinearGradient(colors: [Color.black.opacity(0.75), Color.clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: 82),
                    alignment: .top
                )

                Spacer()

                VStack(spacing: 8) {
                    HStack {
                        dayBadge(day: firstTake?.dayNumber ?? 1, bpm: firstTake?.bpm ?? piece.startingBPM)
                        Spacer()
                        dayBadge(day: latestTake?.dayNumber ?? piece.dayCountSinceStart, bpm: latestTake?.bpm ?? piece.currentBPM)
                    }

                    HStack {
                        Text("\(PracticeStatsCalculator.formatDurationShort(piece.totalActiveSeconds)) active")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(TempoTheme.viewfinderMuted)
                        Spacer()
                        if showWatermark {
                            Text("TempoCam")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(TempoTheme.viewfinderInk.opacity(0.75))
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 14)
                .background(
                    LinearGradient(colors: [Color.clear, Color.black.opacity(0.8)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 92),
                    alignment: .bottom
                )
            }
        }
        .aspectRatio(9.0 / 16.0, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: TempoTheme.Radius.lg, style: .continuous))
    }

    private func slotPane(take: PracticeTake?, tint: Color, fallbackDay: Int, fallbackBPM: Int) -> some View {
        tint
            .overlay {
                if let image = GhostFrameStore.loadImage(at: take?.thumbnailURL) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: piece.instrument.symbolName)
                            .font(.title3.weight(.light))
                            .foregroundStyle(TempoTheme.viewfinderInk.opacity(0.28))
                        Text("Day \(take?.dayNumber ?? fallbackDay)")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(TempoTheme.viewfinderMuted.opacity(0.7))
                    }
                }
            }
            .clipped()
    }

    private func dayBadge(day: Int, bpm: Int) -> some View {
        Text("Day \(day) · \(bpm)")
            .font(.caption2.weight(.semibold).monospacedDigit())
            .foregroundStyle(TempoTheme.viewfinderInk)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(Color.black.opacity(0.62)))
    }
}
