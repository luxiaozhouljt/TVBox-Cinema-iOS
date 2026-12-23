import Foundation

public enum HLSManifestParser {
    /// Parses HLS master playlist `#EXT-X-STREAM-INF` entries to expose truthful multi-bitrate quality options.
    /// Returned list starts with `.auto`, followed by variants sorted from highest resolution/bandwidth to lowest.
    public static func parseMasterPlaylist(_ manifestText: String, baseURL: URL) -> [StreamQualityOption] {
        let lines = LivePlaylistParser.stripUTF8BOM(manifestText).components(separatedBy: .newlines)
        var variants: [StreamQualityOption] = []
        var seenLabels = Set<String>()

        var pendingBandwidth = 0
        var pendingWidth = 0
        var pendingHeight = 0
        var hasPendingInf = false

        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }

            if line.hasPrefix("#EXT-X-STREAM-INF:") {
                let body = String(line.dropFirst("#EXT-X-STREAM-INF:".count))
                let attrs = parseCommaAttributes(body)
                pendingBandwidth = Int(attrs["BANDWIDTH"] ?? attrs["AVERAGE-BANDWIDTH"] ?? "0") ?? 0
                pendingWidth = 0
                pendingHeight = 0
                if let res = attrs["RESOLUTION"] {
                    let parts = res.lowercased().split(separator: "x")
                    if parts.count == 2, let w = Int(parts[0]), let h = Int(parts[1]) {
                        pendingWidth = w
                        pendingHeight = h
                    }
                }
                hasPendingInf = true
                continue
            }

            if line.hasPrefix("#") {
                continue
            }

            if hasPendingInf {
                hasPendingInf = false
                // Ignore audio-only variants (no resolution and tiny bandwidth)
                if pendingWidth == 0 && pendingHeight == 0 && pendingBandwidth < 200_000 {
                    continue
                }
                let resolvedURL = URL(string: line, relativeTo: baseURL)?.absoluteURL.absoluteString ?? line
                let label = StreamQualityOption.truthfulLabel(
                    width: pendingWidth,
                    height: pendingHeight,
                    bandwidth: pendingBandwidth
                )
                variants.append(
                    StreamQualityOption(
                        id: "\(pendingWidth)x\(pendingHeight)#\(pendingBandwidth)#\(resolvedURL)",
                        label: label,
                        width: pendingWidth,
                        height: pendingHeight,
                        bandwidth: pendingBandwidth,
                        streamURL: resolvedURL
                    )
                )
            }
        }

        // Sort highest resolution & highest bandwidth first, deduplicating same label by keeping highest bitrate
        let sorted = variants.sorted { lhs, rhs in
            if lhs.height != rhs.height { return lhs.height > rhs.height }
            if lhs.width != rhs.width { return lhs.width > rhs.width }
            return lhs.bandwidth > rhs.bandwidth
        }

        var uniqueHighestPerTier: [StreamQualityOption] = []
        for variant in sorted {
            if seenLabels.insert(variant.label).inserted {
                uniqueHighestPerTier.append(variant)
            }
        }

        return [.auto] + uniqueHighestPerTier
    }

    private static func parseCommaAttributes(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        var current = ""
        var inQuotes = false
        var tokens: [String] = []

        for ch in text {
            if ch == "\"" {
                inQuotes.toggle()
                current.append(ch)
            } else if ch == "," && !inQuotes {
                tokens.append(current)
                current = ""
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty { tokens.append(current) }

        for token in tokens {
            guard let eq = token.firstIndex(of: "=") else { continue }
            let key = String(token[..<eq]).trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            let val = String(token[token.index(after: eq)...])
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            result[key] = val
        }
        return result
    }
}
