import SwiftUI
import UIKit

enum CinemaTheme {
    // Core Obsidian Cinema Palette (strictly locked to spec)
    static let obsidianBackground = Color(red: 0x09 / 255.0, green: 0x0B / 255.0, blue: 0x10 / 255.0) // #090B10
    static let cardSurface = Color(red: 0x11 / 255.0, green: 0x15 / 255.0, blue: 0x1F / 255.0)        // #11151F
    static let elevatedSurface = Color(red: 0x18 / 255.0, green: 0x1D / 255.0, blue: 0x2B / 255.0)    // #181D2B
    static let amberGold = Color(red: 0xE5 / 255.0, green: 0xA9 / 255.0, blue: 0x3B / 255.0)          // #E5A93B
    static let amberGoldSoft = Color(red: 0xE5 / 255.0, green: 0xA9 / 255.0, blue: 0x3B / 255.0).opacity(0.16)
    static let primaryText = Color(red: 0xF3 / 255.0, green: 0xF5 / 255.0, blue: 0xF9 / 255.0)
    static let secondaryText = Color(red: 0x98 / 255.0, green: 0xA2 / 255.0, blue: 0xB3 / 255.0)
    static let subtleBorder = Color.white.opacity(0.08)
    static let dangerRed = Color(red: 0xE5 / 255.0, green: 0x53 / 255.0, blue: 0x4B / 255.0)

    static let obsidianUIColor = UIColor(red: 0x09 / 255.0, green: 0x0B / 255.0, blue: 0x10 / 255.0, alpha: 1)
    static let cardUIColor = UIColor(red: 0x11 / 255.0, green: 0x15 / 255.0, blue: 0x1F / 255.0, alpha: 1)
    static let amberUIColor = UIColor(red: 0xE5 / 255.0, green: 0xA9 / 255.0, blue: 0x3B / 255.0, alpha: 1)

    static func configureGlobalUIKitAppearance() {
        let navAppearance = UINavigationBarAppearance()
        navAppearance.configureWithOpaqueBackground()
        navAppearance.backgroundColor = obsidianUIColor
        navAppearance.shadowColor = UIColor.white.withAlphaComponent(0.06)
        navAppearance.titleTextAttributes = [.foregroundColor: UIColor.white]
        navAppearance.largeTitleTextAttributes = [.foregroundColor: UIColor.white]
        UINavigationBar.appearance().standardAppearance = navAppearance
        UINavigationBar.appearance().scrollEdgeAppearance = navAppearance
        UINavigationBar.appearance().compactAppearance = navAppearance
        UINavigationBar.appearance().tintColor = amberUIColor

        let tabAppearance = UITabBarAppearance()
        tabAppearance.configureWithOpaqueBackground()
        tabAppearance.backgroundColor = UIColor(red: 0x0D / 255.0, green: 0x10 / 255.0, blue: 0x17 / 255.0, alpha: 0.98)
        tabAppearance.shadowColor = UIColor.white.withAlphaComponent(0.08)
        UITabBar.appearance().standardAppearance = tabAppearance
        UITabBar.appearance().scrollEdgeAppearance = tabAppearance
        UITabBar.appearance().tintColor = amberUIColor
        UITabBar.appearance().unselectedItemTintColor = UIColor(red: 0x7A / 255.0, green: 0x84 / 255.0, blue: 0x96 / 255.0, alpha: 1)
    }

    static func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "00:00" }
        let total = Int(seconds)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }

    static func formatByteSize(_ bytes: Int64) -> String {
        if bytes <= 0 { return "0 B" }
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
}

struct CinemaCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 12

    func body(content: Content) -> some View {
        content
            .background(CinemaTheme.cardSurface)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(CinemaTheme.subtleBorder, lineWidth: 1)
            )
    }
}

extension View {
    func cinemaCard(cornerRadius: CGFloat = 12) -> some View {
        modifier(CinemaCardModifier(cornerRadius: cornerRadius))
    }
}
