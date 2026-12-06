import SwiftData
import SwiftUI

struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(ProEntitlementManager.self) private var entitlement

    @AppStorage("gateThresholdDB") private var gateThresholdDB: Double = Double(AppConstants.Audio.defaultGateThresholdDB)
    @AppStorage("clapTriggerEnabled") private var clapTriggerEnabled: Bool = true
    @AppStorage("defaultGhostOpacity") private var defaultGhostOpacity: Double = AppConstants.Capture.defaultGhostOpacity
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding: Bool = false

    @State private var showingProSheet = false
    @State private var sampleSeedMessage: String?

    var body: some View {
        NavigationStack {
            List {
                // Membership
                Section {
                    if entitlement.isPro {
                        HStack {
                            Text("TempoCam Pro")
                                .font(TempoType.rowTitle)
                                .foregroundStyle(TempoTheme.textPrimary)
                            Spacer()
                            Text("Active")
                                .font(TempoType.caption.weight(.semibold))
                                .foregroundStyle(TempoTheme.inTune)
                        }
                        .listRowBackground(TempoTheme.surface)
                    } else {
                        Button {
                            HapticsManager.tap()
                            showingProSheet = true
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Upgrade to TempoCam Pro")
                                        .font(TempoType.rowTitle)
                                        .foregroundStyle(TempoTheme.textPrimary)
                                    Text("Unlimited pieces and watermark-free 9:16 reels")
                                        .font(TempoType.caption)
                                        .foregroundStyle(TempoTheme.textSecondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(TempoTheme.textTertiary)
                            }
                        }
                        .listRowBackground(TempoTheme.surface)
                    }

                    Button("Restore Purchases") {
                        Task { await entitlement.restorePurchases() }
                    }
                    .foregroundStyle(TempoTheme.textPrimary)
                    .listRowBackground(TempoTheme.surface)
                } header: {
                    Text("Membership")
                }

                // Studio Audio & Camera Calibration
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Active playing gate")
                            Spacer()
                            Text("\(Int(gateThresholdDB.rounded())) dB")
                                .font(TempoType.metricCompact)
                                .foregroundStyle(TempoTheme.textSecondary)
                        }
                        Slider(value: $gateThresholdDB, in: -52 ... -22, step: 1)
                            .tint(TempoTheme.accent)
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(TempoTheme.surface)

                    Toggle("Double-clap take trigger", isOn: $clapTriggerEnabled)
                        .tint(TempoTheme.accent)
                        .listRowBackground(TempoTheme.surface)

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Default Ghost opacity")
                            Spacer()
                            Text("\(Int((defaultGhostOpacity * 100).rounded()))%")
                                .font(TempoType.metricCompact)
                                .foregroundStyle(TempoTheme.textSecondary)
                        }
                        Slider(value: $defaultGhostOpacity, in: 0.12 ... 0.60, step: 0.02)
                            .tint(TempoTheme.accent)
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(TempoTheme.surface)
                } header: {
                    Text("Studio Calibration")
                } footer: {
                    Text("Singing Mode mixes cleanly with Spotify, Apple Music, and Files so your backing track keeps playing while filming.")
                }

                // Tools & Privacy
                Section {
                    Button("Load Sample Practice History") {
                        Task {
                            await SampleStudioSeeder.seedIfNeeded(into: modelContext, force: true)
                            sampleSeedMessage = "Sample pieces and 6 weeks of sessions added."
                            HapticsManager.clapMarked()
                        }
                    }
                    .foregroundStyle(TempoTheme.textPrimary)
                    .listRowBackground(TempoTheme.surface)

                    Button("Replay Intro") {
                        hasCompletedOnboarding = false
                    }
                    .foregroundStyle(TempoTheme.textPrimary)
                    .listRowBackground(TempoTheme.surface)

                    if let sampleSeedMessage {
                        Text(sampleSeedMessage)
                            .font(TempoType.caption)
                            .foregroundStyle(TempoTheme.inTune)
                            .listRowBackground(TempoTheme.surface)
                    }
                } header: {
                    Text("Studio Tools")
                } footer: {
                    Text("All recordings, Ghost frames, and audio analysis stay on your iPhone. Zero accounts or cloud uploads.")
                }

                // About
                Section {
                    Link(destination: URL(string: "mailto:\(AppConstants.Links.supportEmail)")!) {
                        HStack {
                            Text("Contact Support")
                                .foregroundStyle(TempoTheme.textPrimary)
                            Spacer()
                            Text(AppConstants.Links.supportEmail)
                                .font(TempoType.caption)
                                .foregroundStyle(TempoTheme.textSecondary)
                        }
                    }
                    .listRowBackground(TempoTheme.surface)

                    HStack {
                        Text("Version")
                        Spacer()
                        Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0")
                            .font(TempoType.metricCompact)
                            .foregroundStyle(TempoTheme.textSecondary)
                    }
                    .listRowBackground(TempoTheme.surface)
                } header: {
                    Text("About")
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(TempoTheme.canvas)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.large)
            .sheet(isPresented: $showingProSheet) {
                TempoCamProSheet()
            }
        }
    }
}
