# TempoCam Design System — "Studio Reel"

TempoCam is a native iOS 26 practice camera, live vocal/instrument pitch studio, and Day 1 vs. Day N progress reel maker. Its visual language combines the quiet editorial warmth of an analog music notebook with the razor-sharp darkroom precision of a pro cinema camera.

## Anti-Vibecoding Craft Rules

1. **Two intentional physical spaces:**
   - **Library, Piece Timeline, Reels, Settings:** Adaptive Light & Dark Mode matching iOS System Appearance (warm sheet-music paper in Light, neutral control-room slate in Dark).
   - **Studio Camera Viewfinder:** Always pitch-black OLED (`#000000`) so framing, ghost alignment, and live pitch traces stay legible under stage, bedroom, or desk lighting.
2. **Zero SaaS card chrome:** No ALL-CAPS tracked eyebrows above headings, no colored circles around SF Symbols, no nested cards inside cards, no neon purple gradients, no radial card glows, and no emojis or `sparkles` clichés.
3. **Human musician copy:** Controls name their action in 1–3 plain words (`Practice`, `Clean Take`, `Sing`, `Ghost`, `Pitch`, `Split Reel`). Never surface SDK names, AI hype, or em-dash marketing filler.
4. **Native iOS first:** Use system `TabView`, `NavigationStack`, grouped `List`/`Form`, `.sheet`, `.fullScreenCover`, swipe actions, and Dynamic Type throughout. Reserve custom gestures strictly for tactile studio controls (`TactileBPMDial`, ghost opacity slider, reel scrubber).
5. **Tactile haptics:** Every BPM tick, shutter start/stop, clap-marker capture, and mode switch carries a subtle calibrated `UIImpactFeedbackGenerator` or `UISelectionFeedbackGenerator` click.

## Color Tokens (`TempoTheme`)

| Token | Light Mode | Dark Mode | Role |
|---|---|---|---|
| `canvas` | `#F7F5F0` | `#0D0D0E` | Primary screen backdrop (sheet paper / control room) |
| `surface` | `#FFFFFF` | `#171719` | Grouped sections and primary rows |
| `surfaceElevated` | `#EDEAE2` | `#222226` | Secondary controls, segmented chips, fields |
| `accent` | `#D63D2A` | `#F0523E` | Studio Vermilion (REC tally, primary CTA, heatmap intensity) |
| `inTune` | `#247353` | `#45B285` | Tuned Spruce (active audio gate lock & within ±12 cents pitch lock) |
| `caution` | `#B87A1F` | `#E3A94B` | Warm Brass (idle gate pause, slight pitch drift) |
| `textPrimary` | `#141413` | `#F4F3EF` | High-contrast graphite / warm white ink |
| `textSecondary` | `#5A5852` | `#A2A098` | Secondary metadata (≥ 6:1 contrast) |
| `textTertiary` | `#7A776F` | `#7D7B74` | Quiet timestamps & axis labels |
| `divider` | `#E3DFD6` | `#27272B` | 0.5pt hairline rules |

## Typography (`TempoType`)

- **Display Titles:** `SF Pro Display` Semibold with subtle `-0.02em` tracking for top-level headers and editorial reel burn-ins.
- **UI & Forms:** Native `SF Pro` Text styles with Dynamic Type support (11pt strict floor). Inputs always use regular `SF Pro` — never monospace typewriter fonts inside text fields.
- **Telemetry & Timecodes:** `SF Pro` with `.monospacedDigit()` strictly for live clocks (`04:12`), BPM (`108 BPM`), cents deviation (`-3¢`), and active-practice percentages (`86%`).

## Signature Visual Components

- **`PracticeHeatmapGrid`:** Latent-inspired daily consistency grid scaled in Studio Vermilion density steps.
- **`TactileBPMDial`:** Horizontal etched ruler dial with weighted haptic detents from 40 to 220 BPM.
- **`PitchTapeView`:** Real-time Canvas scrolling pitch ribbon (`-50¢` to `+50¢`) locking Tuned Spruce on target pitch.
- **`GhostOverlayLayer`:** Semi-transparent Day 1 reference silhouette aligned over the viewfinder for repeatable framing.
- **`ReelFramePreview`:** True 9:16 vertical split-screen compositor preview with dark-glass Day 1 → Day N burn-in HUD.
