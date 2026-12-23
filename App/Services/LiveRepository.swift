import Foundation
import TVBoxCore

struct LoadedLivePayload: Equatable, Sendable {
    let sourceLabel: String
    let isCustomSource: Bool
    let result: LivePlaylistResult
}

final class LiveRepository: @unchecked Sendable {
    static let shared = LiveRepository()
    private let network = NetworkClient.shared

    private init() {}

    /// Loads live TV playlist strictly honoring custom live source override regardless of subscription `lives`.
    func loadLivePlaylist(
        customLiveSource: String,
        subscriptionLives: [LiveSourceDescriptor]
    ) async throws -> LoadedLivePayload {
        let resolution = LiveSourceResolver.resolve(
            customLiveSource: customLiveSource,
            subscriptionLives: subscriptionLives
        )

        switch resolution {
        case .customURL(let urlString):
            let text = try await network.fetchText(urlString: urlString)
            let parsed = LivePlaylistParser.parse(text)
            guard !parsed.channels.isEmpty else {
                throw NSError(
                    domain: "TVBoxLive",
                    code: -2,
                    userInfo: [NSLocalizedDescriptionKey: "自定义直播源未解析到可播频道"]
                )
            }
            return LoadedLivePayload(
                sourceLabel: "自定义直播源",
                isCustomSource: true,
                result: parsed
            )

        case .customInlineContent(let content):
            let parsed = LivePlaylistParser.parse(content)
            guard !parsed.channels.isEmpty else {
                throw NSError(
                    domain: "TVBoxLive",
                    code: -2,
                    userInfo: [NSLocalizedDescriptionKey: "自定义直播内容格式无法识别或为空"]
                )
            }
            return LoadedLivePayload(
                sourceLabel: "自定义直播源",
                isCustomSource: true,
                result: parsed
            )

        case .subscriptionURL(let descriptor):
            if descriptor.url == "builtin://live" {
                let parsed = LivePlaylistParser.parse(BuiltinCatalogProvider.builtinLiveM3U)
                return LoadedLivePayload(
                    sourceLabel: descriptor.name,
                    isCustomSource: false,
                    result: parsed
                )
            }
            let text = try await network.fetchText(urlString: descriptor.url)
            var parsed = LivePlaylistParser.parse(text)
            if let subEPG = descriptor.epgURL, !subEPG.isEmpty, !parsed.epgURLs.contains(subEPG) {
                parsed = LivePlaylistResult(channels: parsed.channels, epgURLs: [subEPG] + parsed.epgURLs)
            }
            return LoadedLivePayload(
                sourceLabel: descriptor.name,
                isCustomSource: false,
                result: parsed
            )

        case .builtinDefault:
            let parsed = LivePlaylistParser.parse(BuiltinCatalogProvider.builtinLiveM3U)
            return LoadedLivePayload(
                sourceLabel: "精选公开直播",
                isCustomSource: false,
                result: parsed
            )
        }
    }

    /// Lightweight EPG lookup supporting standard DIYP/XMLTV-style JSON endpoints when available.
    func fetchCurrentProgramTitle(epgURLTemplate: String, channelName: String) async -> String? {
        let trimmed = epgURLTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let today = formatter.string(from: Date())
        let encodedChannel = channelName.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? channelName

        let requestURL: String
        if trimmed.contains("{name}") {
            requestURL = trimmed
                .replacingOccurrences(of: "{name}", with: encodedChannel)
                .replacingOccurrences(of: "{date}", with: today)
        } else if trimmed.lowercased().hasSuffix(".xml") || trimmed.lowercased().hasSuffix(".gz") {
            return nil
        } else {
            let sep = trimmed.contains("?") ? "&" : "?"
            requestURL = "\(trimmed)\(sep)ch=\(encodedChannel)&date=\(today)"
        }

        guard let raw = try? await network.fetchText(urlString: requestURL),
              let data = raw.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = root["epg_data"] as? [[String: Any]] else {
            return nil
        }

        let timeFmt = DateFormatter()
        timeFmt.dateFormat = "HH:mm"
        let nowHM = timeFmt.string(from: Date())

        for entry in list {
            let start = (entry["start"] as? String) ?? ""
            let end = (entry["end"] as? String) ?? ""
            let title = (entry["title"] as? String) ?? ""
            if !title.isEmpty && start <= nowHM && nowHM <= end {
                return "\(start)-\(end) \(title)"
            }
        }
        return (list.first?["title"] as? String)
    }
}
