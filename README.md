# TempoCam

**Film the work. Hear the proof.**

TempoCam is a native iOS practice camera, live vocal/instrument intonation studio, private friend-group practice roll (CloudKit), Home Screen heatmap widget, and 1-tap vertical `Day 1 vs. Day N` / multi-day montage reel maker for musicians and singers.

---

## Core Capabilities

- **Audio-Gated Timelapse Camera (`AVFoundation` + `AVAudioEngine`):** Foreground-only decimated timelapses (`AVAssetWriter`) with selectable `10× / 15× / 30×` speeds, `.5× / 1× / 2×` multi-camera lens switching, tap-to-focus/exposure, screen wake-lock while filming, background auto-finalization, and automatic audio recovery across phone calls and AirPods route changes.
- **Singing Mode (Backing-Track-Safe Audio + Teleprompter):** Configures `.playAndRecord` with `.mixWithOthers` so Spotify, Apple Music, or Files backing tracks keep playing while filming, alongside a subtle scrolling lyrics/chords overlay.
- **Live Pitch & Intonation Ribbon (`Accelerate/vDSP`):** Real-time on-device YIN monophonic pitch detector (65 Hz–1,100 Hz) rendering a 4-second Canvas intonation trace (`-50¢` to `+50¢`) that locks Tuned Spruce within `±12¢`.
- **Day 1 Ghost Framing Overlay:** Extracts a reference frame from your baseline take and layers it softly over the OLED camera viewfinder so every daily video lines up cleanly.
- **Hands-Free Double-Clap Take Trigger:** High-crest acoustic transient detector lets you start or save clean 15–60s takes hands-free without touching the screen.
- **1-Tap 9:16 Split, Stacked & Auto Multi-Day Montage Reels:** Custom `CoreImage` `AVVideoCompositing` pipelines (`SplitReelVideoCompositor` & `MontageVideoCompositor`) rendering 1080×1920 vertical MP4 reels with burnt-in Day/BPM/active-hours HUD, sequential Day 1 → Day N audio handoff, and automatic multi-day chapter montages (up to 15 clips).
- **Burnt-In Timelapse HUD & Transparent Story Sticker:** Burns a crisp Latent-style active-clock, piece title, Day, and streak overlay onto saved Timelapses, plus 1-tap transparent PNG Story Stickers copied straight to the clipboard for Instagram Stories & TikTok.
- **Private Friend Groups (`CloudKit`):** Invite-only 6-character code groups (no logins, no public feed) with a Today check-in strip, automatic network-optimized clip compression before upload, private video roll, kudos, and Leave Group / Delete Post controls powered natively by Apple CloudKit.
- **Smart Daily Reminders & Storage Hygiene:** Optional local-only evening practice reminder (`UNUserNotificationCenter`) that automatically skips any day you have already practiced, plus automatic 24-hour stale export pruning and on-device storage cleanup in Settings.
- **Home Screen Practice Heatmap Widget (`WidgetKit`):** Adaptive Small & Medium widgets synced via App Group (`group.com.fayadhkader.tempocam`) displaying your live practice streak and heatmap with a 1-tap `tempocam://practice` camera launch.
- **StoreKit 2 Freemium:** Free tier includes 1 active piece, full Studio camera/pitch tools, and watermarked exports. TempoCam Pro ($2.99/mo or $19.99/yr with 7-day trial) unlocks unlimited pieces and watermark-free reels.

---

## Design Language ("Studio Reel")

Designed from the ground up to avoid generic AI-generated templates (full rules in [DESIGN.md](DESIGN.md)):

- **Adaptive Light & Dark Library:** Warm sheet-music paper (`#F7F5F0`) in Light Mode and neutral control-room obsidian (`#0D0D0E`) in Dark Mode with Studio Vermilion (`#D63D2A` / `#F0523E`) REC tally accents.
- **Always-OLED Camera Darkroom:** Pitch-black (`#000000`) tactile viewfinder inspired by Halide, Kino, and Latent with an etched haptic `TactileBPMDial`, bare SF Symbols, native Dynamic Type, and zero SaaS card chrome.

---

## Architecture

```text
Shared/
└── WidgetSnapshotStore.swift   # App Group UserDefaults bridge (App <-> WidgetKit)

TempoCamWidgets/
└── TempoCamWidget.swift        # Small & Medium Home Screen heatmap widgets + tempocam://practice

TempoCam/
├── App/                        # TempoCamApp (deep links), RootTabView, SwiftData container
├── Core/
│   ├── AppConstants.swift
│   └── DesignSystem/           # TempoTheme, TempoType, HapticsManager
├── Models/                     # PracticePiece, PracticeSession, PracticeTake, GroupModels, PracticeStatsCalculator
├── Components/                 # TactileBPMDial, PracticeHeatmapGrid, PitchTapeView
├── Services/
│   ├── Audio/                  # PitchDetector (vDSP YIN), ActivePlayingGate, StudioAudioEngine
│   ├── Camera/                 # StudioCameraEngine, GhostFrameStore
│   ├── Export/                 # SplitReelExporter, MontageReelExporter, TimelapseOverlayExporter, StoryStickerRenderer
│   ├── Groups/                 # CloudKitGroupService (private invite-code groups)
│   └── StoreKit/               # ProEntitlementManager
├── Features/
│   ├── Onboarding/             # 1-screen setup + optional sample studio seeder
│   ├── Library/                # RepertoireView, PieceDetailView, PieceEditorSheet
│   ├── Groups/                 # GroupsView, GroupDetailView (Today check-ins + private video roll)
│   ├── Studio/                 # StudioCameraView, CameraPreviewView, SessionSummarySheet
│   ├── Reels/                  # ReelStudioView (Split, Stacked & Auto Multi-Day Montage)
│   ├── Paywall/                # TempoCamProSheet (StoreKit 2)
│   └── Settings/               # Audio gate, clap trigger, Ghost opacity calibration
└── Resources/                  # Info.plist, PrivacyInfo.xcprivacy, TempoCam.entitlements, TempoCam.storekit, Assets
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
3. Run the full unit test suite (30 tests covering YIN pitch detection, RMS gate & double-clap detection, streak/heatmap math, multi-camera lens & timelapse speed presets, smart skip-today reminders, storage hygiene, CloudKit group models, Widget snapshot bridge, StoreKit gating, transparent Story Sticker rendering, and end-to-end 1080×1920 MP4 Split, Montage, and Timelapse HUD exports):
   ```bash
   xcodebuild test -project TempoCam.xcodeproj -scheme TempoCam -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
   ```
