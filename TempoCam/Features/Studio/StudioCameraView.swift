import SwiftData
import SwiftUI

struct StudioCameraView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase

    @AppStorage("gateThresholdDB") private var gateThresholdDB: Double = Double(AppConstants.Audio.defaultGateThresholdDB)
    @AppStorage("clapTriggerEnabled") private var clapTriggerEnabled: Bool = true
    @AppStorage("defaultGhostOpacity") private var defaultGhostOpacity: Double = AppConstants.Capture.defaultGhostOpacity

    @Bindable var piece: PracticePiece

    @State private var cameraEngine = StudioCameraEngine()
    @State private var audioEngine = StudioAudioEngine()

    @State private var selectedMode: StudioCaptureMode
    @State private var showGhostOverlay = false
    @State private var ghostOpacity: Double = AppConstants.Capture.defaultGhostOpacity
    @State private var showPitchTape: Bool
    @State private var showLyricsPrompt: Bool
    @State private var lyricsScrollOffset: CGFloat = 0
    @State private var showControlsSheet = false
    @State private var clapToastText: String?

    // Session timers
    @State private var elapsedSeconds: TimeInterval = 0
    @State private var activeSeconds: TimeInterval = 0
    @State private var sessionClockTask: Task<Void, Never>?
    @State private var pendingSummary: SessionDraftSummary?
    @State private var wasCurrentTakeClapTriggered = false

    private var ghostImage: UIImage? {
        GhostFrameStore.loadImage(at: piece.ghostImageURL)
    }

    private var hasLyrics: Bool {
        !piece.lyricsOrNotes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    init(piece: PracticePiece) {
        self.piece = piece
        let initialMode: StudioCaptureMode = piece.instrument.prefersSingingMode ? .sing : .timelapse
        _selectedMode = State(initialValue: initialMode)
        _showPitchTape = State(initialValue: piece.instrument.prefersPitchMeter)
        _showLyricsPrompt = State(initialValue: piece.instrument.prefersSingingMode)
    }

    var body: some View {
        ZStack {
            TempoTheme.viewfinderBlack.ignoresSafeArea()

            // Live camera feed or clean Simulator darkroom backdrop
            if cameraEngine.isSimulatorFallback || !cameraEngine.isSessionReady {
                SimulatorViewfinderBackdrop(pieceTitle: piece.title, instrument: piece.instrument)
            } else {
                CameraPreviewRepresentable(session: cameraEngine.captureSession)
                    .ignoresSafeArea()
            }

            // Optical Day 1 Ghost Framing Overlay
            if showGhostOverlay {
                ghostOverlayLayer
            }

            // Subtle visual beat pulse frame border (zero audio bleed)
            if audioEngine.visualPulseActive && audioEngine.isBeatFlashing {
                RoundedRectangle(cornerRadius: 42, style: .continuous)
                    .stroke(TempoTheme.viewfinderRec.opacity(0.45), lineWidth: 2.5)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }

            // Top and bottom legibility scrims
            VStack(spacing: 0) {
                LinearGradient(
                    colors: [Color.black.opacity(0.72), Color.clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 150)

                Spacer()

                LinearGradient(
                    colors: [Color.clear, Color.black.opacity(0.84)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 260)
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)

            // Main tactile camera HUD
            VStack(spacing: 12) {
                topBar

                if showPitchTape {
                    PitchTapeView(
                        noteName: audioEngine.currentPitch?.noteName,
                        cents: audioEngine.currentPitch?.centsOffset ?? 0,
                        isInTune: audioEngine.currentPitch?.isInTune ?? false,
                        history: audioEngine.pitchHistory
                    )
                    .padding(.horizontal, TempoTheme.Spacing.md)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }

                if let toast = clapToastText {
                    HStack(spacing: 6) {
                        Image(systemName: "hands.clap")
                            .font(.caption.weight(.semibold))
                        Text(toast)
                            .font(TempoType.caption.weight(.medium))
                    }
                    .foregroundStyle(TempoTheme.viewfinderInk)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(TempoTheme.viewfinderInTune.opacity(0.85)))
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
                }

                Spacer()

                if showLyricsPrompt && hasLyrics {
                    lyricsTeleprompterView
                        .padding(.horizontal, TempoTheme.Spacing.md)
                        .transition(.opacity)
                }

                if showGhostOverlay {
                    ghostOpacityBar
                        .padding(.horizontal, TempoTheme.Spacing.lg)
                }

                bottomStudioDock
            }
            .padding(.bottom, 12)
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(true)
        .task {
            ghostOpacity = defaultGhostOpacity
            audioEngine.bpm = piece.currentBPM
            audioEngine.gateThresholdDB = Float(gateThresholdDB)
            audioEngine.pitchTrackingEnabled = showPitchTape
            audioEngine.onDoubleClap = { handleDoubleClap() }

            await cameraEngine.prepare()
            await audioEngine.start(backingTrackSafe: selectedMode == .sing)
        }
        .onChange(of: selectedMode) { _, newMode in
            HapticsManager.tick()
            if newMode == .sing {
                showPitchTape = true
                if hasLyrics { showLyricsPrompt = true }
            }
            Task {
                audioEngine.stop()
                await audioEngine.start(backingTrackSafe: newMode == .sing)
            }
        }
        .onChange(of: showPitchTape) { _, enabled in
            audioEngine.pitchTrackingEnabled = enabled
        }
        .onChange(of: piece.currentBPM) { _, newBPM in
            audioEngine.bpm = newBPM
        }
        .onChange(of: scenePhase) { _, newPhase in
            // Foreground-only camera rule (App Store Guideline 4.2 / 5.1.1)
            if newPhase != .active && cameraEngine.isRecording {
                Task { await stopSessionAndPresentSummary() }
            }
        }
        .onDisappear {
            sessionClockTask?.cancel()
            audioEngine.stop()
            cameraEngine.teardown()
        }
        .sheet(isPresented: $showControlsSheet) {
            StudioOptionsSheet(
                bpm: $piece.currentBPM,
                visualPulse: $audioEngine.visualPulseActive,
                audibleClick: $audioEngine.audibleClickEnabled,
                showPitchTape: $showPitchTape,
                showLyrics: $showLyricsPrompt,
                clapTriggerEnabled: $clapTriggerEnabled,
                hasLyrics: hasLyrics
            )
            .presentationDetents([.medium])
        }
        .sheet(item: $pendingSummary) { draft in
            SessionSummarySheet(piece: piece, draft: draft) { savedBPM, note in
                commitDraft(draft, updatedBPM: savedBPM, note: note)
                dismiss()
            } onDiscard: {
                pendingSummary = nil
            }
        }
    }

    // MARK: - Top Bar

    private var topBar: some View {
        HStack(spacing: 12) {
            Button {
                if cameraEngine.isRecording {
                    Task { await stopSessionAndPresentSummary() }
                } else {
                    dismiss()
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(TempoTheme.viewfinderInk)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Color.black.opacity(0.45)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close studio")

            Spacer()

            VStack(spacing: 3) {
                Text(piece.title)
                    .font(TempoType.rowTitle)
                    .foregroundStyle(TempoTheme.viewfinderInk)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Circle()
                        .fill(audioEngine.isPlayingActive ? TempoTheme.viewfinderInTune : TempoTheme.viewfinderCaution)
                        .frame(width: 6, height: 6)

                    Text("\(piece.currentBPM) BPM")
                    if selectedMode == .sing {
                        Text("·")
                        Text("Backing safe")
                    }
                }
                .font(TempoType.caption.monospacedDigit())
                .foregroundStyle(TempoTheme.viewfinderMuted)
            }

            Spacer()

            HStack(spacing: 6) {
                Button {
                    cameraEngine.flipCamera()
                } label: {
                    Image(systemName: "arrow.triangle.2.circlepath.camera")
                        .font(.body.weight(.medium))
                        .foregroundStyle(TempoTheme.viewfinderInk)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(Color.black.opacity(0.45)))
                }
                .buttonStyle(.plain)
                .disabled(cameraEngine.isRecording)
                .opacity(cameraEngine.isRecording ? 0.35 : 1)
                .accessibilityLabel("Flip camera")

                Button {
                    HapticsManager.tap()
                    showControlsSheet = true
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.body.weight(.medium))
                        .foregroundStyle(TempoTheme.viewfinderInk)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(Color.black.opacity(0.45)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Studio settings")
            }
        }
        .padding(.horizontal, TempoTheme.Spacing.md)
        .padding(.top, 8)
    }

    // MARK: - Ghost Framing Overlay

    @ViewBuilder
    private var ghostOverlayLayer: some View {
        if let ghostImage {
            Image(uiImage: ghostImage)
                .resizable()
                .scaledToFill()
                .ignoresSafeArea()
                .opacity(ghostOpacity)
                .blendMode(.screen)
                .allowsHitTesting(false)
        } else {
            // Subtle optical silhouette alignment guides before Day 1 is captured
            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height
                Path { path in
                    path.move(to: CGPoint(x: w / 3, y: h * 0.16))
                    path.addLine(to: CGPoint(x: w / 3, y: h * 0.78))
                    path.move(to: CGPoint(x: 2 * w / 3, y: h * 0.16))
                    path.addLine(to: CGPoint(x: 2 * w / 3, y: h * 0.78))
                    path.move(to: CGPoint(x: w * 0.1, y: h * 0.47))
                    path.addLine(to: CGPoint(x: w * 0.9, y: h * 0.47))
                }
                .stroke(TempoTheme.viewfinderInk.opacity(ghostOpacity), style: StrokeStyle(lineWidth: 0.75, dash: [4, 4]))
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
        }
    }

    private var ghostOpacityBar: some View {
        HStack(spacing: 10) {
            Text(ghostImage != nil ? "Day 1 Ghost" : "Align Grid")
                .font(TempoType.caption)
                .foregroundStyle(TempoTheme.viewfinderMuted)
            Slider(value: $ghostOpacity, in: 0.10...0.65)
                .tint(TempoTheme.viewfinderInk)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Capsule().fill(Color.black.opacity(0.55)))
    }

    // MARK: - Singing Teleprompter

    private var lyricsTeleprompterView: some View {
        ScrollView(.vertical, showsIndicators: false) {
            Text(piece.lyricsOrNotes)
                .font(TempoType.body)
                .foregroundStyle(TempoTheme.viewfinderInk.opacity(0.92))
                .lineSpacing(6)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .padding(.horizontal, 14)
        }
        .frame(maxHeight: 132)
        .background(
            RoundedRectangle(cornerRadius: TempoTheme.Radius.md, style: .continuous)
                .fill(Color.black.opacity(0.56))
        )
    }

    // MARK: - Bottom Studio Shutter Dock

    private var bottomStudioDock: some View {
        VStack(spacing: 16) {
            // Live Audio Gate & Timecode Strip
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(audioEngine.isPlayingActive ? TempoTheme.viewfinderInTune : TempoTheme.viewfinderCaution)
                        .frame(width: 7, height: 7)

                    Text(cameraEngine.isRecording
                         ? (audioEngine.isPlayingActive ? "Playing" : "Gate paused")
                         : (audioEngine.isPlayingActive ? "Hearing sound" : "Ready"))
                        .font(TempoType.caption.weight(.medium))
                        .foregroundStyle(TempoTheme.viewfinderInk)
                }

                if cameraEngine.isRecording {
                    Text("·")
                        .foregroundStyle(TempoTheme.viewfinderMuted)
                    Text(PracticeStatsCalculator.formatClock(activeSeconds))
                        .font(TempoType.hudReadout)
                        .foregroundStyle(TempoTheme.viewfinderInk)
                    Text("/ \(PracticeStatsCalculator.formatClock(elapsedSeconds))")
                        .font(TempoType.caption.monospacedDigit())
                        .foregroundStyle(TempoTheme.viewfinderMuted)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(Capsule().fill(Color.black.opacity(0.55)))

            // Mode Selector Rail (Timelapse · Take · Sing)
            HStack(spacing: 6) {
                ForEach(StudioCaptureMode.allCases) { mode in
                    Button {
                        guard !cameraEngine.isRecording else { return }
                        selectedMode = mode
                    } label: {
                        Text(mode.shortLabel)
                            .font(TempoType.caption.weight(selectedMode == mode ? .semibold : .regular))
                            .foregroundStyle(selectedMode == mode ? TempoTheme.viewfinderBlack : TempoTheme.viewfinderInk.opacity(0.8))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(selectedMode == mode ? TempoTheme.viewfinderInk : Color.clear)
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(cameraEngine.isRecording)
                }
            }
            .padding(3)
            .background(Capsule().fill(TempoTheme.viewfinderChrome.opacity(0.85)))

            // Shutter Row: Ghost (left) · Physical Shutter (center) · Pitch / Clap (right)
            HStack {
                // Left utility: Ghost Overlay Toggle
                Button {
                    HapticsManager.tap()
                    withAnimation(.easeOut(duration: 0.18)) {
                        showGhostOverlay.toggle()
                    }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: showGhostOverlay ? "square.on.square.fill" : "square.on.square")
                            .font(.title3)
                            .foregroundStyle(showGhostOverlay ? TempoTheme.viewfinderRec : TempoTheme.viewfinderInk)
                        Text("Ghost")
                            .font(TempoType.micro)
                            .foregroundStyle(TempoTheme.viewfinderMuted)
                    }
                    .frame(width: 64, height: 54)
                }
                .buttonStyle(.plain)

                Spacer()

                // Center Tactile Leica / Kino Shutter
                Button {
                    if cameraEngine.isRecording {
                        Task { await stopSessionAndPresentSummary() }
                    } else {
                        startSession(clapTriggered: false)
                    }
                } label: {
                    ZStack {
                        Circle()
                            .stroke(TempoTheme.viewfinderInk.opacity(0.92), lineWidth: 3.5)
                            .frame(width: 78, height: 78)

                        // Progress arc for 60s Clean Take / Sing clips
                        if cameraEngine.isRecording && selectedMode != .timelapse {
                            Circle()
                                .trim(from: 0, to: min(1.0, elapsedSeconds / AppConstants.Capture.maxCleanTakeDurationSeconds))
                                .stroke(TempoTheme.viewfinderRec, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                                .frame(width: 78, height: 78)
                        }

                        RoundedRectangle(cornerRadius: cameraEngine.isRecording ? 8 : 31, style: .continuous)
                            .fill(TempoTheme.viewfinderRec)
                            .frame(
                                width: cameraEngine.isRecording ? 30 : 62,
                                height: cameraEngine.isRecording ? 30 : 62
                            )
                            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: cameraEngine.isRecording)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(cameraEngine.isRecording ? "Stop recording" : "Start recording")

                Spacer()

                // Right utility: Pitch Ribbon Toggle
                Button {
                    HapticsManager.tap()
                    withAnimation(.easeOut(duration: 0.18)) {
                        showPitchTape.toggle()
                    }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: showPitchTape ? "tuningfork" : "tuningfork")
                            .font(.title3)
                            .foregroundStyle(showPitchTape ? TempoTheme.viewfinderInTune : TempoTheme.viewfinderInk)
                        Text("Pitch")
                            .font(TempoType.micro)
                            .foregroundStyle(TempoTheme.viewfinderMuted)
                    }
                    .frame(width: 64, height: 54)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, TempoTheme.Spacing.xl)
        }
    }

    // MARK: - Recording Lifecycle

    private func startSession(clapTriggered: Bool) {
        elapsedSeconds = 0
        activeSeconds = 0
        wasCurrentTakeClapTriggered = clapTriggered
        audioEngine.resetSessionMetrics()
        cameraEngine.startRecording(mode: selectedMode)

        sessionClockTask?.cancel()
        sessionClockTask = Task { [weak cameraEngine, weak audioEngine] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard let cameraEngine, let audioEngine, cameraEngine.isRecording else { break }
                elapsedSeconds += 0.25
                if audioEngine.isPlayingActive {
                    activeSeconds += 0.25
                }
                if selectedMode != .timelapse && elapsedSeconds >= AppConstants.Capture.maxCleanTakeDurationSeconds {
                    await stopSessionAndPresentSummary()
                    break
                }
            }
        }
    }

    private func handleDoubleClap() {
        guard clapTriggerEnabled else { return }
        HapticsManager.clapMarked()

        if !cameraEngine.isRecording {
            if selectedMode == .timelapse {
                selectedMode = .cleanTake
            }
            showClapToast("Clap heard — recording take")
            startSession(clapTriggered: true)
        } else {
            showClapToast("Clap heard — take saved")
            Task { await stopSessionAndPresentSummary() }
        }
    }

    private func showClapToast(_ text: String) {
        withAnimation(.easeOut(duration: 0.2)) {
            clapToastText = text
        }
        Task {
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            withAnimation(.easeIn(duration: 0.25)) {
                clapToastText = nil
            }
        }
    }

    private func stopSessionAndPresentSummary() async {
        sessionClockTask?.cancel()
        sessionClockTask = nil

        let total = max(1, elapsedSeconds)
        let active = max(min(activeSeconds, total), selectedMode != .timelapse ? total * 0.85 : activeSeconds)
        let dayNum = PracticeStatsCalculator.dayNumber(from: piece.createdAt, to: .now)
        let result = await cameraEngine.stopRecording(
            mode: selectedMode,
            pieceTitle: piece.title,
            dayNumber: dayNum,
            bpm: piece.currentBPM
        )

        var takeRelPath: String?
        var timelapseRelPath: String?
        switch result {
        case .cleanTake(let path, _):
            takeRelPath = path
        case .timelapse(let path, _):
            timelapseRelPath = path
        case .none:
            break
        }

        pendingSummary = SessionDraftSummary(
            mode: selectedMode,
            dayNumber: dayNum,
            totalSeconds: total,
            activeSeconds: active,
            bpm: piece.currentBPM,
            intonationAccuracy: audioEngine.inTuneSampleRatio,
            takeRelativePath: takeRelPath,
            timelapseRelativePath: timelapseRelPath,
            wasClapTriggered: wasCurrentTakeClapTriggered
        )
    }

    private func commitDraft(_ draft: SessionDraftSummary, updatedBPM: Int, note: String) {
        piece.currentBPM = updatedBPM
        piece.lastPracticedAt = .now

        let session = PracticeSession(
            startedAt: .now,
            totalSeconds: draft.totalSeconds,
            activeSeconds: draft.activeSeconds,
            bpm: updatedBPM,
            mode: draft.mode,
            avgIntonationAccuracy: draft.intonationAccuracy,
            timelapseRelativePath: draft.timelapseRelativePath,
            notes: note,
            piece: piece
        )
        modelContext.insert(session)

        if let relPath = draft.takeRelativePath {
            let take = PracticeTake(
                recordedAt: .now,
                dayNumber: draft.dayNumber,
                bpm: updatedBPM,
                durationSeconds: draft.totalSeconds,
                videoRelativePath: relPath,
                isCleanTake: true,
                wasClapTriggered: draft.wasClapTriggered,
                avgIntonationCents: draft.intonationAccuracy.map { (1.0 - $0) * 25.0 },
                note: note,
                piece: piece
            )
            modelContext.insert(take)

            let videoURL = take.videoURL
            let takeID = take.id
            let pieceID = piece.id
            let needsGhost = (piece.ghostFrameRelativePath == nil)

            Task {
                if let thumb = await GhostFrameStore.extractThumbnail(from: videoURL, takeID: takeID) {
                    take.thumbnailRelativePath = thumb
                }
                if needsGhost, let ghost = await GhostFrameStore.extractAndSaveGhost(from: videoURL, pieceID: pieceID) {
                    piece.ghostFrameRelativePath = ghost
                }
            }
        }
        HapticsManager.clapMarked()
    }
}

private struct StudioOptionsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var bpm: Int
    @Binding var visualPulse: Bool
    @Binding var audibleClick: Bool
    @Binding var showPitchTape: Bool
    @Binding var showLyrics: Bool
    @Binding var clapTriggerEnabled: Bool
    let hasLyrics: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section("Tempo & Pulse") {
                    TactileBPMDial(bpm: $bpm)
                        .padding(.vertical, 4)

                    Toggle("Visual pulse border", isOn: $visualPulse)
                    Toggle("Wired-headphone click", isOn: $audibleClick)
                }

                Section("Studio Guides") {
                    Toggle("Live pitch ribbon", isOn: $showPitchTape)
                    Toggle("Lyrics teleprompter", isOn: $showLyrics)
                        .disabled(!hasLyrics)
                    Toggle("Double-clap take trigger", isOn: $clapTriggerEnabled)
                }
            }
            .navigationTitle("Studio Controls")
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
