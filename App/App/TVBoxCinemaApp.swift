import SwiftUI
import AVFoundation

@main
struct TVBoxCinemaApp: App {
    @UIApplicationDelegateAdaptor(TVBoxAppDelegate.self) private var appDelegate
    @StateObject private var appState = AppState()

    init() {
        CinemaTheme.configureGlobalUIKitAppearance()
    }

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .environmentObject(appState)
                .preferredColorScheme(.dark)
                .tint(CinemaTheme.amberGold)
                .background(CinemaTheme.obsidianBackground.ignoresSafeArea())
        }
    }
}
