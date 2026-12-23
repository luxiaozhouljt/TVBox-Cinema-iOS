import Foundation
import TVBoxCore

struct CategoryFeedState: Equatable {
    var items: [VodItem] = []
    var currentPage: Int = 0
    var pageCount: Int = 1
    var isLoading: Bool = false
    var isLoadingMore: Bool = false
    var errorMessage: String? = nil
    var selectedFilters: [String: String] = [:]
    var lastVisibleItemId: String? = nil

    var hasMore: Bool {
        currentPage < pageCount
    }
}

@MainActor
final class HomeViewModel: ObservableObject {
    @Published private(set) var categories: [CategoryItem] = BuiltinCatalogProvider.categories
    @Published private(set) var filtersByCategory: [String: [FilterGroup]] = BuiltinCatalogProvider.filtersByCategory
    @Published private(set) var activeCategoryId: String = "all"
    @Published private(set) var feedsByCategory: [String: CategoryFeedState] = [:]
    @Published private(set) var isLoadingHome: Bool = false
    @Published private(set) var homeError: String? = nil

    private let repository = ContentRepository.shared
    private let requestGate = CategoryRequestGate()
    private var loadedSiteKey: String = ""
    private var homeLoadTask: Task<Void, Never>?

    var activeFeed: CategoryFeedState {
        feedsByCategory[activeCategoryId] ?? CategoryFeedState()
    }

    var activeFilterGroups: [FilterGroup] {
        filtersByCategory[activeCategoryId] ?? []
    }

    func loadForSite(_ site: SiteConfig, forceReload: Bool = false) {
        if !forceReload && loadedSiteKey == site.key && !categories.isEmpty && !activeFeed.items.isEmpty {
            return
        }

        homeLoadTask?.cancel()
        requestGate.cancelAll()

        loadedSiteKey = site.key
        homeError = nil
        isLoadingHome = true
        feedsByCategory = [:]
        activeCategoryId = "all"

        let token = requestGate.beginRequest(siteKey: site.key, categoryId: "all")

        let task = Task { [weak self] in
            guard let self else { return }
            do {
                let meta = try await self.repository.fetchHomeMetadata(for: site)
                guard !Task.isCancelled, self.requestGate.isValid(token, requireActiveCategory: false) else { return }

                let cats = meta.categories.isEmpty ? [CategoryItem(id: "all", name: "推荐")] : meta.categories
                self.categories = cats
                self.filtersByCategory = meta.filtersByCategory
                let initialCat = cats.first?.id ?? "all"
                self.activeCategoryId = initialCat
                self.isLoadingHome = false

                var initialFeed = CategoryFeedState(
                    items: DeduplicationEngine.deduplicate(meta.items),
                    currentPage: meta.items.isEmpty ? 0 : meta.page,
                    pageCount: meta.pageCount,
                    isLoading: false,
                    isLoadingMore: false,
                    errorMessage: nil,
                    selectedFilters: [:],
                    lastVisibleItemId: nil
                )
                self.feedsByCategory[initialCat] = initialFeed

                // If metadata returned categories but empty list for the first category, load page 1 immediately
                if initialFeed.items.isEmpty {
                    initialFeed.isLoading = true
                    self.feedsByCategory[initialCat] = initialFeed
                    self.loadCategory(site: site, categoryId: initialCat, reset: true)
                }
            } catch {
                guard !Task.isCancelled, self.requestGate.isValid(token, requireActiveCategory: false) else { return }
                self.isLoadingHome = false
                self.homeError = error.localizedDescription
            }
        }
        homeLoadTask = task
        requestGate.registerTask(task, for: token)
    }

    func selectCategory(_ categoryId: String, site: SiteConfig) {
        guard categoryId != activeCategoryId else { return }
        activeCategoryId = categoryId

        let existing = feedsByCategory[categoryId]
        if existing == nil || (existing!.items.isEmpty && !existing!.isLoading) {
            loadCategory(site: site, categoryId: categoryId, reset: true)
        }
    }

    func applyFilter(key: String, value: String, site: SiteConfig) {
        var feed = feedsByCategory[activeCategoryId] ?? CategoryFeedState()
        if value.isEmpty {
            feed.selectedFilters.removeValue(forKey: key)
        } else {
            feed.selectedFilters[key] = value
        }
        feed.lastVisibleItemId = nil
        feedsByCategory[activeCategoryId] = feed
        loadCategory(site: site, categoryId: activeCategoryId, reset: true)
    }

    func loadMoreIfNeeded(currentItem: VodItem, site: SiteConfig) {
        let catId = activeCategoryId
        guard let feed = feedsByCategory[catId],
              !feed.isLoading,
              !feed.isLoadingMore,
              feed.hasMore,
              let lastItem = feed.items.last,
              lastItem.id == currentItem.id else {
            return
        }
        loadCategory(site: site, categoryId: catId, reset: false)
    }

    func saveScrollAnchor(itemId: String, for categoryId: String) {
        var feed = feedsByCategory[categoryId] ?? CategoryFeedState()
        if feed.lastVisibleItemId != itemId {
            feed.lastVisibleItemId = itemId
            feedsByCategory[categoryId] = feed
        }
    }

    func retryActiveCategory(site: SiteConfig) {
        if homeError != nil {
            loadForSite(site, forceReload: true)
        } else {
            loadCategory(site: site, categoryId: activeCategoryId, reset: true)
        }
    }

    private func loadCategory(site: SiteConfig, categoryId: String, reset: Bool) {
        var feed = feedsByCategory[categoryId] ?? CategoryFeedState()
        let nextPage = reset ? 1 : (feed.currentPage + 1)

        if reset {
            feed.isLoading = true
            feed.errorMessage = nil
        } else {
            feed.isLoadingMore = true
        }
        feedsByCategory[categoryId] = feed

        let activeFilters = feed.selectedFilters
        let token = requestGate.beginRequest(siteKey: site.key, categoryId: categoryId)

        let task = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await self.repository.fetchCategoryPage(
                    site: site,
                    categoryId: categoryId,
                    page: nextPage,
                    filters: activeFilters
                )
                // Strict generation & active-site validation prevents cross-category bleed
                guard !Task.isCancelled, self.requestGate.isValid(token, requireActiveCategory: false) else { return }

                var currentFeed = self.feedsByCategory[categoryId] ?? CategoryFeedState()
                if reset {
                    currentFeed.items = DeduplicationEngine.deduplicate(result.items)
                } else {
                    currentFeed.items = DeduplicationEngine.mergePage(
                        existing: currentFeed.items,
                        incoming: result.items
                    )
                }
                currentFeed.currentPage = nextPage
                currentFeed.pageCount = result.pageCount
                currentFeed.isLoading = false
                currentFeed.isLoadingMore = false
                currentFeed.errorMessage = nil
                self.feedsByCategory[categoryId] = currentFeed
            } catch {
                guard !Task.isCancelled, self.requestGate.isValid(token, requireActiveCategory: false) else { return }
                var currentFeed = self.feedsByCategory[categoryId] ?? CategoryFeedState()
                currentFeed.isLoading = false
                currentFeed.isLoadingMore = false
                currentFeed.errorMessage = error.localizedDescription
                self.feedsByCategory[categoryId] = currentFeed
            }
        }
        requestGate.registerTask(task, for: token)
    }
}
