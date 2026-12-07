# TempoCam

**Film the work. Hear the proof.**

TempoCam is a native iOS practice camera, live vocal/instrument intonation studio, and 1-tap vertical `Day 1 vs. Day N` split-screen reel maker for musicians and singers—100% local-first with zero servers or accounts.

---

## Core Capabilities

- **Audio-Gated Timelapse Camera (`AVFoundation` + `AVAudioEngine`):** Foreground-only decimated timelapses (`AVAssetWriter`) paired with a calibrated RMS energy gate that pauses your practice clock whenever you rest or scroll.
- **Singing Mode (Backing-Track-Safe Audio + Teleprompter):** Configures `.playAndRecord` with `.mixWithOthers` so Spotify, Apple Music, or Files backing tracks keep playing while filming, alongside a subtle scrolling lyrics/chords overlay.
- **Live Pitch & Intonation Ribbon (`Accelerate/vDSP`):** Real-time on-device YIN monophonic pitch detector (65 Hz–1,100 Hz) rendering a 4-second Canvas intonation trace (`-50¢` to `+50¢`) that locks Tuned Spruce within `±12¢`.
- **Day 1 Ghost Framing Overlay:** Extracts a reference frame from your baseline take and layers it softly over the OLED camera viewfinder so every daily video lines up cleanly.
- **Hands-Free Double-Clap Take Trigger:** High-crest acoustic transient detector lets you start or save clean 15–60s takes hands-free without touching the screen.
- **1-Tap 9:16 `Day 1 vs. Day N` Split-Screen Reel Exporter:** Custom `CoreImage` `AVVideoCompositing` pipeline (`SplitReelVideoCompositor`) rendering 1080×1920 Split or Stacked vertical MP4 reels with burnt-in Day/BPM/active-hours HUD and sequential Day 1 → Day N audio handoff.
- **StoreKit 2 Freemium:** Free tier includes 1 active piece, full Studio camera/pitch tools, and watermarked exports. TempoCam Pro ($2.99/mo or $19.99/yr with 7-day trial) unlocks unlimited pieces and watermark-free reels.

---

## Design Language ("Studio Reel")

Designed from the ground up to avoid generic AI-generated templates (full rules in [DESIGN.md](DESIGN.md)):

- **Adaptive Light & Dark Library:** Warm sheet-music paper (`#F7F5F0`) in Light Mode and neutral control-room obsidian (`#0D0D0E`) in Dark Mode with Studio Vermilion (`#D63D2A` / `#F0523E`) REC tally accents.
- **Always-OLED Camera Darkroom:** Pitch-black (`#000000`) tactile viewfinder inspired by Halide, Kino, and Latent with an etched haptic `TactileBPMDial`, bare SF Symbols, native Dynamic Type, and zero SaaS card chrome.

---

## Architecture

```text
TempoCam/
├── App/                  # TempoCamApp, RootTabView, SwiftData container
├── Core/
│   ├── AppConstants.swift
│   └── DesignSystem/     # TempoTheme, TempoType, HapticsManager
├── Models/               # PracticePiece, PracticeSession, PracticeTake, PracticeStatsCalculator
├── Components/           # TactileBPMDial, PracticeHeatmapGrid, PitchTapeView
├── Services/
│   ├── Audio/            # PitchDetector (vDSP YIN), ActivePlayingGate, StudioAudioEngine
│   ├── Camera/           # StudioCameraEngine, GhostFrameStore
│   ├── Export/           # SplitReelExporter (CoreImage AVVideoCompositing)
│   └── StoreKit/         # ProEntitlementManager
├── Features/
│   ├── Onboarding/       # Two-step setup + optional sample studio seeder
│   ├── Library/          # RepertoireView, PieceDetailView, PieceEditorSheet
│   ├── Studio/           # StudioCameraView, CameraPreviewView, SessionSummarySheet
│   ├── Reels/            # ReelStudioView (live 9:16 Split/Stacked preview & export)
│   ├── Paywall/          # TempoCamProSheet (StoreKit 2)
│   └── Settings/         # Audio gate, clap trigger, Ghost opacity calibration
└── Resources/            # Info.plist, PrivacyInfo.xcprivacy, TempoCam.storekit, Assets
```

---

## Local Setup & Testing

1. Copy the local signing template:
   ```bash
   cp Config/Secrets.xcconfig.example Config/Secrets.xcconfig
   ```
   Set `DEVELOPMENT_TEAM` in gitignored `Config/Secrets.xcconfig`.
2. Regenerate `TempoCam.xcodeproj` anytime files are added:
   ```bash
   python3 scripts/generate_xcodeproj.py
   ```
3. Run the full unit test suite (13 tests covering YIN pitch detection, RMS gate & double-clap detection, streak/heatmap math, StoreKit gating, and end-to-end 1080×1920 MP4 reel export):
   ```bash
   xcodebuild test -project TempoCam.xcodeproj -scheme TempoCam -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
   ```
