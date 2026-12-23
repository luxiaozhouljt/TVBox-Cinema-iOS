import Foundation
import AVFoundation
import TVBoxCore

@MainActor
final class OfflineDownloadManager: NSObject, ObservableObject {
    @Published private(set) var items: [OfflineDownloadItem] = []

    var onItemsChanged: (([OfflineDownloadItem]) -> Void)?

    private var urlSession: URLSession!
    private var hlsSession: AVAssetDownloadURLSession!
    private var activeTaskIds: [Int: String] = [:]
    private let store = PersistenceStore.shared

    override init() {
        super.init()
        let mp4Config = URLSessionConfiguration.default
        mp4Config.timeoutIntervalForResource = 600
        self.urlSession = URLSession(configuration: mp4Config, delegate: self, delegateQueue: nil)

        let hlsConfig = URLSessionConfiguration.background(withIdentifier: "com.tvboxcinema.ios.hlsdownload")
        self.hlsSession = AVAssetDownloadURLSession(
            configuration: hlsConfig,
            assetDownloadDelegate: self,
            delegateQueue: nil
        )
    }

    func restore(_ persisted: [OfflineDownloadItem]) {
        // Reconcile disk file sizes and clean stale in-flight tasks from previous launch
        var reconciled: [OfflineDownloadItem] = []
        for item in persisted {
            if item.status == .completed {
                let actualSize = store.computeOfflineFileSize(relativePath: item.localRelativePath)
                if actualSize > 0 {
                    reconciled.append(item.updating(fileSizeBytes: actualSize))
                } else {
                    reconciled.append(item.updating(status: .failed, fileSizeBytes: 0, errorMessage: "本地文件已移除"))
                }
            } else if item.status == .downloading || item.status == .queued {
                reconciled.append(item.updating(status: .paused))
            } else {
                reconciled.append(item)
            }
        }
        publishUpdatedItems(reconciled)
    }

    func canDownload(urlString: String) -> Bool {
        let lower = urlString.lowercased()
        guard lower.hasPrefix("http://") || lower.hasPrefix("https://") else { return false }
        // Live streams & MPEG-DASH manifests cannot be cached directly via standard iOS offline download
        if lower.contains(".mpd") || lower.contains("/live/") { return false }
        return true
    }

    func startDownload(vod: VodItem, episode: PlayEpisode) -> String? {
        guard canDownload(urlString: episode.url) else {
            return "当前流格式不支持离线缓存（仅支持点播 MP4 / HLS）"
        }
        guard let url = URL(string: episode.url) else {
            return "无效的下载地址"
        }

        let downloadId = "\(vod.compositeKey)#\(episode.id)"
        if let existing = items.first(where: { $0.id == downloadId }) {
            if existing.status == .completed {
                return "该集已完成离线缓存"
            }
            if existing.status == .downloading {
                return "该集正在下载中"
            }
        }

        let newItem = OfflineDownloadItem(
            id: downloadId,
            vodCompositeKey: vod.compositeKey,
            vodTitle: vod.title,
            posterURL: vod.posterURL,
            episodeName: episode.name,
            remoteURL: episode.url,
            localRelativePath: nil,
            status: .downloading,
            progress: 0,
            fileSizeBytes: 0,
            errorMessage: nil,
            createdAt: Date()
        )

        var next = items.filter { $0.id != downloadId }
        next.insert(newItem, at: 0)
        publishUpdatedItems(next)

        if episode.url.lowercased().contains(".m3u8") {
            let asset = AVURLAsset(url: url)
            if let task = hlsSession.makeAssetDownloadTask(
                asset: asset,
                assetTitle: "\(vod.title)-\(episode.name)",
                assetArtworkData: nil,
                options: [AVAssetDownloadTaskMinimumRequiredMediaBitrateKey: 2_000_000]
            ) {
                activeTaskIds[task.taskIdentifier] = downloadId
                task.resume()
            } else {
                markFailed(id: downloadId, message: "无法创建 HLS 离线缓存任务")
            }
        } else {
            let task = urlSession.downloadTask(with: url)
            activeTaskIds[task.taskIdentifier] = downloadId
            task.resume()
        }
        return nil
    }

    func deleteItem(id: String) {
        if let item = items.first(where: { $0.id == id }),
           let rel = item.localRelativePath {
            let fileURL = store.resolveOfflineFileURL(relativePath: rel)
            try? FileManager.default.removeItem(at: fileURL)
        }
        let next = items.filter { $0.id != id }
        publishUpdatedItems(next)
    }

    func deleteAllOfflineMedia() {
        for item in items {
            if let rel = item.localRelativePath {
                let fileURL = store.resolveOfflineFileURL(relativePath: rel)
                try? FileManager.default.removeItem(at: fileURL)
            }
        }
        publishUpdatedItems([])
    }

    func localPlayableURL(for item: OfflineDownloadItem) -> URL? {
        guard item.status == .completed, let rel = item.localRelativePath else { return nil }
        let url = store.resolveOfflineFileURL(relativePath: rel)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    var totalOfflineBytes: Int64 {
        items.reduce(0) { $0 + $1.fileSizeBytes }
    }

    private func updateItem(id: String, transform: (OfflineDownloadItem) -> OfflineDownloadItem) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        var copy = items
        copy[idx] = transform(copy[idx])
        publishUpdatedItems(copy)
    }

    private func markFailed(id: String, message: String) {
        updateItem(id: id) {
            $0.updating(status: .failed, errorMessage: .some(message))
        }
    }

    private func publishUpdatedItems(_ newItems: [OfflineDownloadItem]) {
        // Produce brand-new immutable array value so SwiftUI always invalidates dependent views
        self.items = newItems
        onItemsChanged?(newItems)
    }
}

// MARK: - URLSessionDownloadDelegate (MP4 Direct Files)

extension OfflineDownloadManager: URLSessionDownloadDelegate {
    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let taskId = downloadTask.taskIdentifier
        let progress: Double = totalBytesExpectedToWrite > 0
            ? Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
            : 0

        Task { @MainActor [weak self] in
            guard let self, let itemId = self.activeTaskIds[taskId] else { return }
            self.updateItem(id: itemId) {
                $0.updating(status: .downloading, progress: progress, fileSizeBytes: totalBytesWritten)
            }
        }
    }

    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        let taskId = downloadTask.taskIdentifier
        let ext = downloadTask.originalRequest?.url?.pathExtension.nilIfEmpty ?? "mp4"
        let fileName = "vod_\(UUID().uuidString).\(ext)"
        let destination = PersistenceStore.shared.resolveOfflineFileURL(relativePath: fileName)

        do {
            try FileManager.default.createDirectory(
                at: PersistenceStore.shared.offlineMediaDirectory,
                withIntermediateDirectories: true
            )
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.moveItem(at: location, to: destination)
            let actualBytes = PersistenceStore.shared.computeOfflineFileSize(relativePath: fileName)

            Task { @MainActor [weak self] in
                guard let self, let itemId = self.activeTaskIds.removeValue(forKey: taskId) else { return }
                self.updateItem(id: itemId) {
                    $0.updating(
                        localRelativePath: fileName,
                        status: .completed,
                        progress: 1.0,
                        fileSizeBytes: actualBytes,
                        errorMessage: .some(nil)
                    )
                }
            }
        } catch {
            let errText = error.localizedDescription
            Task { @MainActor [weak self] in
                guard let self, let itemId = self.activeTaskIds.removeValue(forKey: taskId) else { return }
                self.markFailed(id: itemId, message: errText)
            }
        }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        let taskId = task.taskIdentifier
        let msg = error.localizedDescription
        Task { @MainActor [weak self] in
            guard let self, let itemId = self.activeTaskIds.removeValue(forKey: taskId) else { return }
            self.markFailed(id: itemId, message: msg)
        }
    }
}

// MARK: - AVAssetDownloadDelegate (HLS Offline Streams)

extension OfflineDownloadManager: AVAssetDownloadDelegate {
    nonisolated func urlSession(
        _ session: URLSession,
        assetDownloadTask: AVAssetDownloadTask,
        didLoad timeRange: CMTimeRange,
        totalTimeRangesLoaded loadedTimeRanges: [NSValue],
        timeRangeExpectedToLoad: CMTimeRange
    ) {
        let taskId = assetDownloadTask.taskIdentifier
        var loadedSeconds: Double = 0
        for val in loadedTimeRanges {
            loadedSeconds += CMTimeGetSeconds(val.timeRangeValue.duration)
        }
        let expected = CMTimeGetSeconds(timeRangeExpectedToLoad.duration)
        let progress = expected > 0 ? min(max(loadedSeconds / expected, 0), 1) : 0

        Task { @MainActor [weak self] in
            guard let self, let itemId = self.activeTaskIds[taskId] else { return }
            self.updateItem(id: itemId) {
                $0.updating(status: .downloading, progress: progress)
            }
        }
    }

    nonisolated func urlSession(
        _ session: URLSession,
        assetDownloadTask: AVAssetDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        let taskId = assetDownloadTask.taskIdentifier
        let destName = "hls_\(UUID().uuidString).movpkg"
        let destination = PersistenceStore.shared.resolveOfflineFileURL(relativePath: destName)

        do {
            try FileManager.default.createDirectory(
                at: PersistenceStore.shared.offlineMediaDirectory,
                withIntermediateDirectories: true
            )
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.moveItem(at: location, to: destination)
            let actualBytes = PersistenceStore.shared.computeOfflineFileSize(relativePath: destName)

            Task { @MainActor [weak self] in
                guard let self, let itemId = self.activeTaskIds.removeValue(forKey: taskId) else { return }
                self.updateItem(id: itemId) {
                    $0.updating(
                        localRelativePath: destName,
                        status: .completed,
                        progress: 1.0,
                        fileSizeBytes: actualBytes,
                        errorMessage: .some(nil)
                    )
                }
            }
        } catch {
            let errText = error.localizedDescription
            Task { @MainActor [weak self] in
                guard let self, let itemId = self.activeTaskIds.removeValue(forKey: taskId) else { return }
                self.markFailed(id: itemId, message: errText)
            }
        }
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
