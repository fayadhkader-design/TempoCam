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
    @AppStorage("dailyReminderEnabled") private var dailyReminderEnabled: Bool = false
    @AppStorage("dailyReminderHour") private var dailyReminderHour: Int = PracticeReminderManager.defaultHour
    @AppStorage("dailyReminderMinute") private var dailyReminderMinute: Int = PracticeReminderManager.defaultMinute

    @Query(sort: \PracticeSession.startedAt, order: .reverse)
    private var allSessions: [PracticeSession]

    @Query(
        filter: #Predicate<PracticePiece> { !$0.isArchived },
        sort: \PracticePiece.createdAt,
        order: .reverse
    )
    private var pieces: [PracticePiece]

    @State private var showingProSheet = false
    @State private var sampleSeedMessage: String?
    @State private var reminderPermissionDenied = false
    @State private var storageUsage: StorageUsageReport = .empty
    @State private var storageMessage: String?

    private var reminderTimeBinding: Binding<Date> {
        Binding(
            get: {
                var comps = Calendar.current.dateComponents([.year, .month, .day], from: .now)
                comps.hour = dailyReminderHour
                comps.minute = dailyReminderMinute
                return Calendar.current.date(from: comps) ?? .now
            },
            set: { newDate in
                let comps = Calendar.current.dateComponents([.hour, .minute], from: newDate)
                dailyReminderHour = comps.hour ?? PracticeReminderManager.defaultHour
                dailyReminderMinute = comps.minute ?? PracticeReminderManager.defaultMinute
                Task { await refreshReminderSchedule() }
            }
        )
    }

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

                // Smart Daily Practice Reminder
                Section {
                    Toggle("Daily practice reminder", isOn: Binding(
                        get: { dailyReminderEnabled },
                        set: { newValue in
                            Task { await handleReminderToggle(newValue) }
                        }
                    ))
                    .tint(TempoTheme.accent)
                    .listRowBackground(TempoTheme.surface)

                    if dailyReminderEnabled {
                        DatePicker("Time", selection: reminderTimeBinding, displayedComponents: .hourAndMinute)
                            .tint(TempoTheme.accent)
                            .listRowBackground(TempoTheme.surface)
                    }

                    if reminderPermissionDenied {
                        Text("Notifications are off in iPhone Settings.")
                            .font(TempoType.caption)
                            .foregroundStyle(TempoTheme.accent)
                            .listRowBackground(TempoTheme.surface)
                    }
                } header: {
                    Text("Reminders")
                } footer: {
                    Text("Automatically skips any day you have already practiced.")
                }

                // Storage & Cleanup
                Section {
                    HStack {
                        Text("On-device recordings")
                        Spacer()
                        Text(storageUsage.formattedTotal)
                            .font(TempoType.metricCompact)
                            .foregroundStyle(TempoTheme.textSecondary)
                    }
                    .listRowBackground(TempoTheme.surface)

                    if storageUsage.exportsBytes > 0 {
                        Button("Clear Temporary Exports (\(storageUsage.formattedExports))") {
                            let reclaimed = MediaStorageManager.clearExports()
                            storageUsage = MediaStorageManager.computeUsage()
                            storageMessage = "Cleared \(StorageUsageReport.formatBytes(reclaimed)) of temporary exports."
                            HapticsManager.clapMarked()
                        }
                        .foregroundStyle(TempoTheme.accent)
                        .listRowBackground(TempoTheme.surface)
                    }

                    if let storageMessage {
                        Text(storageMessage)
                            .font(TempoType.caption)
                            .foregroundStyle(TempoTheme.inTune)
                            .listRowBackground(TempoTheme.surface)
                    }
                } header: {
                    Text("Storage")
                }

                // Tools & About
                Section {
                    Button("Load Sample Songs") {
                        Task {
                            await SampleStudioSeeder.seedIfNeeded(into: modelContext, force: true)
                            sampleSeedMessage = "Sample songs added."
                            storageUsage = MediaStorageManager.computeUsage()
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

                    Link(destination: AppConstants.Links.privacyPolicyURL) {
                        HStack {
                            Text("Privacy Policy")
                                .foregroundStyle(TempoTheme.textPrimary)
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(TempoTheme.textTertiary)
                        }
                    }
                    .listRowBackground(TempoTheme.surface)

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
            .task {
                storageUsage = MediaStorageManager.computeUsage()
            }
        }
    }

    private func handleReminderToggle(_ enabled: Bool) async {
        reminderPermissionDenied = false
        if enabled {
            let granted = await PracticeReminderManager.requestAuthorization()
            if !granted {
                dailyReminderEnabled = false
                reminderPermissionDenied = true
                return
            }
            dailyReminderEnabled = true
            HapticsManager.clapMarked()
            await refreshReminderSchedule()
        } else {
            dailyReminderEnabled = false
            PracticeReminderManager.cancelAll()
            HapticsManager.tick()
        }
    }

    private func refreshReminderSchedule() async {
        let inputs = allSessions.map {
            SessionMetricInput(date: $0.startedAt, activeSeconds: $0.activeSeconds, totalSeconds: $0.totalSeconds)
        }
        let summary = PracticeStatsCalculator.computeSummary(sessions: inputs)
        await PracticeReminderManager.syncReminderSchedule(
            enabled: dailyReminderEnabled,
            hour: dailyReminderHour,
            minute: dailyReminderMinute,
            practicedToday: summary.activeMinutesToday >= 1.0,
            streakDays: summary.currentStreakDays,
            activePieceTitle: pieces.first?.title
        )
    }
}
