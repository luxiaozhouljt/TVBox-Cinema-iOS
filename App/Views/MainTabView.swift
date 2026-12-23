import SwiftUI

enum CinemaTab: Hashable {
    case home
    case live
    case search
    case library
    case settings
}

struct MainTabView: View {
    @EnvironmentObject private var appState: AppState
    @State private var selectedTab: CinemaTab = .home

    var body: some View {
        TabView(selection: $selectedTab) {
            HomeView()
                .tabItem {
                    Label("首页", systemImage: "film.stack")
                }
                .tag(CinemaTab.home)

            LiveView(isActiveTab: selectedTab == .live)
                .tabItem {
                    Label("直播", systemImage: "tv")
                }
                .tag(CinemaTab.live)

            SearchView()
                .tabItem {
                    Label("搜索", systemImage: "magnifyingglass")
                }
                .tag(CinemaTab.search)

            LibraryView()
                .tabItem {
                    Label("片库", systemImage: "rectangle.stack.badge.play")
                }
                .tag(CinemaTab.library)

            SettingsView()
                .tabItem {
                    Label("设置", systemImage: "gearshape")
                }
                .tag(CinemaTab.settings)
        }
        .tint(CinemaTheme.amberGold)
        .background(CinemaTheme.obsidianBackground.ignoresSafeArea())
    }
}
