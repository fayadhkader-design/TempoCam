import SwiftData
import SwiftUI

@main
struct TempoCamApp: App {
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding: Bool = false
    @State private var entitlement = ProEntitlementManager()
    @State private var groupService = CloudKitGroupService()

    let modelContainer: ModelContainer

    init() {
        do {
            let config = ModelConfiguration(cloudKitDatabase: .none)
            modelContainer = try ModelContainer(
                for: PracticePiece.self, PracticeSession.self, PracticeTake.self,
                configurations: config
            )
        } catch {
            fatalError("Unable to initialize SwiftData ModelContainer: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            RootContainerView(
                hasCompletedOnboarding: $hasCompletedOnboarding,
                entitlement: entitlement,
                groupService: groupService
            )
            .environment(entitlement)
            .environment(groupService)
            .modelContainer(modelContainer)
        }
    }
}

private struct RootContainerView: View {
    @Environment(\.modelContext) private var modelContext
    @Binding var hasCompletedOnboarding: Bool
    let entitlement: ProEntitlementManager
    let groupService: CloudKitGroupService

    @State private var quickLaunchCameraPiece: PracticePiece?
    @State private var demoDetailPiece: PracticePiece?
    @State private var demoGroup: PracticeGroupDTO?
    @State private var selectedTab: TempoTab
    @State private var showingDemoPaywall = false

    private var launchArgs: [String] {
        ProcessInfo.processInfo.arguments
    }

    init(
        hasCompletedOnboarding: Binding<Bool>,
        entitlement: ProEntitlementManager,
        groupService: CloudKitGroupService
    ) {
        self._hasCompletedOnboarding = hasCompletedOnboarding
        self.entitlement = entitlement
        self.groupService = groupService
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-openGroups") {
            _selectedTab = State(initialValue: .groups)
        } else if args.contains("-openReels") {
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
            MediaStorageManager.pruneStaleExports()
            await handleLaunchArguments()
        }
        .onOpenURL { url in
            handleDeepLink(url)
        }
        .fullScreenCover(item: $quickLaunchCameraPiece) { piece in
            StudioCameraView(piece: piece)
                .environment(entitlement)
                .environment(groupService)
        }
        .sheet(item: $demoDetailPiece) { piece in
            NavigationStack {
                PieceDetailView(piece: piece)
            }
            .environment(entitlement)
            .environment(groupService)
        }
        .sheet(item: $demoGroup) { group in
            NavigationStack {
                GroupDetailView(group: group)
            }
            .environment(groupService)
        }
        .sheet(isPresented: $showingDemoPaywall) {
            TempoCamProSheet()
                .environment(entitlement)
        }
    }

    private func handleDeepLink(_ url: URL) {
        guard url.scheme?.lowercased() == "tempocam" else { return }
        let host = url.host?.lowercased() ?? ""
        if host == "practice" || host == "camera" {
            let descriptor = FetchDescriptor<PracticePiece>(
                predicate: #Predicate { !$0.isArchived },
                sortBy: [SortDescriptor(\PracticePiece.createdAt, order: .reverse)]
            )
            let pieces = (try? modelContext.fetch(descriptor)) ?? []
            selectedTab = .studio
            if let target = pieces.max(by: { lhs, rhs in
                let lhsDate = lhs.sortedSessions.first?.startedAt ?? lhs.createdAt
                let rhsDate = rhs.sortedSessions.first?.startedAt ?? rhs.createdAt
                return lhsDate < rhsDate
            }) {
                hasCompletedOnboarding = true
                quickLaunchCameraPiece = target
            }
        } else if host == "groups" {
            selectedTab = .groups
        } else if host == "reels" {
            selectedTab = .reels
        }
    }

    private func handleLaunchArguments() async {
        if launchArgs.contains("-seedDemo") {
            await SampleStudioSeeder.seedIfNeeded(into: modelContext, force: false)
        }
        if launchArgs.contains("-seedGroup") {
            await groupService.seedSampleLocalGroup()
            if launchArgs.contains("-openGroupDetail"), let first = groupService.groups.first {
                demoGroup = first
            }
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
                quickLaunchCameraPiece = vocal
            }
        }
    }
}
