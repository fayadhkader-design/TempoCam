import SwiftData
import SwiftUI

struct StudioCameraView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Environment(CloudKitGroupService.self) private var groupService
    @Environment(ProEntitlementManager.self) private var entitlement

    @AppStorage("gateThresholdDB") private var gateThresholdDB: Double = Double(AppConstants.Audio.defaultGateThresholdDB)
    @AppStorage("clapTriggerEnabled") private var clapTriggerEnabled: Bool = true
    @AppStorage("defaultGhostOpacity") private var defaultGhostOpacity: Double = AppConstants.Capture.defaultGhostOpacity
    @AppStorage("timelapseSpeed") private var timelapseSpeedRaw: String = TimelapseSpeedPreset.standard15x.rawValue

    @Bindable var piece: PracticePiece

    @State private var cameraEngine = StudioCameraEngine()
    @State private var audioEngine = StudioAudioEngine()

    // Simple 2-mode camera: Timelapse (Latent-style session) or Clean Clip (Day 1 vs Today)
    @State private var selectedMode: StudioCaptureMode
    @State private var showGhostOverlay = false
    @State private var ghostOpacity: Double = AppConstants.Capture.defaultGhostOpacity
    @State private var singOverlayActive: Bool
    @State private var showToolsSheet = false
    @State private var clapToastText: String?
    @State private var focusReticlePoint: CGPoint?
    @State private var focusReticleTask: Task<Void, Never>?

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

    private var primaryModes: [StudioCaptureMode] {
        [.timelapse, .cleanTake]
    }

    init(piece: PracticePiece) {
        self.piece = piece
        let isVocal = piece.instrument.prefersSingingMode
        _selectedMode = State(initialValue: isVocal ? .cleanTake : .timelapse)
        _singOverlayActive = State(initialValue: isVocal)
    }

    var body: some View {
        ZStack {
            TempoTheme.viewfinderBlack.ignoresSafeArea()

            // Live camera feed or clean Simulator darkroom backdrop
            if cameraEngine.isSimulatorFallback || !cameraEngine.isSessionReady {
                SimulatorViewfinderBackdrop(pieceTitle: piece.title, instrument: piece.instrument)
            } else {
                CameraPreviewRepresentable(session: cameraEngine.captureSession) { viewPoint, devicePoint in
                    cameraEngine.focusAndExpose(at: devicePoint)
                    showFocusReticle(at: viewPoint)
                }
                .ignoresSafeArea()
            }

            if let reticlePoint = focusReticlePoint {
                FocusReticleView(point: reticlePoint)
                    .transition(.opacity.combined(with: .scale(scale: 1.15)))
            }

            // Optical Day 1 Ghost Framing Overlay (only when toggled on)
            if showGhostOverlay {
                ghostOverlayLayer
            }

            // Optional silent visual beat pulse border (off by default until enabled in Tools)
            if audioEngine.visualPulseActive && audioEngine.isBeatFlashing {
                RoundedRectangle(cornerRadius: 42, style: .continuous)
                    .stroke(TempoTheme.viewfinderRec.opacity(0.42), lineWidth: 2.5)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }

            // Subtle top & bottom legibility scrims
            VStack(spacing: 0) {
                LinearGradient(
                    colors: [Color.black.opacity(0.68), Color.clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 130)

                Spacer()

                LinearGradient(
                    colors: [Color.clear, Color.black.opacity(0.82)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 230)
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)

            // Clean, open camera HUD
            VStack(spacing: 12) {
                topBar

                if singOverlayActive {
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
                    .background(Capsule().fill(TempoTheme.viewfinderInTune.opacity(0.88)))
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
                }

                Spacer()

                if singOverlayActive && hasLyrics {
                    lyricsTeleprompterView
                        .padding(.horizontal, TempoTheme.Spacing.md)
                        .transition(.opacity)
                }

                bottomStudioDock
            }
            .padding(.bottom, 14)
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(true)
        .task {
            ghostOpacity = defaultGhostOpacity
            cameraEngine.timelapseSpeed = TimelapseSpeedPreset.fromStored(timelapseSpeedRaw)
            audioEngine.bpm = piece.currentBPM
            audioEngine.visualPulseActive = false
            audioEngine.gateThresholdDB = Float(gateThresholdDB)
            audioEngine.pitchTrackingEnabled = singOverlayActive
            audioEngine.onDoubleClap = { handleDoubleClap() }

            await cameraEngine.prepare()
            // Always keep backing-track-safe audio active so Spotify/Apple Music never cuts out
            await audioEngine.start(backingTrackSafe: true)
        }
        .onChange(of: timelapseSpeedRaw) { _, raw in
            cameraEngine.timelapseSpeed = TimelapseSpeedPreset.fromStored(raw)
        }
        .onChange(of: singOverlayActive) { _, enabled in
            audioEngine.pitchTrackingEnabled = enabled
        }
        .onChange(of: piece.currentBPM) { _, newBPM in
            audioEngine.bpm = newBPM
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background && cameraEngine.isRecording {
                let bgTaskID = UIApplication.shared.beginBackgroundTask(withName: "FinalizePracticeRecording") {}
                Task {
                    await stopSessionAndPresentSummary()
                    UIApplication.shared.endBackgroundTask(bgTaskID)
                }
            }
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            sessionClockTask?.cancel()
            audioEngine.stop()
            cameraEngine.teardown()
        }
        .sheet(isPresented: $showToolsSheet) {
            StudioToolsSheet(
                bpm: $piece.currentBPM,
                visualPulse: $audioEngine.visualPulseActive,
                audibleClick: $audioEngine.audibleClickEnabled,
                ghostOpacity: $ghostOpacity,
                clapTriggerEnabled: $clapTriggerEnabled,
                timelapseSpeed: Binding(
                    get: { TimelapseSpeedPreset.fromStored(timelapseSpeedRaw) },
                    set: { timelapseSpeedRaw = $0.rawValue }
                )
            )
            .presentationDetents([.medium, .large])
        }
        .sheet(item: $pendingSummary) { draft in
            SessionSummarySheet(piece: piece, draft: draft) { note, groupID in
                commitDraft(draft, note: note, shareToGroupID: groupID)
                dismiss()
            } onDiscard: {
                pendingSummary = nil
            }
            .environment(groupService)
            .environment(entitlement)
        }
    }

    // MARK: - Minimal Top Bar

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
                    .background(Circle().fill(Color.black.opacity(0.42)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close camera")

            Spacer()

            Text(piece.title)
                .font(TempoType.rowTitle)
                .foregroundStyle(TempoTheme.viewfinderInk)
                .lineLimit(1)

            Spacer()

            HStack(spacing: 6) {
                Button {
                    cameraEngine.flipCamera()
                } label: {
                    Image(systemName: "arrow.triangle.2.circlepath.camera")
                        .font(.body.weight(.medium))
                        .foregroundStyle(TempoTheme.viewfinderInk)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(Color.black.opacity(0.42)))
                }
                .buttonStyle(.plain)
                .disabled(cameraEngine.isRecording)
                .opacity(cameraEngine.isRecording ? 0.35 : 1)
                .accessibilityLabel("Flip camera")

                Button {
                    HapticsManager.tap()
                    showToolsSheet = true
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(TempoTheme.viewfinderInk)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(Color.black.opacity(0.42)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("More camera tools")
            }
        }
        .padding(.horizontal, TempoTheme.Spacing.md)
        .padding(.top, 8)
    }

    // MARK: - Ghost Overlay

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
            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height
                Path { path in
                    path.move(to: CGPoint(x: w / 3, y: h * 0.18))
                    path.addLine(to: CGPoint(x: w / 3, y: h * 0.76))
                    path.move(to: CGPoint(x: 2 * w / 3, y: h * 0.18))
                    path.addLine(to: CGPoint(x: 2 * w / 3, y: h * 0.76))
                    path.move(to: CGPoint(x: w * 0.12, y: h * 0.47))
                    path.addLine(to: CGPoint(x: w * 0.88, y: h * 0.47))
                }
                .stroke(TempoTheme.viewfinderInk.opacity(ghostOpacity), style: StrokeStyle(lineWidth: 0.75, dash: [4, 4]))
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
        }
    }

    // MARK: - Singing Lyrics Cue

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
        .frame(maxHeight: 124)
        .background(
            RoundedRectangle(cornerRadius: TempoTheme.Radius.md, style: .continuous)
                .fill(Color.black.opacity(0.56))
        )
    }

    // MARK: - Minimal Bottom Dock (Latent x iPhone Camera)

    private var bottomStudioDock: some View {
        VStack(spacing: 16) {
            // Only show live clock while recording — clean viewfinder when idle
            if cameraEngine.isRecording {
                HStack(spacing: 8) {
                    Circle()
                        .fill(audioEngine.isPlayingActive ? TempoTheme.viewfinderInTune : TempoTheme.viewfinderCaution)
                        .frame(width: 7, height: 7)

                    Text(PracticeStatsCalculator.formatClock(activeSeconds))
                        .font(TempoType.hudReadout)
                        .foregroundStyle(TempoTheme.viewfinderInk)

                    if !audioEngine.isPlayingActive {
                        Text("Paused")
                            .font(TempoType.caption)
                            .foregroundStyle(TempoTheme.viewfinderMuted)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(Capsule().fill(Color.black.opacity(0.58)))
                .transition(.opacity)
            }

            // Quiet optical zoom pills (.5x / 1x / 2x) matching Apple Camera ergonomics
            HStack(spacing: 4) {
                ForEach(cameraEngine.availableLenses) { lens in
                    let isSelected = cameraEngine.selectedLens == lens
                    Button {
                        cameraEngine.setLens(lens)
                    } label: {
                        Text(lens.label)
                            .font(.system(size: 11, weight: isSelected ? .bold : .medium).monospacedDigit())
                            .foregroundStyle(isSelected ? TempoTheme.viewfinderRec : TempoTheme.viewfinderInk.opacity(0.84))
                            .frame(width: 30, height: 26)
                            .background(
                                Circle()
                                    .fill(isSelected ? Color.black.opacity(0.72) : Color.clear)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Zoom \(lens.label)")
                }
            }
            .padding(3)
            .background(Capsule().fill(Color.black.opacity(0.42)))

            // Simple 2-mode pill: Timelapse | Clip
            HStack(spacing: 4) {
                ForEach(primaryModes) { mode in
                    Button {
                        guard !cameraEngine.isRecording else { return }
                        HapticsManager.tick()
                        selectedMode = mode
                    } label: {
                        Text(mode == .timelapse ? "Timelapse" : "Clip")
                            .font(TempoType.caption.weight(selectedMode == mode ? .semibold : .regular))
                            .foregroundStyle(selectedMode == mode ? TempoTheme.viewfinderBlack : TempoTheme.viewfinderInk.opacity(0.8))
                            .padding(.horizontal, 18)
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

            // Tactile Shutter Row: Ghost | Shutter | Sing
            HStack {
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

                        if cameraEngine.isRecording && selectedMode == .cleanTake {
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

                Button {
                    HapticsManager.tap()
                    withAnimation(.easeOut(duration: 0.18)) {
                        singOverlayActive.toggle()
                    }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: singOverlayActive ? "mic.fill" : "mic")
                            .font(.title3)
                            .foregroundStyle(singOverlayActive ? TempoTheme.viewfinderInTune : TempoTheme.viewfinderInk)
                        Text("Sing")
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
        UIApplication.shared.isIdleTimerDisabled = true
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
                if selectedMode == .cleanTake && elapsedSeconds >= AppConstants.Capture.maxCleanTakeDurationSeconds {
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
            selectedMode = .cleanTake
            showClapToast("Recording clip")
            startSession(clapTriggered: true)
        } else {
            showClapToast("Clip saved")
            Task { await stopSessionAndPresentSummary() }
        }
    }

    private func showFocusReticle(at point: CGPoint) {
        focusReticleTask?.cancel()
        withAnimation(.easeOut(duration: 0.14)) {
            focusReticlePoint = point
        }
        focusReticleTask = Task {
            try? await Task.sleep(nanoseconds: 850_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.24)) {
                focusReticlePoint = nil
            }
        }
    }

    private func showClapToast(_ text: String) {
        withAnimation(.easeOut(duration: 0.2)) {
            clapToastText = text
        }
        Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            withAnimation(.easeIn(duration: 0.25)) {
                clapToastText = nil
            }
        }
    }

    private func stopSessionAndPresentSummary() async {
        UIApplication.shared.isIdleTimerDisabled = false
        sessionClockTask?.cancel()
        sessionClockTask = nil

        let total = max(1, elapsedSeconds)
        let active = max(min(activeSeconds, total), selectedMode == .cleanTake ? total * 0.88 : activeSeconds)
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

        let effectiveMode: StudioCaptureMode = singOverlayActive ? .sing : selectedMode
        pendingSummary = SessionDraftSummary(
            mode: effectiveMode,
            dayNumber: dayNum,
            totalSeconds: total,
            activeSeconds: active,
            bpm: piece.currentBPM,
            intonationAccuracy: singOverlayActive ? audioEngine.inTuneSampleRatio : nil,
            takeRelativePath: takeRelPath,
            timelapseRelativePath: timelapseRelPath,
            wasClapTriggered: wasCurrentTakeClapTriggered
        )
    }

    private func commitDraft(_ draft: SessionDraftSummary, note: String, shareToGroupID: String?) {
        piece.lastPracticedAt = .now

        let session = PracticeSession(
            startedAt: .now,
            totalSeconds: draft.totalSeconds,
            activeSeconds: draft.activeSeconds,
            bpm: draft.bpm,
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
                bpm: draft.bpm,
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

        if let groupID = shareToGroupID {
            let sharedURL = draft.recordedVideoURL
            let title = piece.title
            let dayNum = draft.dayNumber
            let active = draft.activeSeconds
            let mode = draft.mode
            let svc = groupService
            Task {
                try? await svc.postSessionToGroup(
                    groupID: groupID,
                    pieceTitle: title,
                    dayNumber: dayNum,
                    activeSeconds: active,
                    mode: mode,
                    videoURL: sharedURL,
                    note: note
                )
            }
        }

        HapticsManager.clapMarked()
    }
}

private struct StudioToolsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var bpm: Int
    @Binding var visualPulse: Bool
    @Binding var audibleClick: Bool
    @Binding var ghostOpacity: Double
    @Binding var clapTriggerEnabled: Bool
    @Binding var timelapseSpeed: TimelapseSpeedPreset

    var body: some View {
        NavigationStack {
            Form {
                Section("Tempo") {
                    TactileBPMDial(bpm: $bpm)
                        .padding(.vertical, 4)

                    Toggle("Visual beat pulse", isOn: $visualPulse)
                    Toggle("Metronome click (wired)", isOn: $audibleClick)
                }

                Section("Camera") {
                    HStack {
                        Text("Timelapse speed")
                        Spacer()
                        Picker("Timelapse speed", selection: $timelapseSpeed) {
                            ForEach(TimelapseSpeedPreset.allCases) { preset in
                                Text(preset.label).tag(preset)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 176)
                    }

                    Toggle("Double-clap to start clip", isOn: $clapTriggerEnabled)

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Ghost visibility")
                            Spacer()
                            Text("\(Int((ghostOpacity * 100).rounded()))%")
                                .font(TempoType.metricCompact)
                                .foregroundStyle(TempoTheme.textSecondary)
                        }
                        Slider(value: $ghostOpacity, in: 0.12...0.60)
                            .tint(TempoTheme.accent)
                    }
                }
            }
            .navigationTitle("Camera Tools")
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
