import SwiftData
import SwiftUI

@main
struct TempoCamApp: App {
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding: Bool = false
    @State private var entitlement = ProEntitlementManager()

    let modelContainer: ModelContainer

    init() {
        do {
            modelContainer = try ModelContainer(
                for: PracticePiece.self, PracticeSession.self, PracticeTake.self
            )
        } catch {
            fatalError("Unable to initialize SwiftData ModelContainer: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            RootContainerView(
                hasCompletedOnboarding: $hasCompletedOnboarding,
                entitlement: entitlement
            )
            .environment(entitlement)
            .modelContainer(modelContainer)
        }
    }
}

private struct RootContainerView: View {
    @Environment(\.modelContext) private var modelContext
    @Binding var hasCompletedOnboarding: Bool
    let entitlement: ProEntitlementManager

    @State private var demoCameraPiece: PracticePiece?
    @State private var demoDetailPiece: PracticePiece?
    @State private var selectedTab: TempoTab
    @State private var showingDemoPaywall = false

    private var launchArgs: [String] {
        ProcessInfo.processInfo.arguments
    }

    init(hasCompletedOnboarding: Binding<Bool>, entitlement: ProEntitlementManager) {
        self._hasCompletedOnboarding = hasCompletedOnboarding
        self.entitlement = entitlement
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-openReels") {
            _selectedTab = State(initialValue: .reels)
        } else if args.contains("-openSettings") {
            _selectedTab = State(initialValue: .settings)
        } else {
            _selectedTab = State(initialValue: .studio)
        }
    }

    var body: some View {
        Group {
            if hasCompletedOnboarding || launchArgs.contains("-skipOnboarding") {
                RootTabView(selectedTab: $selectedTab)
            } else {
                OnboardingView(hasCompletedOnboarding: $hasCompletedOnboarding)
            }
        }
        .tint(TempoTheme.accent)
        .task {
            await handleLaunchArguments()
        }
        .fullScreenCover(item: $demoCameraPiece) { piece in
            StudioCameraView(piece: piece)
        }
        .sheet(item: $demoDetailPiece) { piece in
            NavigationStack {
                PieceDetailView(piece: piece)
            }
            .environment(entitlement)
        }
        .sheet(isPresented: $showingDemoPaywall) {
            TempoCamProSheet()
                .environment(entitlement)
        }
    }

    private func handleLaunchArguments() async {
        if launchArgs.contains("-seedDemo") {
            await SampleStudioSeeder.seedIfNeeded(into: modelContext, force: false)
        }
        if launchArgs.contains("-openPaywall") {
            showingDemoPaywall = true
        }
        if launchArgs.contains("-openPieceDetail") {
            let pieces = (try? modelContext.fetch(FetchDescriptor<PracticePiece>())) ?? []
            if let neon = pieces.first(where: { $0.takes.count >= 2 }) ?? pieces.first {
                demoDetailPiece = neon
            }
        }
        if launchArgs.contains("-openCamera") {
            let pieces = (try? modelContext.fetch(FetchDescriptor<PracticePiece>())) ?? []
            if let vocal = pieces.first(where: { $0.instrument == .vocals }) ?? pieces.first {
                demoCameraPiece = vocal
            }
        }
    }
}
