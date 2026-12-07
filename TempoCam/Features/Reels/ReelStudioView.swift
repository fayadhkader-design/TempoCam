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
    @State private var showingClipPicker = false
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

    private var readableTakes: [PracticeTake] {
        takes.filter { FileManager.default.fileExists(atPath: $0.videoURL.path) }
    }

    private var canExportVideo: Bool {
        if layoutStyle == .montage {
            return readableTakes.count >= 2
        }
        guard let firstTake, let latestTake, firstTake.id != latestTake.id else { return false }
        return FileManager.default.fileExists(atPath: firstTake.videoURL.path)
            && FileManager.default.fileExists(atPath: latestTake.videoURL.path)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: TempoTheme.Spacing.sm) {
                    if let piece = activePiece {
                        // Song selector + subtle clip count
                        HStack(spacing: 10) {
                            if pieces.count > 1 {
                                Menu {
                                    ForEach(pieces) { item in
                                        Button {
                                            selectedPieceID = item.id
                                            firstTakeID = nil
                                            latestTakeID = nil
                                            exportedURL = nil
                                            statusBanner = nil
                                            errorMessage = nil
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
                                            .font(TempoType.rowTitle)
                                            .foregroundStyle(TempoTheme.textPrimary)
                                            .lineLimit(1)
                                        Image(systemName: "chevron.up.chevron.down")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(TempoTheme.textTertiary)
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(Capsule().fill(TempoTheme.surface))
                                }
                            } else {
                                Text(piece.title)
                                    .font(TempoType.rowTitle)
                                    .foregroundStyle(TempoTheme.textPrimary)
                                    .lineLimit(1)
                            }

                            Spacer(minLength: 6)

                            Text("\(takes.count) \(takes.count == 1 ? "clip" : "clips")")
                                .font(TempoType.caption.monospacedDigit())
                                .foregroundStyle(TempoTheme.textSecondary)
                        }

                        // Full-width 3-mode selector: Split | Stacked | Montage
                        Picker("Layout", selection: $layoutStyle) {
                            ForEach(ReelLayoutStyle.allCases) { style in
                                Text(style.rawValue).tag(style)
                            }
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: layoutStyle) { _, _ in
                            exportedURL = nil
                            statusBanner = nil
                            errorMessage = nil
                            HapticsManager.tick()
                        }

                        // True 9:16 preview card (Split / Stacked / Auto Montage)
                        ReelFramePreview(
                            piece: piece,
                            takes: takes,
                            firstTake: firstTake,
                            latestTake: latestTake,
                            layout: layoutStyle,
                            showWatermark: entitlement.shouldWatermarkExports
                        )
                        .frame(width: 204, height: 362)
                        .shadow(color: Color.black.opacity(0.14), radius: 16, x: 0, y: 8)
                        .padding(.vertical, 4)

                        // Primary CTA right below preview (zero scrolling required)
                        VStack(spacing: 10) {
                            if let exportedURL {
                                HStack(spacing: 10) {
                                    Button {
                                        Task { await saveExportToPhotos(exportedURL) }
                                    } label: {
                                        Label("Save to Photos", systemImage: "photo")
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

                                    ShareLink(item: exportedURL) {
                                        Label("Share", systemImage: "square.and.arrow.up")
                                            .font(TempoType.rowTitle)
                                            .foregroundStyle(TempoTheme.textPrimary)
                                            .frame(width: 112, height: 50)
                                            .background(
                                                RoundedRectangle(cornerRadius: TempoTheme.Radius.md, style: .continuous)
                                                    .fill(TempoTheme.surface)
                                            )
                                    }
                                }
                            } else {
                                Button {
                                    Task { await runExport(for: piece) }
                                } label: {
                                    HStack(spacing: 8) {
                                        if isExporting {
                                            ProgressView().tint(.white)
                                        }
                                        let idleTitle = layoutStyle == .montage ? "Export Montage" : "Export Reel"
                                        let busyTitle = layoutStyle == .montage ? "Stitching Montage…" : "Creating Reel…"
                                        Text(isExporting ? busyTitle : idleTitle)
                                            .font(TempoType.rowTitle.weight(.semibold))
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
                            }

                            // Quiet secondary links (only shown when relevant)
                            HStack(spacing: 16) {
                                if layoutStyle != .montage && takes.count > 2 {
                                    Button("Choose clips") {
                                        showingClipPicker = true
                                    }
                                    .font(TempoType.caption.weight(.medium))
                                    .foregroundStyle(TempoTheme.textSecondary)
                                }

                                if entitlement.shouldWatermarkExports {
                                    Button("Remove watermark") {
                                        showingProSheet = true
                                    }
                                    .font(TempoType.caption.weight(.medium))
                                    .foregroundStyle(TempoTheme.textSecondary)
                                }
                            }
                            .padding(.top, 2)

                            if !canExportVideo {
                                Text(
                                    layoutStyle == .montage
                                        ? "Record at least 2 clips on this song to auto-stitch a multi-day montage."
                                        : "Record at least 2 clips on this song to export a Day 1 vs. Today reel."
                                )
                                .font(TempoType.caption)
                                .foregroundStyle(TempoTheme.textSecondary)
                                .multilineTextAlignment(.center)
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
                            description: Text("Record Day 1 and a later clip to see them side-by-side.")
                        )
                        .padding(.top, 60)
                    }
                }
                .padding(.horizontal, TempoTheme.Spacing.md)
                .padding(.top, 4)
                .padding(.bottom, TempoTheme.Spacing.xl)
            }
            .background(TempoTheme.canvas)
            .navigationTitle("Reels")
            .navigationBarTitleDisplayMode(.large)
            .sheet(isPresented: $showingClipPicker) {
                ClipSelectionSheet(
                    takes: takes,
                    firstTakeID: Binding(
                        get: { firstTake?.id ?? takes.first?.id ?? UUID() },
                        set: { firstTakeID = $0; exportedURL = nil }
                    ),
                    latestTakeID: Binding(
                        get: { latestTake?.id ?? takes.last?.id ?? UUID() },
                        set: { latestTakeID = $0; exportedURL = nil }
                    )
                )
                .presentationDetents([.fraction(0.35)])
            }
            .sheet(isPresented: $showingProSheet) {
                TempoCamProSheet(reason: "Export clean, watermark-free Day 1 vs. Today reels.")
            }
        }
    }

    private func runExport(for piece: PracticePiece) async {
        isExporting = true
        statusBanner = nil
        errorMessage = nil
        defer { isExporting = false }

        let activeHoursText = PracticeStatsCalculator.formatDurationShort(piece.totalActiveSeconds)

        if layoutStyle == .montage {
            let sampled = evenlySampledTakes(from: readableTakes, limit: MontageReelExporter.maxClips)
            let segments = sampled.map {
                MontageSegmentInput(clipURL: $0.videoURL, dayNumber: $0.dayNumber, bpm: $0.bpm)
            }
            let config = MontageReelConfig(
                pieceTitle: piece.title,
                segments: segments,
                secondsPerClip: 2.2,
                totalActiveHoursText: activeHoursText,
                includeWatermark: entitlement.shouldWatermarkExports
            )

            do {
                let url = try await MontageReelExporter.exportMontage(config: config)
                exportedURL = url
                statusBanner = "Montage ready (\(segments.count) clips)."
                HapticsManager.clapMarked()
            } catch {
                errorMessage = error.localizedDescription
                HapticsManager.warning()
            }
            return
        }

        guard let firstTake, let latestTake else { return }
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
            totalActiveHoursText: activeHoursText,
            includeWatermark: entitlement.shouldWatermarkExports
        )

        do {
            let url = try await SplitReelExporter.exportReel(config: config)
            exportedURL = url
            statusBanner = "Reel ready."
            HapticsManager.clapMarked()
        } catch {
            errorMessage = error.localizedDescription
            HapticsManager.warning()
        }
    }

    private func evenlySampledTakes(from source: [PracticeTake], limit: Int) -> [PracticeTake] {
        guard source.count > limit, limit >= 2 else { return source }
        var result: [PracticeTake] = []
        let lastIdx = source.count - 1
        for i in 0..<limit {
            let idx = Int(round(Double(i) * Double(lastIdx) / Double(limit - 1)))
            result.append(source[min(max(0, idx), lastIdx)])
        }
        return result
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

private struct ClipSelectionSheet: View {
    @Environment(\.dismiss) private var dismiss
    let takes: [PracticeTake]
    @Binding var firstTakeID: UUID
    @Binding var latestTakeID: UUID

    var body: some View {
        NavigationStack {
            Form {
                Picker("Before", selection: $firstTakeID) {
                    ForEach(takes) { take in
                        Text("Day \(take.dayNumber) · \(take.recordedAt.formatted(.dateTime.month(.abbreviated).day()))")
                            .tag(take.id)
                    }
                }
                Picker("After", selection: $latestTakeID) {
                    ForEach(takes) { take in
                        Text("Day \(take.dayNumber) · \(take.recordedAt.formatted(.dateTime.month(.abbreviated).day()))")
                            .tag(take.id)
                    }
                }
            }
            .navigationTitle("Choose Clips")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
    }
}

private struct ReelFramePreview: View {
    let piece: PracticePiece
    let takes: [PracticeTake]
    let firstTake: PracticeTake?
    let latestTake: PracticeTake?
    let layout: ReelLayoutStyle
    let showWatermark: Bool

    var body: some View {
        ZStack {
            TempoTheme.viewfinderBlack

            switch layout {
            case .sideBySide:
                HStack(spacing: 1) {
                    slotPane(take: firstTake, tint: Color(red: 0.14, green: 0.13, blue: 0.15), fallbackDay: 1)
                    slotPane(take: latestTake, tint: Color(red: 0.10, green: 0.12, blue: 0.13), fallbackDay: piece.dayCountSinceStart)
                }
            case .topBottom:
                VStack(spacing: 1) {
                    slotPane(take: firstTake, tint: Color(red: 0.14, green: 0.13, blue: 0.15), fallbackDay: 1)
                    slotPane(take: latestTake, tint: Color(red: 0.10, green: 0.12, blue: 0.13), fallbackDay: piece.dayCountSinceStart)
                }
            case .montage:
                slotPane(
                    take: latestTake ?? firstTake,
                    tint: Color(red: 0.11, green: 0.11, blue: 0.13),
                    fallbackDay: piece.dayCountSinceStart
                )
            }

            VStack {
                VStack(spacing: 6) {
                    if layout == .montage {
                        let steps = min(max(takes.count, 2), 8)
                        HStack(spacing: 3) {
                            ForEach(0..<steps, id: \.self) { idx in
                                Capsule()
                                    .fill(idx < steps - 1 ? Color.white.opacity(0.92) : TempoTheme.accent)
                                    .frame(height: 2.5)
                            }
                        }
                        .padding(.horizontal, 12)
                    }

                    VStack(spacing: 2) {
                        Text(piece.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(TempoTheme.viewfinderInk)
                            .lineLimit(1)

                        if layout == .montage {
                            let clipCount = min(takes.count, MontageReelExporter.maxClips)
                            let estSec = Int(round(MontageReelExporter.plannedDuration(clipCount: max(clipCount, 2))))
                            Text("\(max(clipCount, 0)) clips · ~\(estSec)s progression")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(TempoTheme.viewfinderMuted)
                        } else {
                            let d1 = firstTake?.dayNumber ?? 1
                            let d2 = latestTake?.dayNumber ?? piece.dayCountSinceStart
                            Text("Day \(d1) → Day \(d2)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(TempoTheme.viewfinderMuted)
                        }
                    }
                    .padding(.horizontal, 12)
                }
                .padding(.top, layout == .montage ? 12 : 16)
                .frame(maxWidth: .infinity)
                .background(
                    LinearGradient(colors: [Color.black.opacity(0.76), Color.clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: 82),
                    alignment: .top
                )

                Spacer()

                VStack(spacing: 8) {
                    if layout == .montage {
                        let featured = latestTake ?? firstTake
                        let bpmVal = featured?.bpm ?? piece.currentBPM
                        let dayVal = featured?.dayNumber ?? piece.dayCountSinceStart
                        HStack {
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(TempoTheme.accent)
                                    .frame(width: 6, height: 6)
                                Text("Day \(dayVal) · \(bpmVal) BPM")
                                    .font(.caption2.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(TempoTheme.viewfinderInk)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(Color.black.opacity(0.66)))
                            Spacer()
                        }
                    } else {
                        HStack {
                            dayBadge(day: firstTake?.dayNumber ?? 1)
                            Spacer()
                            dayBadge(day: latestTake?.dayNumber ?? piece.dayCountSinceStart)
                        }
                    }

                    HStack {
                        Text("\(PracticeStatsCalculator.formatDurationShort(piece.totalActiveSeconds)) practiced")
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
                .padding(.bottom, 12)
                .background(
                    LinearGradient(colors: [Color.clear, Color.black.opacity(0.78)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 86),
                    alignment: .bottom
                )
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: TempoTheme.Radius.lg, style: .continuous))
    }

    private func slotPane(take: PracticeTake?, tint: Color, fallbackDay: Int) -> some View {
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

    private func dayBadge(day: Int) -> some View {
        Text("Day \(day)")
            .font(.caption2.weight(.semibold).monospacedDigit())
            .foregroundStyle(TempoTheme.viewfinderInk)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(Color.black.opacity(0.62)))
    }
}
