import SwiftData
import SwiftUI

enum TempoTab: Hashable {
    case studio
    case reels
    case settings
}

struct RootTabView: View {
    @State private var selectedTab: TempoTab = .studio

    init(initialTab: TempoTab = .studio) {
        _selectedTab = State(initialValue: initialTab)
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            RepertoireView()
                .tabItem {
                    Label("Studio", systemImage: "record.circle")
                }
                .tag(TempoTab.studio)

            ReelStudioView()
                .tabItem {
                    Label("Reels", systemImage: "film.stack")
                }
                .tag(TempoTab.reels)

            SettingsView()
                .tabItem {
                    Label("Settings", systemImage: "gearshape")
                }
                .tag(TempoTab.settings)
        }
        .tint(TempoTheme.accent)
    }
}
