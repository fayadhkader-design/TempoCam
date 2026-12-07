import SwiftData
import SwiftUI

enum TempoTab: Hashable {
    case studio
    case groups
    case reels
    case settings
}

struct RootTabView: View {
    @Binding var selectedTab: TempoTab

    var body: some View {
        TabView(selection: $selectedTab) {
            RepertoireView()
                .tabItem {
                    Label("Practice", systemImage: "record.circle")
                }
                .tag(TempoTab.studio)

            GroupsView()
                .tabItem {
                    Label("Groups", systemImage: "person.2")
                }
                .tag(TempoTab.groups)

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
