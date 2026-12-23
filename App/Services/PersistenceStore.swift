import Foundation
import TVBoxCore

struct PersistedAppConfig: Codable, Equatable {
    var subscriptions: [SubscriptionSource]
    var activeSubscriptionId: String
    var activeSiteKey: String
    var customLiveSource: String
    var defaultAspectMode: AspectRatioMode
    var enginePreference: PlayerEnginePreference
    var searchHistory: [String]

    static var initialDefault: PersistedAppConfig {
        PersistedAppConfig(
            subscriptions: [BuiltinCatalogProvider.builtinSubscription],
            activeSubscriptionId: BuiltinCatalogProvider.builtinSubscriptionId,
            activeSiteKey: BuiltinCatalogProvider.builtinSiteKey,
            customLiveSource: "",
            defaultAspectMode: .fit,
            enginePreference: .auto,
            searchHistory: []
        )
    }
}

struct PersistedLibraryData: Codable, Equatable {
    var favorites: [FavoriteItem]
    var history: [WatchHistoryItem]
    var offlineItems: [OfflineDownloadItem]

    static let empty = PersistedLibraryData(favorites: [], history: [], offlineItems: [])
}

/// Atomic disk persistence service.
/// All source/site/custom-live configuration changes MUST be persisted to disk BEFORE emitting UI refreshes.
final class PersistenceStore: @unchecked Sendable {
    static let shared = PersistenceStore()

    private let fileManager = FileManager.default
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private let baseDirectory: URL
    private let configURL: URL
    private let libraryURL: URL
    let offlineMediaDirectory: URL

    private init() {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        self.encoder = enc

        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.decoder = dec

        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        let rootDir = appSupport.appendingPathComponent("TVBoxCinema", isDirectory: true)
        let docsDir = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? rootDir
        let mediaDir = docsDir.appendingPathComponent("OfflineMedia", isDirectory: true)

        self.baseDirectory = rootDir
        self.configURL = rootDir.appendingPathComponent("config.json")
        self.libraryURL = rootDir.appendingPathComponent("library.json")
        self.offlineMediaDirectory = mediaDir

        try? fileManager.createDirectory(at: rootDir, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: mediaDir, withIntermediateDirectories: true)
    }

    func loadConfig() -> PersistedAppConfig {
        guard let data = try? Data(contentsOf: configURL),
              var decoded = try? decoder.decode(PersistedAppConfig.self, from: data) else {
            return .initialDefault
        }
        // Always ensure built-in subscription exists and stays up-to-date
        if !decoded.subscriptions.contains(where: { $0.id == BuiltinCatalogProvider.builtinSubscriptionId }) {
            decoded.subscriptions.insert(BuiltinCatalogProvider.builtinSubscription, at: 0)
        } else if let idx = decoded.subscriptions.firstIndex(where: { $0.id == BuiltinCatalogProvider.builtinSubscriptionId }) {
            decoded.subscriptions[idx] = BuiltinCatalogProvider.builtinSubscription
        }
        return decoded
    }

    @discardableResult
    func saveConfig(_ config: PersistedAppConfig) -> Bool {
        do {
            try fileManager.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
            let data = try encoder.encode(config)
            try data.write(to: configURL, options: [.atomic])
            return true
        } catch {
            return false
        }
    }

    func loadLibrary() -> PersistedLibraryData {
        guard let data = try? Data(contentsOf: libraryURL),
              let decoded = try? decoder.decode(PersistedLibraryData.self, from: data) else {
            return .empty
        }
        return decoded
    }

    @discardableResult
    func saveLibrary(_ library: PersistedLibraryData) -> Bool {
        do {
            try fileManager.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
            let data = try encoder.encode(library)
            try data.write(to: libraryURL, options: [.atomic])
            return true
        } catch {
            return false
        }
    }

    func resolveOfflineFileURL(relativePath: String) -> URL {
        offlineMediaDirectory.appendingPathComponent(relativePath)
    }

    func computeOfflineFileSize(relativePath: String?) -> Int64 {
        guard let rel = relativePath, !rel.isEmpty else { return 0 }
        let url = resolveOfflineFileURL(relativePath: rel)
        return directoryOrFileSize(at: url)
    }

    func computeURLCacheSizeBytes() -> Int64 {
        Int64(URLCache.shared.currentDiskUsage)
    }

    func clearNetworkCache() {
        URLCache.shared.removeAllCachedResponses()
    }

    private func directoryOrFileSize(at url: URL) -> Int64 {
        var isDir: ObjCBool = false
        guard fileManager.fileExists(atPath: url.path, isDirectory: &isDir) else { return 0 }
        if !isDir.boolValue {
            let attrs = try? fileManager.attributesOfItem(atPath: url.path)
            return (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        }
        guard let enumerator = fileManager.enumerator(
            at: url,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            if let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey]),
               let size = values.fileSize {
                total += Int64(size)
            }
        }
        return total
    }
}
