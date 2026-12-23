import Foundation
import TVBoxCore

final class ContentRepository: @unchecked Sendable {
    static let shared = ContentRepository()
    private let network = NetworkClient.shared

    private init() {}

    func fetchHomeMetadata(for site: SiteConfig) async throws -> CMSPageResult {
        if site.type == .builtin {
            return CMSPageResult(
                categories: BuiltinCatalogProvider.categories,
                filtersByCategory: BuiltinCatalogProvider.filtersByCategory,
                items: BuiltinCatalogProvider.items(forCategory: "all"),
                page: 1,
                pageCount: 1
            )
        }

        let url = buildCMSURL(baseAPI: site.api, queryItems: [
            URLQueryItem(name: "ac", value: "list")
        ])
        let text = try await network.fetchText(urlString: url)
        var parsed = TVBoxCMSParser.parseCMSResponse(text, siteKey: site.key)

        // Many standard CMS APIs return basic list in `ac=list` without posters; fetch `ac=detail` for page 1 if items lack posters
        if !parsed.items.isEmpty, parsed.items.allSatisfy({ $0.posterURL.isEmpty }) {
            let detailURL = buildCMSURL(baseAPI: site.api, queryItems: [
                URLQueryItem(name: "ac", value: "detail"),
                URLQueryItem(name: "pg", value: "1")
            ])
            if let detailText = try? await network.fetchText(urlString: detailURL) {
                let detailParsed = TVBoxCMSParser.parseCMSResponse(detailText, siteKey: site.key)
                if !detailParsed.items.isEmpty {
                    let mergedCats = parsed.categories.isEmpty ? detailParsed.categories : parsed.categories
                    let mergedFilters = parsed.filtersByCategory.isEmpty ? detailParsed.filtersByCategory : parsed.filtersByCategory
                    parsed = CMSPageResult(
                        categories: mergedCats,
                        filtersByCategory: mergedFilters,
                        items: detailParsed.items,
                        page: detailParsed.page,
                        pageCount: max(parsed.pageCount, detailParsed.pageCount)
                    )
                }
            }
        }

        var categories = parsed.categories
        if !categories.contains(where: { $0.id == "all" || $0.id.isEmpty }) {
            categories.insert(CategoryItem(id: "all", name: "推荐"), at: 0)
        }
        return CMSPageResult(
            categories: categories,
            filtersByCategory: parsed.filtersByCategory,
            items: parsed.items,
            page: parsed.page,
            pageCount: parsed.pageCount
        )
    }

    func fetchCategoryPage(
        site: SiteConfig,
        categoryId: String,
        page: Int,
        filters: [String: String] = [:]
    ) async throws -> CMSPageResult {
        if site.type == .builtin {
            let items = BuiltinCatalogProvider.items(forCategory: categoryId, filters: filters)
            return CMSPageResult(
                categories: BuiltinCatalogProvider.categories,
                filtersByCategory: BuiltinCatalogProvider.filtersByCategory,
                items: items,
                page: 1,
                pageCount: 1
            )
        }

        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "ac", value: "detail"),
            URLQueryItem(name: "pg", value: "\(max(1, page))")
        ]
        if !categoryId.isEmpty && categoryId != "all" {
            queryItems.append(URLQueryItem(name: "t", value: categoryId))
        }
        for (k, v) in filters where !v.isEmpty {
            queryItems.append(URLQueryItem(name: k, value: v))
        }

        let url = buildCMSURL(baseAPI: site.api, queryItems: queryItems)
        let text = try await network.fetchText(urlString: url)
        return TVBoxCMSParser.parseCMSResponse(text, siteKey: site.key, requestedCategoryId: categoryId)
    }

    func fetchVodDetail(site: SiteConfig, vod: VodItem) async throws -> VodItem {
        if site.type == .builtin || vod.isBuiltin {
            return BuiltinCatalogProvider.catalogItems.first(where: { $0.vodId == vod.vodId }) ?? vod
        }
        if !vod.playSources.isEmpty {
            return vod
        }

        let url = buildCMSURL(baseAPI: site.api, queryItems: [
            URLQueryItem(name: "ac", value: "detail"),
            URLQueryItem(name: "ids", value: vod.vodId)
        ])
        let text = try await network.fetchText(urlString: url)
        let parsed = TVBoxCMSParser.parseCMSResponse(text, siteKey: site.key, requestedCategoryId: vod.categoryId)
        if let detailed = parsed.items.first {
            return detailed
        }
        return vod
    }

    func search(site: SiteConfig, query: String) async throws -> [VodItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        if site.type == .builtin {
            return SearchMatcher.filter(BuiltinCatalogProvider.catalogItems, query: trimmed)
        }

        // First query standard `ac=detail&wd=` (contains posters & play URLs directly on modern CMS)
        let detailURL = buildCMSURL(baseAPI: site.api, queryItems: [
            URLQueryItem(name: "ac", value: "detail"),
            URLQueryItem(name: "wd", value: trimmed)
        ])
        var remoteItems: [VodItem] = []
        if let text = try? await network.fetchText(urlString: detailURL) {
            remoteItems = TVBoxCMSParser.parseCMSResponse(text, siteKey: site.key).items
        }

        // Fallback to `ac=list&wd=` if `ac=detail` returned empty
        if remoteItems.isEmpty {
            let listURL = buildCMSURL(baseAPI: site.api, queryItems: [
                URLQueryItem(name: "ac", value: "list"),
                URLQueryItem(name: "wd", value: trimmed)
            ])
            let listText = try await network.fetchText(urlString: listURL)
            remoteItems = TVBoxCMSParser.parseCMSResponse(listText, siteKey: site.key).items
        }

        return SearchMatcher.mergeRemoteSearchResults(remoteItems, query: trimmed)
    }

    func importSubscription(from urlString: String, customName: String?) async throws -> SubscriptionSource {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawText = try await network.fetchText(urlString: trimmed)
        return try parseSubscriptionText(rawText, sourceURL: trimmed, customName: customName)
    }

    func parseSubscriptionText(
        _ rawText: String,
        sourceURL: String,
        customName: String?
    ) throws -> SubscriptionSource {
        let payload = TVBoxCMSParser.parseSubscriptionJSON(rawText)
        guard !payload.sites.isEmpty || !payload.lives.isEmpty else {
            throw NSError(
                domain: "TVBoxSubscription",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "未解析到兼容 iOS 的 CMS/Remote 站点或直播源（已自动跳过 Android JAR 爬虫源）"]
            )
        }

        let inferredName: String
        if let custom = customName?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            inferredName = custom
        } else if let url = URL(string: sourceURL), let host = url.host, !host.isEmpty {
            inferredName = host
        } else {
            inferredName = "本地订阅"
        }

        return SubscriptionSource(
            name: inferredName,
            url: sourceURL,
            rawJSON: rawText,
            sites: payload.sites,
            lives: payload.lives,
            isBuiltin: false,
            updatedAt: Date()
        )
    }

    private func buildCMSURL(baseAPI: String, queryItems: [URLQueryItem]) -> String {
        guard var components = URLComponents(string: baseAPI) else {
            return baseAPI
        }
        var existing = components.queryItems ?? []
        let incomingNames = Set(queryItems.map(\.name))
        existing.removeAll { incomingNames.contains($0.name) }
        existing.append(contentsOf: queryItems)
        components.queryItems = existing
        return components.url?.absoluteString ?? baseAPI
    }
}
