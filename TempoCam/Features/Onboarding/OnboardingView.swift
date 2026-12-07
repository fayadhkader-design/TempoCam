import SwiftData
import SwiftUI

struct OnboardingView: View {
    @Environment(\.modelContext) private var modelContext
    @Binding var hasCompletedOnboarding: Bool

    @State private var isSeeding = false

    var body: some View {
        ZStack {
            TempoTheme.canvas.ignoresSafeArea()

            VStack(alignment: .leading, spacing: TempoTheme.Spacing.lg) {
                Spacer()

                // Minimal geometric studio viewfinder mark
                ZStack {
                    Circle()
                        .stroke(TempoTheme.textPrimary.opacity(0.16), lineWidth: 1.5)
                        .frame(width: 68, height: 68)

                    Circle()
                        .stroke(TempoTheme.textPrimary, lineWidth: 3)
                        .frame(width: 46, height: 46)

                    Circle()
                        .fill(TempoTheme.accent)
                        .frame(width: 20, height: 20)
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Film your practice.\nHear the proof.")
                        .font(TempoType.displayTitle)
                        .tracking(-0.5)
                        .foregroundStyle(TempoTheme.textPrimary)

                    Text("Prop up your phone and play or sing. TempoCam tracks your time and turns Day 1 and Today into a split-screen reel.")
                        .font(TempoType.body)
                        .foregroundStyle(TempoTheme.textSecondary)
                        .lineSpacing(3)
                }

                Spacer()

                VStack(spacing: 12) {
                    Button {
                        let starter = PracticePiece(
                            title: "My First Song",
                            instrument: .guitar,
                            startingBPM: AppConstants.Audio.defaultBPM,
                            currentBPM: AppConstants.Audio.defaultBPM,
                            targetBPM: 112
                        )
                        modelContext.insert(starter)
                        HapticsManager.clapMarked()
                        hasCompletedOnboarding = true
                    } label: {
                        Text("Start Practicing")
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
                        Text(isSeeding ? "Loading sample songs…" : "Try with sample songs")
                            .font(TempoType.secondary.weight(.medium))
                            .foregroundStyle(TempoTheme.textSecondary)
                            .frame(height: 44)
                    }
                    .buttonStyle(.plain)
                    .disabled(isSeeding)
                }
            }
            .padding(.horizontal, TempoTheme.Spacing.lg)
            .padding(.vertical, TempoTheme.Spacing.lg)
        }
    }
}
