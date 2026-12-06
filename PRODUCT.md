# TempoCam — Product Truth

## What TempoCam Does
TempoCam turns an iPhone into a distraction-free music and vocal practice camera. Musicians and singers prop their phone up, practice with an automatic audio-gated clock and optional live pitch tape or scrolling lyrics, bookmark clean takes hands-free (via tap or double-clap), and export 1-tap vertical `Day 1 vs. Day N` split-screen progress reels.

## Core v1 Capabilities (100% Local-First, $0 Server)
1. **Piece & Mode Setup:** Track guitar, piano, vocals, violin, drums, bass, or custom instruments with target BPM and optional lyrics/chord sheet.
2. **Audio-Activity Timelapse Camera:** Foreground-only decimated timelapse (`AVAssetWriter`) paired with an `AVAudioEngine` active-playing gate that counts genuine playing time and pauses when resting or scrolling.
3. **Singing Mode:** Backing-track-safe audio session (`.mixWithOthers`) so songs from Spotify, Apple Music, or Files keep playing while filming, paired with a subtle auto-scrolling lyrics/chord teleprompter.
4. **Live Pitch & Intonation Ribbon:** On-device YIN autocorrelation pitch detector built on `Accelerate/vDSP` displaying live note name, cents deviation, and a 4-second stability ribbon.
5. **Ghost Framing Overlay:** Semi-transparent Day 1 silhouette layered over the live camera viewfinder so every daily clip lines up cleanly.
6. **Hands-Free Clap Marker & 1-Tap Clean Take:** Tap or double-clap to trigger/bookmark clean 15–60s video takes tagged with piece, BPM, and date.
7. **Day 1 vs. Day N Split-Screen Reel Exporter:** On-device `AVMutableComposition` vertical 9:16 renderer placing Day 1 and latest takes side-by-side or stacked with burnt-in Day/BPM/hours telemetry.
8. **StoreKit 2 Freemium:** Free tier includes 1 active piece, full camera/pitch studio, and watermarked reel exports. TempoCam Pro ($2.99/mo or $19.99/yr with 7-day trial) unlocks unlimited pieces, watermark-free exports, and full timeline insights.
