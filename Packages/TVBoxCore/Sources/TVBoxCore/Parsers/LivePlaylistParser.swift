import Foundation

public enum LivePlaylistParser {
    /// Unified parser supporting M3U / M3U8, TVBox TXT (#genre# + Name,URL#URL2), and JSON formats.
    public static func parse(_ rawInput: String) -> LivePlaylistResult {
        let cleaned = stripUTF8BOM(rawInput).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            return LivePlaylistResult(channels: [], epgURLs: [])
        }

        if cleaned.hasPrefix("{") || cleaned.hasPrefix("[") {
            let jsonResult = parseJSON(cleaned)
            if !jsonResult.channels.isEmpty {
                return jsonResult
            }
        }

        if cleaned.localizedCaseInsensitiveContains("#EXTM3U") ||
            cleaned.localizedCaseInsensitiveContains("#EXTINF") {
            return parseM3U(cleaned)
        }

        return parseTXT(cleaned)
    }

    public static func stripUTF8BOM(_ text: String) -> String {
        if text.hasPrefix("\u{FEFF}") {
            return String(text.dropFirst())
        }
        return text
    }

    /// Parses `url|User-Agent=...&Referer=...` style piped headers and merges with pre-collected headers (e.g. #EXTVLCOPT).
    public static func extractURLAndHeaders(
        from rawURL: String,
        inheritedUA: String? = nil,
        inheritedReferer: String? = nil,
        inheritedExtra: [String: String] = [:]
    ) -> (url: String, headers: StreamRequestHeaders) {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let pipeIndex = trimmed.firstIndex(of: "|") else {
            return (
                trimmed,
                StreamRequestHeaders(
                    userAgent: inheritedUA,
                    referer: inheritedReferer,
                    extraHeaders: inheritedExtra
                )
            )
        }

        let baseURL = String(trimmed[..<pipeIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
        let headerSegment = String(trimmed[trimmed.index(after: pipeIndex)...]).trimmingCharacters(in: .whitespacesAndNewlines)

        var ua = inheritedUA
        var referer = inheritedReferer
        var extra = inheritedExtra

        for pair in headerSegment.split(separator: "&", omittingEmptySubsequences: true) {
            guard let eqIdx = pair.firstIndex(of: "=") else { continue }
            let rawKey = String(pair[..<eqIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
            let rawVal = String(pair[pair.index(after: eqIdx)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            let decodedVal = rawVal.removingPercentEncoding ?? rawVal
            let lowerKey = rawKey.lowercased()

            if lowerKey == "user-agent" || lowerKey == "ua" || lowerKey == "http-user-agent" {
                ua = decodedVal
            } else if lowerKey == "referer" || lowerKey == "referrer" || lowerKey == "http-referrer" || lowerKey == "http-referer" {
                referer = decodedVal
            } else if !rawKey.isEmpty && !decodedVal.isEmpty {
                extra[rawKey] = decodedVal
            }
        }

        return (
            baseURL,
            StreamRequestHeaders(userAgent: ua, referer: referer, extraHeaders: extra)
        )
    }

    // MARK: - M3U / M3U8 Parser

    private struct MutableChannelBucket {
        var name: String
        var group: String
        var logoURL: String?
        var tvgId: String?
        var tvgName: String?
        var lines: [LiveLine] = []
        var seenLineKeys: Set<String> = []
    }

    private static func parseM3U(_ content: String) -> LivePlaylistResult {
        let lines = content.components(separatedBy: .newlines)
        var epgURLs: [String] = []
        var epgSeen = Set<String>()

        var buckets: [MutableChannelBucket] = []
        var bucketIndexByKey: [String: Int] = [:]

        var pendingName: String?
        var pendingGroup: String?
        var pendingLogo: String?
        var pendingTvgId: String?
        var pendingTvgName: String?
        var pendingUA: String?
        var pendingReferer: String?
        var pendingExtra: [String: String] = [:]

        func resetPending() {
            pendingName = nil
            pendingGroup = nil
            pendingLogo = nil
            pendingTvgId = nil
            pendingTvgName = nil
            pendingUA = nil
            pendingReferer = nil
            pendingExtra = [:]
        }

        for rawLine in lines {
            let line = stripUTF8BOM(rawLine).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }

            if line.uppercased().hasPrefix("#EXTM3U") {
                let attrs = parseM3UAttributes(from: line)
                for key in ["x-tvg-url", "url-tvg", "tvg-url"] {
                    if let rawEPG = attrs[key] {
                        let parts = rawEPG
                            .components(separatedBy: CharacterSet(charactersIn: ",;"))
                            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                            .filter { !$0.isEmpty }
                        for url in parts where epgSeen.insert(url).inserted {
                            epgURLs.append(url)
                        }
                    }
                }
                continue
            }

            if line.uppercased().hasPrefix("#EXTINF") {
                // Start of a new channel metadata block; preserve nothing from an abandoned incomplete block
                resetPending()
                let parsed = parseExtInfLine(line)
                pendingName = parsed.title
                pendingGroup = parsed.attributes["group-title"]
                pendingLogo = parsed.attributes["tvg-logo"]
                pendingTvgId = parsed.attributes["tvg-id"]
                pendingTvgName = parsed.attributes["tvg-name"]
                if let ua = parsed.attributes["http-user-agent"] ?? parsed.attributes["user-agent"] {
                    pendingUA = ua
                }
                if let ref = parsed.attributes["http-referrer"] ?? parsed.attributes["http-referer"] ?? parsed.attributes["referer"] {
                    pendingReferer = ref
                }
                continue
            }

            if line.uppercased().hasPrefix("#EXTGRP:") {
                let grp = String(line.dropFirst("#EXTGRP:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !grp.isEmpty {
                    pendingGroup = grp
                }
                continue
            }

            if line.uppercased().hasPrefix("#EXTVLCOPT:") {
                let opt = String(line.dropFirst("#EXTVLCOPT:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
                if let eqIdx = opt.firstIndex(of: "=") {
                    let key = String(opt[..<eqIdx]).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    let value = String(opt[opt.index(after: eqIdx)...]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if key == "http-user-agent" || key == "user-agent" {
                        pendingUA = value
                    } else if key == "http-referrer" || key == "http-referer" || key == "referer" {
                        pendingReferer = value
                    }
                }
                continue
            }

            if line.uppercased().hasPrefix("#KODIPROP:") {
                let prop = String(line.dropFirst("#KODIPROP:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
                if let eqIdx = prop.firstIndex(of: "=") {
                    let key = String(prop[..<eqIdx]).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    let value = String(prop[prop.index(after: eqIdx)...]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if key.contains("stream_headers") {
                        let extracted = extractURLAndHeaders(from: "placeholder|\(value)")
                        if let ua = extracted.headers.userAgent { pendingUA = ua }
                        if let ref = extracted.headers.referer { pendingReferer = ref }
                        for (k, v) in extracted.headers.extraHeaders { pendingExtra[k] = v }
                    }
                }
                continue
            }

            if line.hasPrefix("#") {
                continue
            }

            // Stream URL line (supports optional # multi-line separated variants)
            let channelName = (pendingName?.nilIfEmpty ?? pendingTvgName?.nilIfEmpty ?? "未命名频道")
            let groupName = (pendingGroup?.nilIfEmpty ?? "默认频道")

            let extracted = extractURLAndHeaders(
                from: line,
                inheritedUA: pendingUA,
                inheritedReferer: pendingReferer,
                inheritedExtra: pendingExtra
            )
            guard isPlayableStreamURL(extracted.url) else {
                resetPending()
                continue
            }

            appendChannelLine(
                name: channelName,
                group: groupName,
                logoURL: pendingLogo,
                tvgId: pendingTvgId,
                tvgName: pendingTvgName,
                url: extracted.url,
                headers: extracted.headers,
                buckets: &buckets,
                bucketIndexByKey: &bucketIndexByKey
            )
            resetPending()
        }

        return LivePlaylistResult(
            channels: finalizeBuckets(buckets),
            epgURLs: epgURLs
        )
    }

    /// Parses `#EXTINF:-1 tvg-id="..." group-title="央视,卫视",CCTV-1 综合` safely handling commas inside quotes.
    private static func parseExtInfLine(_ line: String) -> (attributes: [String: String], title: String) {
        var inQuotes = false
        var quoteChar: Character = "\""
        var splitCommaIndex: String.Index?

        var idx = line.startIndex
        while idx < line.endIndex {
            let ch = line[idx]
            if inQuotes {
                if ch == quoteChar {
                    inQuotes = false
                }
            } else {
                if ch == "\"" || ch == "'" {
                    inQuotes = true
                    quoteChar = ch
                } else if ch == "," {
                    splitCommaIndex = idx
                    break
                }
            }
            idx = line.index(after: idx)
        }

        let metaPart: String
        let titlePart: String
        if let comma = splitCommaIndex {
            metaPart = String(line[..<comma])
            titlePart = String(line[line.index(after: comma)...]).trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            metaPart = line
            titlePart = ""
        }

        let attrs = parseM3UAttributes(from: metaPart)
        return (attrs, titlePart)
    }

    private static func parseM3UAttributes(from text: String) -> [String: String] {
        var result: [String: String] = [:]
        let chars = Array(text)
        let count = chars.count
        var i = 0

        while i < count {
            // Skip whitespace and separators
            while i < count && (chars[i].isWhitespace || chars[i] == ",") {
                i += 1
            }
            let keyStart = i
            while i < count && chars[i] != "=" && !chars[i].isWhitespace {
                i += 1
            }
            if i < count && chars[i] == "=" {
                let key = String(chars[keyStart..<i]).lowercased()
                i += 1 // skip '='
                var value = ""
                if i < count && (chars[i] == "\"" || chars[i] == "'") {
                    let quote = chars[i]
                    i += 1
                    let valStart = i
                    while i < count && chars[i] != quote {
                        i += 1
                    }
                    value = String(chars[valStart..<i])
                    if i < count && chars[i] == quote {
                        i += 1
                    }
                } else {
                    let valStart = i
                    while i < count && !chars[i].isWhitespace {
                        i += 1
                    }
                    value = String(chars[valStart..<i])
                }
                if !key.isEmpty {
                    result[key] = value.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            } else {
                // Skip token without '=' (such as #EXTINF:-1)
                while i < count && !chars[i].isWhitespace {
                    i += 1
                }
            }
        }
        return result
    }

    // MARK: - TXT Parser (#genre# + Channel,URL#URL2)

    private static func parseTXT(_ content: String) -> LivePlaylistResult {
        let lines = content.components(separatedBy: .newlines)
        var currentGroup = "默认频道"
        var buckets: [MutableChannelBucket] = []
        var bucketIndexByKey: [String: Int] = [:]

        for rawLine in lines {
            let line = stripUTF8BOM(rawLine).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            if line.hasPrefix("//") { continue }

            // Group header: `央视频道,#genre#`
            if line.localizedCaseInsensitiveContains("#genre#") {
                if let commaIdx = line.firstIndex(of: ",") {
                    let grp = String(line[..<commaIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !grp.isEmpty {
                        currentGroup = grp
                    }
                }
                continue
            }

            // Channel line: `CCTV-1,http://a.m3u8#http://b.m3u8|User-Agent=Foo`
            guard let commaIdx = line.firstIndex(of: ",") else { continue }
            let channelName = String(line[..<commaIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
            let urlPayload = String(line[line.index(after: commaIdx)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !channelName.isEmpty, !urlPayload.isEmpty else { continue }

            // Split multiple lines separated by `#` while preserving URL fragments/headers cleanly
            let rawVariants = splitTXTURLVariants(urlPayload)
            for variant in rawVariants {
                let cleanedVariant: String
                if let dollarIdx = variant.firstIndex(of: "$") {
                    // Some TXT lines carry `url$label`; strip `$label` from URL
                    cleanedVariant = String(variant[..<dollarIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
                } else {
                    cleanedVariant = variant
                }
                let extracted = extractURLAndHeaders(from: cleanedVariant)
                guard isPlayableStreamURL(extracted.url) else { continue }
                appendChannelLine(
                    name: channelName,
                    group: currentGroup,
                    logoURL: nil,
                    tvgId: nil,
                    tvgName: nil,
                    url: extracted.url,
                    headers: extracted.headers,
                    buckets: &buckets,
                    bucketIndexByKey: &bucketIndexByKey
                )
            }
        }

        return LivePlaylistResult(channels: finalizeBuckets(buckets), epgURLs: [])
    }

    private static func splitTXTURLVariants(_ payload: String) -> [String] {
        // Split by `#` only when followed by a scheme like http://, https://, rtsp://, rtmp://, rtp://, udp://
        let schemes = ["http://", "https://", "rtsp://", "rtmp://", "rtp://", "udp://", "mms://"]
        let pieces = payload.components(separatedBy: "#")
        guard pieces.count > 1 else { return [payload] }

        var results: [String] = []
        var buffer = pieces[0]
        for idx in 1..<pieces.count {
            let candidate = pieces[idx].trimmingCharacters(in: .whitespacesAndNewlines)
            let startsWithScheme = schemes.contains { candidate.lowercased().hasPrefix($0) }
            if startsWithScheme {
                results.append(buffer.trimmingCharacters(in: .whitespacesAndNewlines))
                buffer = candidate
            } else {
                buffer += "#" + pieces[idx]
            }
        }
        if !buffer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            results.append(buffer.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return results
    }

    // MARK: - JSON Parser

    private static func parseJSON(_ content: String) -> LivePlaylistResult {
        let stripped = TVBoxCMSParser.stripJSONComments(content)
        guard let data = stripped.data(using: .utf8),
              let jsonObject = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            return LivePlaylistResult(channels: [], epgURLs: [])
        }

        var buckets: [MutableChannelBucket] = []
        var bucketIndexByKey: [String: Int] = [:]
        var epgURLs: [String] = []
        var epgSeen = Set<String>()

        func collectEPG(_ url: String?) {
            guard let u = url?.trimmingCharacters(in: .whitespacesAndNewlines), !u.isEmpty else { return }
            if epgSeen.insert(u).inserted {
                epgURLs.append(u)
            }
        }

        func ingestGroupObject(_ groupDict: [String: Any], fallbackGroup: String) {
            let groupName = (groupDict["group"] as? String)
                ?? (groupDict["groupName"] as? String)
                ?? (groupDict["name"] as? String)
                ?? fallbackGroup
            collectEPG(groupDict["epg"] as? String)

            if let channelsArr = groupDict["channels"] as? [[String: Any]] {
                for ch in channelsArr {
                    ingestChannelObject(ch, defaultGroup: groupName)
                }
            }
        }

        func ingestChannelObject(_ dict: [String: Any], defaultGroup: String) {
            let name = (dict["name"] as? String)
                ?? (dict["title"] as? String)
                ?? (dict["tvgName"] as? String)
                ?? ""
            guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }

            let group = (dict["group"] as? String)
                ?? (dict["groupTitle"] as? String)
                ?? (dict["group-title"] as? String)
                ?? defaultGroup
            let logo = (dict["logo"] as? String) ?? (dict["tvgLogo"] as? String) ?? (dict["tvg-logo"] as? String)
            let tvgId = (dict["tvgId"] as? String) ?? (dict["tvg-id"] as? String)
            let ua = (dict["ua"] as? String) ?? (dict["userAgent"] as? String) ?? (dict["user-agent"] as? String)
            let referer = (dict["referer"] as? String) ?? (dict["referrer"] as? String)
            var extraHeaders: [String: String] = [:]
            if let hdrs = dict["headers"] as? [String: String] {
                extraHeaders = hdrs
            }

            var rawURLs: [String] = []
            if let urls = dict["urls"] as? [String] {
                rawURLs.append(contentsOf: urls)
            }
            if let singleURL = dict["url"] as? String {
                rawURLs.append(singleURL)
            }

            for raw in rawURLs {
                for variant in splitTXTURLVariants(raw) {
                    let extracted = extractURLAndHeaders(
                        from: variant,
                        inheritedUA: ua,
                        inheritedReferer: referer,
                        inheritedExtra: extraHeaders
                    )
                    guard isPlayableStreamURL(extracted.url) else { continue }
                    appendChannelLine(
                        name: name,
                        group: group,
                        logoURL: logo,
                        tvgId: tvgId,
                        tvgName: name,
                        url: extracted.url,
                        headers: extracted.headers,
                        buckets: &buckets,
                        bucketIndexByKey: &bucketIndexByKey
                    )
                }
            }
        }

        if let array = jsonObject as? [[String: Any]] {
            for item in array {
                if item["channels"] is [[String: Any]] {
                    ingestGroupObject(item, fallbackGroup: "默认频道")
                } else {
                    ingestChannelObject(item, defaultGroup: "默认频道")
                }
            }
        } else if let root = jsonObject as? [String: Any] {
            collectEPG(root["epg"] as? String)
            if let groups = root["groups"] as? [[String: Any]] {
                for g in groups { ingestGroupObject(g, fallbackGroup: "默认频道") }
            }
            if let lives = root["lives"] as? [[String: Any]] {
                for live in lives {
                    collectEPG(live["epg"] as? String)
                    if let channels = live["channels"] as? [[String: Any]] {
                        let grpFallback = (live["name"] as? String) ?? "默认频道"
                        for ch in channels {
                            if ch["channels"] is [[String: Any]] {
                                ingestGroupObject(ch, fallbackGroup: grpFallback)
                            } else {
                                ingestChannelObject(ch, defaultGroup: grpFallback)
                            }
                        }
                    }
                }
            }
            if let channels = root["channels"] as? [[String: Any]] {
                for ch in channels {
                    ingestChannelObject(ch, defaultGroup: (root["group"] as? String) ?? "默认频道")
                }
            }
        }

        return LivePlaylistResult(channels: finalizeBuckets(buckets), epgURLs: epgURLs)
    }

    // MARK: - Same-Name Channel Multi-Line Merging

    private static func appendChannelLine(
        name: String,
        group: String,
        logoURL: String?,
        tvgId: String?,
        tvgName: String?,
        url: String,
        headers: StreamRequestHeaders,
        buckets: inout [MutableChannelBucket],
        bucketIndexByKey: inout [String: Int]
    ) {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanGroup = group.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? "默认频道"
        let mergeKey = "\(cleanGroup.lowercased())|\(cleanName.lowercased())"
        let lineDedupKey = "\(url)|\(headers.userAgent ?? "")|\(headers.referer ?? "")"

        if let existingIndex = bucketIndexByKey[mergeKey] {
            if buckets[existingIndex].seenLineKeys.insert(lineDedupKey).inserted {
                let lineNumber = buckets[existingIndex].lines.count + 1
                buckets[existingIndex].lines.append(
                    LiveLine(label: "线路\(lineNumber)", url: url, headers: headers)
                )
            }
            if buckets[existingIndex].logoURL == nil, let logo = logoURL?.nilIfEmpty {
                buckets[existingIndex].logoURL = logo
            }
            if buckets[existingIndex].tvgId == nil, let id = tvgId?.nilIfEmpty {
                buckets[existingIndex].tvgId = id
            }
        } else {
            var bucket = MutableChannelBucket(
                name: cleanName,
                group: cleanGroup,
                logoURL: logoURL?.nilIfEmpty,
                tvgId: tvgId?.nilIfEmpty,
                tvgName: tvgName?.nilIfEmpty
            )
            bucket.seenLineKeys.insert(lineDedupKey)
            bucket.lines.append(LiveLine(label: "线路1", url: url, headers: headers))
            bucketIndexByKey[mergeKey] = buckets.count
            buckets.append(bucket)
        }
    }

    private static func finalizeBuckets(_ buckets: [MutableChannelBucket]) -> [LiveChannel] {
        buckets.enumerated().map { idx, b in
            LiveChannel(
                id: "\(idx)#\(b.group)#\(b.name)",
                name: b.name,
                group: b.group,
                logoURL: b.logoURL,
                tvgId: b.tvgId,
                tvgName: b.tvgName,
                lines: b.lines
            )
        }
    }

    private static func isPlayableStreamURL(_ url: String) -> Bool {
        let lower = url.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return false }
        return lower.hasPrefix("http://") ||
            lower.hasPrefix("https://") ||
            lower.hasPrefix("rtsp://") ||
            lower.hasPrefix("rtmp://") ||
            lower.hasPrefix("rtp://") ||
            lower.hasPrefix("udp://") ||
            lower.hasPrefix("mms://")
    }
}
