import Foundation

public struct EpisodeSegment: Equatable, Hashable, Sendable, Identifiable {
    public var id: String { "\(startIndex)-\(endIndex)" }
    public let title: String
    public let startIndex: Int
    public let endIndex: Int // exclusive

    public init(title: String, startIndex: Int, endIndex: Int) {
        self.title = title
        self.startIndex = startIndex
        self.endIndex = endIndex
    }
}

public struct EpisodeGridLayoutPlan: Equatable, Sendable {
    /// Guaranteed to be 2, 3, or 4 uniform-width columns (never uneven single-column vertical list).
    public let columnCount: Int
    public let segments: [EpisodeSegment]
    public let displayedEpisodes: [PlayEpisode]
    public let totalCount: Int

    public init(
        columnCount: Int,
        segments: [EpisodeSegment],
        displayedEpisodes: [PlayEpisode],
        totalCount: Int
    ) {
        self.columnCount = columnCount
        self.segments = segments
        self.displayedEpisodes = displayedEpisodes
        self.totalCount = totalCount
    }
}

public enum EpisodeGridLayoutCalculator {
    /// Computes uniform grid column count (2, 3, or 4) automatically based on episode label lengths.
    /// Compact mode (e.g. fullscreen side drawer) caps at 3 columns unless all labels are ultra-short.
    public static func recommendedColumns(
        for episodes: [PlayEpisode],
        isCompactDrawer: Bool = false
    ) -> Int {
        guard !episodes.isEmpty else { return 2 }

        let lengths = episodes.map { visualCharacterWeight($0.name) }
        let sorted = lengths.sorted()
        // Use 85th percentile to avoid one anomalous bonus title crushing the whole grid, while guarding against clipping
        let p85Index = min(sorted.count - 1, Int(Double(sorted.count - 1) * 0.85))
        let representativeLen = sorted[p85Index]
        let maxLen = sorted.last ?? 0

        if maxLen <= 5 && representativeLen <= 4 {
            return isCompactDrawer ? 3 : 4
        } else if representativeLen <= 8 && maxLen <= 11 {
            return 3
        } else {
            return 2
        }
    }

    public static func makeSegments(totalCount: Int, segmentSize: Int = 30, reversed: Bool = false) -> [EpisodeSegment] {
        guard totalCount > segmentSize else { return [] }
        var segments: [EpisodeSegment] = []
        var start = 0
        while start < totalCount {
            let end = min(start + segmentSize, totalCount)
            let label: String
            if reversed {
                let high = totalCount - start
                let low = totalCount - end + 1
                label = "\(high)-\(low)"
            } else {
                label = "\(start + 1)-\(end)"
            }
            segments.append(EpisodeSegment(title: label, startIndex: start, endIndex: end))
            start = end
        }
        return segments
    }

    public static func buildPlan(
        episodes: [PlayEpisode],
        reversed: Bool,
        selectedSegmentIndex: Int,
        segmentSize: Int = 30,
        isCompactDrawer: Bool = false
    ) -> EpisodeGridLayoutPlan {
        let ordered = reversed ? Array(episodes.reversed()) : episodes
        let cols = recommendedColumns(for: ordered, isCompactDrawer: isCompactDrawer)
        let segments = makeSegments(totalCount: ordered.count, segmentSize: segmentSize, reversed: reversed)

        let slice: [PlayEpisode]
        if segments.isEmpty {
            slice = ordered
        } else {
            let safeIdx = min(max(0, selectedSegmentIndex), segments.count - 1)
            let seg = segments[safeIdx]
            slice = Array(ordered[seg.startIndex..<seg.endIndex])
        }

        return EpisodeGridLayoutPlan(
            columnCount: cols,
            segments: segments,
            displayedEpisodes: slice,
            totalCount: ordered.count
        )
    }

    /// Finds the segment index containing the given original episode index under current sort order.
    public static func segmentIndex(
        forOriginalEpisodeIndex originalIndex: Int,
        totalCount: Int,
        reversed: Bool,
        segmentSize: Int = 30
    ) -> Int {
        guard totalCount > segmentSize, originalIndex >= 0, originalIndex < totalCount else {
            return 0
        }
        let visualIndex = reversed ? (totalCount - 1 - originalIndex) : originalIndex
        return visualIndex / segmentSize
    }

    private static func visualCharacterWeight(_ text: String) -> Int {
        var weight = 0
        for scalar in text.unicodeScalars {
            // CJK characters are visually wider than ASCII characters
            if scalar.value >= 0x2E80 {
                weight += 2
            } else {
                weight += 1
            }
        }
        return max(1, (weight + 1) / 2)
    }
}
