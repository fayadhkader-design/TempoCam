import SwiftData
import SwiftUI

struct OnboardingView: View {
    @Environment(\.modelContext) private var modelContext
    @Binding var hasCompletedOnboarding: Bool

    @State private var step = 0
    @State private var firstTitle = ""
    @State private var firstInstrument: InstrumentCategory = .guitar
    @State private var startingBPM = AppConstants.Audio.defaultBPM
    @State private var isSeeding = false

    var body: some View {
        ZStack {
            TempoTheme.canvas.ignoresSafeArea()

            VStack(alignment: .leading, spacing: TempoTheme.Spacing.lg) {
                if step == 0 {
                    introStep
                } else {
                    setupStep
                }
            }
            .padding(.horizontal, TempoTheme.Spacing.lg)
            .padding(.vertical, TempoTheme.Spacing.lg)
        }
        .animation(.easeOut(duration: 0.24), value: step)
    }

    private var introStep: some View {
        VStack(alignment: .leading, spacing: TempoTheme.Spacing.lg) {
            Spacer()

            // Minimal geometric studio viewfinder mark
            ZStack {
                Circle()
                    .stroke(TempoTheme.textPrimary.opacity(0.18), lineWidth: 1.5)
                    .frame(width: 72, height: 72)

                Circle()
                    .stroke(TempoTheme.textPrimary, lineWidth: 3)
                    .frame(width: 50, height: 50)

                Circle()
                    .fill(TempoTheme.accent)
                    .frame(width: 22, height: 22)
            }

            VStack(alignment: .leading, spacing: TempoTheme.Spacing.sm) {
                Text("Film the work.\nHear the proof.")
                    .font(TempoType.displayTitle)
                    .tracking(-0.5)
                    .foregroundStyle(TempoTheme.textPrimary)

                Text("Prop up your phone, play or sing, and let TempoCam track active playing time, align your Day 1 Ghost frame, and export vertical Day 1 vs. Today reels.")
                    .font(TempoType.body)
                    .foregroundStyle(TempoTheme.textSecondary)
                    .lineSpacing(3)
            }

            VStack(alignment: .leading, spacing: 14) {
                capabilityLine(symbol: "timelapse", text: "Audio-gated clock pauses when you stop playing")
                capabilityLine(symbol: "tuningfork", text: "Live pitch ribbon and backing-track-safe Singing Mode")
                capabilityLine(symbol: "hands.clap", text: "Double-clap to save clean takes hands-free")
            }
            .padding(.top, 4)

            Spacer()

            VStack(spacing: 12) {
                Button {
                    HapticsManager.tap()
                    step = 1
                } label: {
                    Text("Set up first piece")
                        .font(TempoType.rowTitle)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background(
                            RoundedRectangle(cornerRadius: TempoTheme.Radius.md, style: .continuous)
                                .fill(TempoTheme.accent)
                        )
                }
                .buttonStyle(.plain)

                Button {
                    Task {
                        isSeeding = true
                        await SampleStudioSeeder.seedIfNeeded(into: modelContext, force: true)
                        isSeeding = false
                        HapticsManager.clapMarked()
                        hasCompletedOnboarding = true
                    }
                } label: {
                    Text(isSeeding ? "Loading sample studio…" : "Explore with sample repertoire")
                        .font(TempoType.secondary.weight(.medium))
                        .foregroundStyle(TempoTheme.textSecondary)
                        .frame(height: 44)
                }
                .buttonStyle(.plain)
                .disabled(isSeeding)
            }
        }
    }

    private var setupStep: some View {
        VStack(alignment: .leading, spacing: TempoTheme.Spacing.lg) {
            HStack {
                Button {
                    step = 0
                } label: {
                    Label("Back", systemImage: "chevron.left")
                        .font(TempoType.secondary.weight(.medium))
                        .foregroundStyle(TempoTheme.textSecondary)
                }
                .buttonStyle(.plain)
                Spacer()
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("What are you learning?")
                    .font(TempoType.displayTitle)
                    .tracking(-0.4)
                    .foregroundStyle(TempoTheme.textPrimary)

                Text("You can change tempo or add lyrics anytime.")
                    .font(TempoType.secondary)
                    .foregroundStyle(TempoTheme.textSecondary)
            }

            VStack(alignment: .leading, spacing: TempoTheme.Spacing.md) {
                TextField("Song, riff, or vocal piece", text: $firstTitle)
                    .font(TempoType.body)
                    .padding(.horizontal, 14)
                    .frame(height: 48)
                    .background(
                        RoundedRectangle(cornerRadius: TempoTheme.Radius.md, style: .continuous)
                            .fill(TempoTheme.surface)
                    )

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(InstrumentCategory.allCases) { item in
                            Button {
                                HapticsManager.tick()
                                firstInstrument = item
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: item.symbolName)
                                        .font(.caption)
                                    Text(item.rawValue)
                                        .font(TempoType.caption.weight(.medium))
                                }
                                .foregroundStyle(firstInstrument == item ? .white : TempoTheme.textPrimary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 9)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(firstInstrument == item ? TempoTheme.textPrimary : TempoTheme.surface)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Starting tempo")
                        .font(TempoType.caption)
                        .foregroundStyle(TempoTheme.textSecondary)
                    TactileBPMDial(bpm: $startingBPM)
                }
                .padding(TempoTheme.Spacing.md)
                .background(
                    RoundedRectangle(cornerRadius: TempoTheme.Radius.md, style: .continuous)
                        .fill(TempoTheme.surface)
                )
            }

            Spacer()

            Button {
                let clean = firstTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                let piece = PracticePiece(
                    title: clean.isEmpty ? "First Piece" : clean,
                    instrument: firstInstrument,
                    startingBPM: startingBPM,
                    currentBPM: startingBPM,
                    targetBPM: min(AppConstants.Audio.maxBPM, startingBPM + 20)
                )
                modelContext.insert(piece)
                HapticsManager.clapMarked()
                hasCompletedOnboarding = true
            } label: {
                Text("Enter Studio")
                    .font(TempoType.rowTitle)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(
                        RoundedRectangle(cornerRadius: TempoTheme.Radius.md, style: .continuous)
                            .fill(TempoTheme.accent)
                    )
            }
            .buttonStyle(.plain)
        }
    }

    private func capabilityLine(symbol: String, text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.body)
                .foregroundStyle(TempoTheme.textPrimary)
                .frame(width: 22, alignment: .center)

            Text(text)
                .font(TempoType.secondary)
                .foregroundStyle(TempoTheme.textPrimary)
        }
    }
}
