import Foundation

// MARK: - Core VOD Models

public struct PlayEpisode: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let url: String
    public let index: Int

    public init(id: String? = nil, name: String, url: String, index: Int) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        self.name = trimmedName.isEmpty ? "第\(index + 1)集" : trimmedName
        self.url = trimmedURL
        self.index = index
        self.id = id ?? "\(index)#\(self.name)#\(trimmedURL)"
    }
}

public struct PlaySource: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let episodes: [PlayEpisode]
    public let qualityHint: String?

    public init(id: String? = nil, name: String, episodes: [PlayEpisode], qualityHint: String? = nil) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.name = trimmed.isEmpty ? "默认线路" : trimmed
        self.episodes = episodes
        self.qualityHint = qualityHint
        self.id = id ?? "\(self.name)#\(episodes.count)"
    }
}

public struct VodItem: Codable, Hashable, Sendable, Identifiable {
    /// Composite unique key (never raw external vod_id alone) to avoid ForEach / Identifiable collisions.
    public let compositeKey: String
    public var id: String { compositeKey }

    public let vodId: String
    public let siteKey: String
    public let title: String
    public let posterURL: String
    public let remarks: String
    public let qualityBadge: String
    public let categoryId: String
    public let categoryName: String
    public let year: String
    public let area: String
    public let genre: String
    public let actors: String
    public let director: String
    public let synopsis: String
    public let playSources: [PlaySource]
    public let isBuiltin: Bool

    public init(
        vodId: String,
        siteKey: String,
        title: String,
        posterURL: String = "",
        remarks: String = "",
        qualityBadge: String = "",
        categoryId: String = "",
        categoryName: String = "",
        year: String = "",
        area: String = "",
        genre: String = "",
        actors: String = "",
        director: String = "",
        synopsis: String = "",
        playSources: [PlaySource] = [],
        isBuiltin: Bool = false,
        disambiguator: String? = nil
    ) {
        let cleanVodId = vodId.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanSite = siteKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedTitle = cleanTitle.isEmpty ? "未命名影片" : cleanTitle

        self.vodId = cleanVodId.isEmpty ? normalizedTitle : cleanVodId
        self.siteKey = cleanSite.isEmpty ? "default" : cleanSite
        self.title = normalizedTitle
        self.posterURL = posterURL.trimmingCharacters(in: .whitespacesAndNewlines)
        self.remarks = remarks.trimmingCharacters(in: .whitespacesAndNewlines)
        self.qualityBadge = qualityBadge.trimmingCharacters(in: .whitespacesAndNewlines)
        self.categoryId = categoryId.trimmingCharacters(in: .whitespacesAndNewlines)
        self.categoryName = categoryName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.year = year.trimmingCharacters(in: .whitespacesAndNewlines)
        self.area = area.trimmingCharacters(in: .whitespacesAndNewlines)
        self.genre = genre.trimmingCharacters(in: .whitespacesAndNewlines)
        self.actors = actors.trimmingCharacters(in: .whitespacesAndNewlines)
        self.director = director.trimmingCharacters(in: .whitespacesAndNewlines)
        self.synopsis = synopsis.trimmingCharacters(in: .whitespacesAndNewlines)
        self.playSources = playSources
        self.isBuiltin = isBuiltin
        self.compositeKey = DeduplicationEngine.makeCompositeKey(
            siteKey: self.siteKey,
            categoryId: self.categoryId,
            vodId: self.vodId,
            title: self.title,
            disambiguator: disambiguator
        )
    }

    public var displayBadge: String {
        if !qualityBadge.isEmpty { return qualityBadge }
        return remarks
    }
}

public struct CategoryItem: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.name = trimmedName.isEmpty ? self.id : trimmedName
    }
}

public struct FilterValueOption: Codable, Hashable, Sendable, Identifiable {
    public var id: String { "\(value)#\(label)" }
    public let label: String
    public let value: String

    public init(label: String, value: String) {
        self.label = label
        self.value = value
    }
}

public struct FilterGroup: Codable, Hashable, Sendable, Identifiable {
    public var id: String { key }
    public let key: String
    public let name: String
    public let options: [FilterValueOption]

    public init(key: String, name: String, options: [FilterValueOption]) {
        self.key = key
        self.name = name
        self.options = options
    }
}

// MARK: - Subscription & Site Models

public enum SiteSourceType: Int, Codable, Hashable, Sendable {
    case xmlCMS = 0
    case jsonCMS = 1
    case remoteAPI = 4
    case builtin = 99
    case unsupported = -1
}

public struct SiteConfig: Codable, Hashable, Sendable, Identifiable {
    public var id: String { key }
    public let key: String
    public let name: String
    public let type: SiteSourceType
    public let api: String
    public let searchable: Bool
    public let ext: String?

    public init(
        key: String,
        name: String,
        type: SiteSourceType,
        api: String,
        searchable: Bool = true,
        ext: String? = nil
    ) {
        let cleanKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.key = cleanKey.isEmpty ? UUID().uuidString : cleanKey
        self.name = cleanName.isEmpty ? self.key : cleanName
        self.type = type
        self.api = api.trimmingCharacters(in: .whitespacesAndNewlines)
        self.searchable = searchable
        self.ext = ext
    }

    public var isSupportedOnIOS: Bool {
        switch type {
        case .xmlCMS, .jsonCMS, .remoteAPI, .builtin:
            return !api.isEmpty || type == .builtin
        case .unsupported:
            return false
        }
    }
}

public struct LiveSourceDescriptor: Codable, Hashable, Sendable, Identifiable {
    public var id: String { "\(name)#\(url)" }
    public let name: String
    public let url: String
    public let epgURL: String?

    public init(name: String, url: String, epgURL: String? = nil) {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.name = cleanName.isEmpty ? "直播源" : cleanName
        self.url = url.trimmingCharacters(in: .whitespacesAndNewlines)
        self.epgURL = epgURL?.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public struct SubscriptionSource: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let url: String
    public let rawJSON: String?
    public let sites: [SiteConfig]
    public let lives: [LiveSourceDescriptor]
    public let isBuiltin: Bool
    public let updatedAt: Date

    public init(
        id: String = UUID().uuidString,
        name: String,
        url: String,
        rawJSON: String? = nil,
        sites: [SiteConfig],
        lives: [LiveSourceDescriptor] = [],
        isBuiltin: Bool = false,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "外部订阅" : name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.url = url.trimmingCharacters(in: .whitespacesAndNewlines)
        self.rawJSON = rawJSON
        self.sites = sites
        self.lives = lives
        self.isBuiltin = isBuiltin
        self.updatedAt = updatedAt
    }
}

// MARK: - Live TV Models

public struct StreamRequestHeaders: Codable, Hashable, Sendable {
    public let userAgent: String?
    public let referer: String?
    public let extraHeaders: [String: String]

    public init(
        userAgent: String? = nil,
        referer: String? = nil,
        extraHeaders: [String: String] = [:]
    ) {
        self.userAgent = userAgent?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.referer = referer?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.extraHeaders = extraHeaders
    }

    public var mergedDictionary: [String: String] {
        var dict = extraHeaders
        if let ua = userAgent, !ua.isEmpty {
            dict["User-Agent"] = ua
        }
        if let ref = referer, !ref.isEmpty {
            dict["Referer"] = ref
        }
        return dict
    }

    public var isEmpty: Bool {
        mergedDictionary.isEmpty
    }
}

public struct LiveLine: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let label: String
    public let url: String
    public let headers: StreamRequestHeaders

    public init(id: String? = nil, label: String, url: String, headers: StreamRequestHeaders = .init()) {
        self.label = label
        self.url = url.trimmingCharacters(in: .whitespacesAndNewlines)
        self.headers = headers
        self.id = id ?? "\(self.url)#\(headers.userAgent ?? "")#\(headers.referer ?? "")"
    }
}

public struct LiveChannel: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let group: String
    public let logoURL: String?
    public let tvgId: String?
    public let tvgName: String?
    public let lines: [LiveLine]

    public init(
        id: String? = nil,
        name: String,
        group: String = "默认频道",
        logoURL: String? = nil,
        tvgId: String? = nil,
        tvgName: String? = nil,
        lines: [LiveLine]
    ) {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanGroup = group.trimmingCharacters(in: .whitespacesAndNewlines)
        self.name = cleanName.isEmpty ? "未命名频道" : cleanName
        self.group = cleanGroup.isEmpty ? "默认频道" : cleanGroup
        self.logoURL = logoURL?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.tvgId = tvgId?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.tvgName = tvgName?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.lines = lines
        self.id = id ?? "\(self.group)#\(self.name)"
    }
}

public struct LivePlaylistResult: Codable, Hashable, Sendable {
    public let channels: [LiveChannel]
    public let epgURLs: [String]
    public let groups: [String]

    public init(channels: [LiveChannel], epgURLs: [String] = []) {
        self.channels = channels
        self.epgURLs = epgURLs
        var seen = Set<String>()
        var orderedGroups: [String] = []
        for ch in channels {
            if seen.insert(ch.group).inserted {
                orderedGroups.append(ch.group)
            }
        }
        self.groups = orderedGroups
    }
}

// MARK: - Library / History / Offline Models

public struct WatchHistoryItem: Codable, Hashable, Sendable, Identifiable {
    public var id: String { compositeKey }
    public let compositeKey: String
    public let vod: VodItem
    public let sourceIndex: Int
    public let episodeIndex: Int
    public let episodeName: String
    public let positionSeconds: Double
    public let durationSeconds: Double
    public let watchedAt: Date

    public init(
        vod: VodItem,
        sourceIndex: Int,
        episodeIndex: Int,
        episodeName: String,
        positionSeconds: Double,
        durationSeconds: Double,
        watchedAt: Date = Date()
    ) {
        self.compositeKey = vod.compositeKey
        self.vod = vod
        self.sourceIndex = sourceIndex
        self.episodeIndex = episodeIndex
        self.episodeName = episodeName
        self.positionSeconds = max(0, positionSeconds)
        self.durationSeconds = max(0, durationSeconds)
        self.watchedAt = watchedAt
    }

    public var progressFraction: Double {
        guard durationSeconds > 0 else { return 0 }
        return min(max(positionSeconds / durationSeconds, 0), 1)
    }
}

public struct FavoriteItem: Codable, Hashable, Sendable, Identifiable {
    public var id: String { vod.compositeKey }
    public let vod: VodItem
    public let addedAt: Date

    public init(vod: VodItem, addedAt: Date = Date()) {
        self.vod = vod
        self.addedAt = addedAt
    }
}

public enum OfflineDownloadStatus: String, Codable, Hashable, Sendable {
    case queued
    case downloading
    case completed
    case failed
    case paused
}

public struct OfflineDownloadItem: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let vodCompositeKey: String
    public let vodTitle: String
    public let posterURL: String
    public let episodeName: String
    public let remoteURL: String
    public let localRelativePath: String?
    public let status: OfflineDownloadStatus
    public let progress: Double
    public let fileSizeBytes: Int64
    public let errorMessage: String?
    public let createdAt: Date

    public init(
        id: String,
        vodCompositeKey: String,
        vodTitle: String,
        posterURL: String = "",
        episodeName: String,
        remoteURL: String,
        localRelativePath: String? = nil,
        status: OfflineDownloadStatus = .queued,
        progress: Double = 0,
        fileSizeBytes: Int64 = 0,
        errorMessage: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.vodCompositeKey = vodCompositeKey
        self.vodTitle = vodTitle
        self.posterURL = posterURL
        self.episodeName = episodeName
        self.remoteURL = remoteURL
        self.localRelativePath = localRelativePath
        self.status = status
        self.progress = min(max(progress, 0), 1)
        self.fileSizeBytes = max(0, fileSizeBytes)
        self.errorMessage = errorMessage
        self.createdAt = createdAt
    }

    public func updating(
        localRelativePath: String? = nil,
        status: OfflineDownloadStatus? = nil,
        progress: Double? = nil,
        fileSizeBytes: Int64? = nil,
        errorMessage: String?? = nil
    ) -> OfflineDownloadItem {
        OfflineDownloadItem(
            id: id,
            vodCompositeKey: vodCompositeKey,
            vodTitle: vodTitle,
            posterURL: posterURL,
            episodeName: episodeName,
            remoteURL: remoteURL,
            localRelativePath: localRelativePath ?? self.localRelativePath,
            status: status ?? self.status,
            progress: progress ?? self.progress,
            fileSizeBytes: fileSizeBytes ?? self.fileSizeBytes,
            errorMessage: errorMessage ?? self.errorMessage,
            createdAt: createdAt
        )
    }
}

public struct LibraryStatsSnapshot: Equatable, Sendable {
    public let favoriteCount: Int
    public let historyCount: Int
    public let totalWatchedSeconds: Double
    public let offlineCompletedCount: Int
    public let offlineTotalBytes: Int64

    public init(
        favoriteCount: Int,
        historyCount: Int,
        totalWatchedSeconds: Double,
        offlineCompletedCount: Int,
        offlineTotalBytes: Int64
    ) {
        self.favoriteCount = favoriteCount
        self.historyCount = historyCount
        self.totalWatchedSeconds = totalWatchedSeconds
        self.offlineCompletedCount = offlineCompletedCount
        self.offlineTotalBytes = offlineTotalBytes
    }
}

// MARK: - String Helpers

extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
