import Foundation

public enum SearchMatcher {
    /// Multi-field matcher across title, remarks, quality badge, genre, category, actors, director, year, and area.
    /// Prevents over-filtering so searching for "4K", "1080P", "科幻", actor names, or genres never falsely empties results.
    public static func matches(_ item: VodItem, query: String) -> Bool {
        let tokens = tokenize(query)
        guard !tokens.isEmpty else { return true }

        let searchableText = [
            item.title,
            item.remarks,
            item.qualityBadge,
            item.genre,
            item.categoryName,
            item.actors,
            item.director,
            item.year,
            item.area,
            item.synopsis
        ]
        .joined(separator: " ")
        .lowercased()

        // Every whitespace-separated token must appear in at least one field (AND semantics across tokens, OR across fields)
        return tokens.allSatisfy { token in
            searchableText.contains(token)
        }
    }

    /// Filters local/builtin items directly using multi-field matching.
    public static func filter(_ items: [VodItem], query: String) -> [VodItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        return DeduplicationEngine.deduplicate(items.filter { matches($0, query: trimmed) })
    }

    /// Merges remote CMS search results safely: preserves backend results matching any metadata field,
    /// and NEVER drops backend-returned results to empty when the backend already matched a query like "4K" or "动作".
    public static func mergeRemoteSearchResults(_ remoteItems: [VodItem], query: String) -> [VodItem] {
        let deduped = DeduplicationEngine.deduplicate(remoteItems)
        guard !deduped.isEmpty else { return [] }

        let tokens = tokenize(query)
        guard !tokens.isEmpty else { return deduped }

        // Prioritize items that directly match multi-field metadata, then keep remaining backend results
        // so strict client-side filtering can never wipe out valid server matches.
        var strongMatches: [VodItem] = []
        var secondaryMatches: [VodItem] = []
        for item in deduped {
            if matches(item, query: query) {
                strongMatches.append(item)
            } else {
                secondaryMatches.append(item)
            }
        }
        return strongMatches + secondaryMatches
    }

    private static func tokenize(_ query: String) -> [String] {
        query
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
            .filter { !$0.isEmpty }
    }
}

/// Resolves the effective live TV source following the strict precedence rule:
/// Custom Live Source (Settings) ALWAYS takes precedence regardless of whether the active subscription defines `lives`.
/// Clearing Custom Live Source falls back to the active subscription's `lives`, and finally to the built-in public live source.
public enum EffectiveLiveSourceResolution: Equatable, Sendable {
    case customURL(String)
    case customInlineContent(String)
    case subscriptionURL(LiveSourceDescriptor)
    case builtinDefault
}

public enum LiveSourceResolver {
    public static func resolve(
        customLiveSource: String,
        subscriptionLives: [LiveSourceDescriptor]
    ) -> EffectiveLiveSourceResolution {
        let trimmedCustom = customLiveSource.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedCustom.isEmpty {
            let lower = trimmedCustom.lowercased()
            if lower.hasPrefix("http://") || lower.hasPrefix("https://") {
                return .customURL(trimmedCustom)
            }
            return .customInlineContent(trimmedCustom)
        }

        if let firstSubLive = subscriptionLives.first(where: { !$0.url.isEmpty }) {
            return .subscriptionURL(firstSubLive)
        }

        return .builtinDefault
    }
}
