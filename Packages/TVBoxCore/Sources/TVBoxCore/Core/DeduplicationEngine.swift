import Foundation

public enum DeduplicationEngine {
    /// Generates a stable composite unique key (never raw external vod_id alone).
    public static func makeCompositeKey(
        siteKey: String,
        categoryId: String,
        vodId: String,
        title: String,
        disambiguator: String? = nil
    ) -> String {
        let s = siteKey.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let c = categoryId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let v = vodId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let t = normalizeTitle(title)
        if let extra = disambiguator, !extra.isEmpty {
            return "\(s)::\(c)::\(v)::\(t)::\(extra)"
        }
        return "\(s)::\(c)::\(v)::\(t)"
    }

    public static func normalizeTitle(_ title: String) -> String {
        title
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
    }

    /// Deduplicates external VOD responses that frequently contain duplicate vod_id or duplicate title entries.
    /// Guarantees every returned item has a unique `compositeKey` safe for SwiftUI `ForEach`.
    public static func deduplicate(_ items: [VodItem]) -> [VodItem] {
        var seenComposite = Set<String>()
        var seenSiteVodId = Set<String>()
        var seenSiteTitle = Set<String>()
        var result: [VodItem] = []
        result.reserveCapacity(items.count)

        for item in items {
            let siteVodKey = "\(item.siteKey.lowercased())::\(item.vodId.lowercased())"
            let siteTitleKey = "\(item.siteKey.lowercased())::\(normalizeTitle(item.title))"

            // Skip exact duplicate vod_id within same site or duplicate title within same site
            if !seenSiteVodId.insert(siteVodKey).inserted {
                continue
            }
            if !seenSiteTitle.insert(siteTitleKey).inserted {
                continue
            }
            if !seenComposite.insert(item.compositeKey).inserted {
                continue
            }
            result.append(item)
        }
        return result
    }

    /// Appends a new page of VOD items while deduplicating against already loaded pages.
    public static func mergePage(existing: [VodItem], incoming: [VodItem]) -> [VodItem] {
        var seenComposite = Set<String>()
        var seenSiteVodId = Set<String>()
        var seenSiteTitle = Set<String>()
        var result: [VodItem] = []
        result.reserveCapacity(existing.count + incoming.count)

        for item in existing {
            seenComposite.insert(item.compositeKey)
            seenSiteVodId.insert("\(item.siteKey.lowercased())::\(item.vodId.lowercased())")
            seenSiteTitle.insert("\(item.siteKey.lowercased())::\(normalizeTitle(item.title))")
            result.append(item)
        }

        for item in incoming {
            let siteVodKey = "\(item.siteKey.lowercased())::\(item.vodId.lowercased())"
            let siteTitleKey = "\(item.siteKey.lowercased())::\(normalizeTitle(item.title))"
            if seenComposite.contains(item.compositeKey) ||
                seenSiteVodId.contains(siteVodKey) ||
                seenSiteTitle.contains(siteTitleKey) {
                continue
            }
            seenComposite.insert(item.compositeKey)
            seenSiteVodId.insert(siteVodKey)
            seenSiteTitle.insert(siteTitleKey)
            result.append(item)
        }

        return result
    }
}
