import SwiftData
import SwiftUI

private enum RoomSensitivityPreset: String, CaseIterable, Identifiable {
    case quiet = "Quiet"
    case normal = "Normal"
    case loud = "Loud"

    var id: String { rawValue }

    var thresholdDB: Double {
        switch self {
        case .quiet: return -46
        case .normal: return -38
        case .loud: return -30
        }
    }

    static func closest(to db: Double) -> RoomSensitivityPreset {
        if db <= -42 { return .quiet }
        if db >= -34 { return .loud }
        return .normal
    }
}

struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(ProEntitlementManager.self) private var entitlement

    @AppStorage("gateThresholdDB") private var gateThresholdDB: Double = Double(AppConstants.Audio.defaultGateThresholdDB)
    @AppStorage("clapTriggerEnabled") private var clapTriggerEnabled: Bool = true
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding: Bool = false

    @State private var showingProSheet = false
    @State private var sampleSeedMessage: String?

    private var roomPresetBinding: Binding<RoomSensitivityPreset> {
        Binding(
            get: { RoomSensitivityPreset.closest(to: gateThresholdDB) },
            set: { gateThresholdDB = $0.thresholdDB }
        )
    }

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
                                    Text("TempoCam Pro")
                                        .font(TempoType.rowTitle)
                                        .foregroundStyle(TempoTheme.textPrimary)
                                    Text("Unlimited songs and watermark-free reels")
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
                }

                // Simple plain-English Camera & Sound defaults
                Section {
                    Toggle("Double-clap to record clip", isOn: $clapTriggerEnabled)
                        .tint(TempoTheme.accent)
                        .listRowBackground(TempoTheme.surface)

                    HStack {
                        Text("Room sound")
                        Spacer()
                        Picker("Room sound", selection: roomPresetBinding) {
                            ForEach(RoomSensitivityPreset.allCases) { preset in
                                Text(preset.rawValue).tag(preset)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 196)
                    }
                    .listRowBackground(TempoTheme.surface)
                } header: {
                    Text("Camera")
                } footer: {
                    Text("Your timer pauses when you stop playing. Music from Spotify or Apple Music stays playing while you film.")
                }

                // Tools & About
                Section {
                    Button("Load Sample Songs") {
                        Task {
                            await SampleStudioSeeder.seedIfNeeded(into: modelContext, force: true)
                            sampleSeedMessage = "Sample songs added."
                            HapticsManager.clapMarked()
                        }
                    }
                    .foregroundStyle(TempoTheme.textPrimary)
                    .listRowBackground(TempoTheme.surface)

                    if let sampleSeedMessage {
                        Text(sampleSeedMessage)
                            .font(TempoType.caption)
                            .foregroundStyle(TempoTheme.inTune)
                            .listRowBackground(TempoTheme.surface)
                    }

                    Link(destination: URL(string: "mailto:\(AppConstants.Links.supportEmail)")!) {
                        HStack {
                            Text("Contact Support")
                                .foregroundStyle(TempoTheme.textPrimary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(TempoTheme.textTertiary)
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
                } footer: {
                    Text("All clips stay privately on your iPhone.")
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
