import Foundation
import SwiftUI
import TVBoxCore

@MainActor
final class AppState: ObservableObject {
    @Published private(set) var config: PersistedAppConfig
    @Published private(set) var favorites: [FavoriteItem]
    @Published private(set) var history: [WatchHistoryItem]
    @Published private(set) var statsSnapshot: LibraryStatsSnapshot
    @Published private(set) var networkCacheBytes: Int64 = 0

    /// Monotonically incremented AFTER config is persisted to disk, driving immediate in-place refresh.
    @Published private(set) var homeRefreshRevision: Int = 0
    @Published private(set) var liveRefreshRevision: Int = 0

    let offlineManager = OfflineDownloadManager()
    private let store = PersistenceStore.shared

    init() {
        let loadedConfig = PersistenceStore.shared.loadConfig()
        let loadedLibrary = PersistenceStore.shared.loadLibrary()

        self.config = loadedConfig
        self.favorites = loadedLibrary.favorites
        self.history = loadedLibrary.history
        self.networkCacheBytes = PersistenceStore.shared.computeURLCacheSizeBytes()
        self.statsSnapshot = Self.computeStats(
            favorites: loadedLibrary.favorites,
            history: loadedLibrary.history,
            offlineItems: loadedLibrary.offlineItems
        )

        offlineManager.onItemsChanged = { [weak self] updatedItems in
            guard let self else { return }
            self.persistLibrary(offlineItems: updatedItems)
            self.recomputeStats()
        }
        offlineManager.restore(loadedLibrary.offlineItems)
    }

    // MARK: - Computed Active Config

    var activeSubscription: SubscriptionSource {
        config.subscriptions.first(where: { $0.id == config.activeSubscriptionId })
            ?? config.subscriptions.first
            ?? BuiltinCatalogProvider.builtinSubscription
    }

    var availableSites: [SiteConfig] {
        let subSites = activeSubscription.sites.filter(\.isSupportedOnIOS)
        return subSites.isEmpty ? [BuiltinCatalogProvider.builtinSite] : subSites
    }

    var activeSite: SiteConfig {
        availableSites.first(where: { $0.key == config.activeSiteKey })
            ?? availableSites.first
            ?? BuiltinCatalogProvider.builtinSite
    }

    var isUsingCustomLiveSource: Bool {
        !config.customLiveSource.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: - Site, Subscription & Custom Live Mutations (Persist FIRST -> Emit Immediate Refresh)

    func selectSite(_ site: SiteConfig) {
        var next = config
        next.activeSiteKey = site.key
        commitConfig(next, refreshHome: true, refreshLive: false)
    }

    func selectSubscription(_ subscription: SubscriptionSource) {
        var next = config
        next.activeSubscriptionId = subscription.id
        next.activeSiteKey = subscription.sites.first(where: \.isSupportedOnIOS)?.key
            ?? BuiltinCatalogProvider.builtinSiteKey
        // Switching subscription refreshes BOTH home VOD and live TV immediately in place
        commitConfig(next, refreshHome: true, refreshLive: true)
    }

    func addAndActivateSubscription(_ subscription: SubscriptionSource) {
        var next = config
        if let existingIdx = next.subscriptions.firstIndex(where: { !$0.isBuiltin && $0.url == subscription.url && !$0.url.isEmpty }) {
            next.subscriptions[existingIdx] = subscription
        } else {
            next.subscriptions.append(subscription)
        }
        next.activeSubscriptionId = subscription.id
        next.activeSiteKey = subscription.sites.first(where: \.isSupportedOnIOS)?.key
            ?? BuiltinCatalogProvider.builtinSiteKey
        commitConfig(next, refreshHome: true, refreshLive: true)
    }

    func removeSubscription(_ subscription: SubscriptionSource) {
        guard !subscription.isBuiltin else { return }
        var next = config
        next.subscriptions.removeAll { $0.id == subscription.id }
        if next.activeSubscriptionId == subscription.id {
            let fallback = next.subscriptions.first ?? BuiltinCatalogProvider.builtinSubscription
            next.activeSubscriptionId = fallback.id
            next.activeSiteKey = fallback.sites.first?.key ?? BuiltinCatalogProvider.builtinSiteKey
        }
        commitConfig(next, refreshHome: true, refreshLive: true)
    }

    /// Updates custom live source (persists first, then refreshes Live page immediately).
    /// Setting empty string falls back to active subscription `lives` / built-in live source.
    func updateCustomLiveSource(_ source: String) {
        var next = config
        next.customLiveSource = source.trimmingCharacters(in: .whitespacesAndNewlines)
        commitConfig(next, refreshHome: false, refreshLive: true)
    }

    func updateDefaultAspectMode(_ mode: AspectRatioMode) {
        var next = config
        next.defaultAspectMode = mode
        commitConfig(next, refreshHome: false, refreshLive: false)
    }

    func updateEnginePreference(_ preference: PlayerEnginePreference) {
        var next = config
        next.enginePreference = preference
        commitConfig(next, refreshHome: false, refreshLive: false)
    }

    func recordSearchKeyword(_ keyword: String) {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var next = config
        var items = next.searchHistory.filter { $0.caseInsensitiveCompare(trimmed) != .orderedSame }
        items.insert(trimmed, at: 0)
        next.searchHistory = Array(items.prefix(15))
        commitConfig(next, refreshHome: false, refreshLive: false)
    }

    func clearSearchHistory() {
        var next = config
        next.searchHistory = []
        commitConfig(next, refreshHome: false, refreshLive: false)
    }

    // MARK: - Favorites, History & Cache (Immutable State Snapshots)

    func isFavorite(_ vod: VodItem) -> Bool {
        favorites.contains(where: { $0.id == vod.compositeKey })
    }

    func toggleFavorite(_ vod: VodItem) {
        var updated = favorites
        if let idx = updated.firstIndex(where: { $0.id == vod.compositeKey }) {
            updated.remove(at: idx)
        } else {
            updated.insert(FavoriteItem(vod: vod, addedAt: Date()), at: 0)
        }
        favorites = updated
        persistLibrary(offlineItems: offlineManager.items)
        recomputeStats()
    }

    func recordWatchProgress(
        vod: VodItem,
        sourceIndex: Int,
        episodeIndex: Int,
        episodeName: String,
        position: Double,
        duration: Double
    ) {
        var updated = history.filter { $0.compositeKey != vod.compositeKey }
        let entry = WatchHistoryItem(
            vod: vod,
            sourceIndex: sourceIndex,
            episodeIndex: episodeIndex,
            episodeName: episodeName,
            positionSeconds: position,
            durationSeconds: duration,
            watchedAt: Date()
        )
        updated.insert(entry, at: 0)
        history = Array(updated.prefix(100))
        persistLibrary(offlineItems: offlineManager.items)
        recomputeStats()
    }

    func historyItem(for vod: VodItem) -> WatchHistoryItem? {
        history.first(where: { $0.compositeKey == vod.compositeKey })
    }

    func removeHistoryItem(id: String) {
        history = history.filter { $0.id != id }
        persistLibrary(offlineItems: offlineManager.items)
        recomputeStats()
    }

    func clearHistory() {
        history = []
        persistLibrary(offlineItems: offlineManager.items)
        recomputeStats()
    }

    func refreshCacheMetrics() {
        networkCacheBytes = store.computeURLCacheSizeBytes()
        recomputeStats()
    }

    func clearNetworkCache() {
        store.clearNetworkCache()
        networkCacheBytes = store.computeURLCacheSizeBytes()
    }

    // MARK: - Internal Helpers

    private func commitConfig(_ next: PersistedAppConfig, refreshHome: Bool, refreshLive: Bool) {
        // Persist atomically to disk FIRST before publishing & triggering in-place refreshes
        store.saveConfig(next)
        config = next
        if refreshHome {
            homeRefreshRevision += 1
        }
        if refreshLive {
            liveRefreshRevision += 1
        }
    }

    private func persistLibrary(offlineItems: [OfflineDownloadItem]) {
        let data = PersistedLibraryData(
            favorites: favorites,
            history: history,
            offlineItems: offlineItems
        )
        store.saveLibrary(data)
    }

    private func recomputeStats() {
        statsSnapshot = Self.computeStats(
            favorites: favorites,
            history: history,
            offlineItems: offlineManager.items
        )
    }

    private static func computeStats(
        favorites: [FavoriteItem],
        history: [WatchHistoryItem],
        offlineItems: [OfflineDownloadItem]
    ) -> LibraryStatsSnapshot {
        let watchedSec = history.reduce(0.0) { $0 + $1.positionSeconds }
        let completed = offlineItems.filter { $0.status == .completed }
        let totalBytes = offlineItems.reduce(Int64(0)) { $0 + $1.fileSizeBytes }
        return LibraryStatsSnapshot(
            favoriteCount: favorites.count,
            historyCount: history.count,
            totalWatchedSeconds: watchedSec,
            offlineCompletedCount: completed.count,
            offlineTotalBytes: totalBytes
        )
    }
}
