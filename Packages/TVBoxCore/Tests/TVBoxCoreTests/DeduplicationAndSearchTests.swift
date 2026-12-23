import XCTest
@testable import TVBoxCore

final class DeduplicationAndSearchTests: XCTestCase {
    func testCompositeKeyAndPageMergeDeduplication() {
        let a1 = VodItem(vodId: "42", siteKey: "siteA", title: "测试影片", categoryId: "1")
        let a2DuplicateId = VodItem(vodId: "42", siteKey: "siteA", title: "测试影片 改名", categoryId: "1")
        let a3DuplicateTitle = VodItem(vodId: "99", siteKey: "siteA", title: "  测试影片 ", categoryId: "2")
        let b1DifferentSite = VodItem(vodId: "42", siteKey: "siteB", title: "测试影片", categoryId: "1")

        let page1 = DeduplicationEngine.deduplicate([a1, a2DuplicateId, a3DuplicateTitle])
        XCTAssertEqual(page1.count, 1)

        // Different site with same vod_id must have distinct composite key and NOT collide
        XCTAssertNotEqual(a1.compositeKey, b1DifferentSite.compositeKey)

        let page2Item = VodItem(vodId: "100", siteKey: "siteA", title: "新电影", categoryId: "1")
        let merged = DeduplicationEngine.mergePage(existing: page1, incoming: [a1, a3DuplicateTitle, page2Item])
        XCTAssertEqual(merged.count, 2)
        XCTAssertEqual(Set(merged.map(\.id)).count, 2)
    }

    func testMultiFieldSearchDoesNotOverFilterQualityOrGenre() {
        let builtin = BuiltinCatalogProvider.catalogItems

        let res4K = SearchMatcher.filter(builtin, query: "4K")
        XCTAssertTrue(res4K.contains(where: { $0.vodId == "builtin-sintel-4k" }))

        let res1080 = SearchMatcher.filter(builtin, query: "1080P")
        XCTAssertGreaterThanOrEqual(res1080.count, 4)

        let resSciFi = SearchMatcher.filter(builtin, query: "科幻")
        XCTAssertGreaterThanOrEqual(resSciFi.count, 2)

        let resActor = SearchMatcher.filter(builtin, query: "Patrick Stewart")
        XCTAssertEqual(resActor.first?.vodId, "builtin-angel-one-series")

        // Remote search results returned by backend must never be wiped out to empty
        let backendItems = [
            VodItem(vodId: "7", siteKey: "ext", title: "阿凡达", remarks: "国语中字", genre: "动作")
        ]
        let merged = SearchMatcher.mergeRemoteSearchResults(backendItems, query: "4K")
        XCTAssertEqual(merged.count, 1)
    }

    func testEpisodeGridColumnsSegmentsAndSortSync() {
        let shortEpisodes = (1...45).map { PlayEpisode(name: "第\($0)集", url: "https://e.com/\($0).m3u8", index: $0 - 1) }
        let longEpisodes = (1...6).map { PlayEpisode(name: "第0\($0)集 超长剧集副标题演示", url: "https://e.com/\($0).m3u8", index: $0 - 1) }

        XCTAssertEqual(EpisodeGridLayoutCalculator.recommendedColumns(for: shortEpisodes, isCompactDrawer: false), 4)
        XCTAssertEqual(EpisodeGridLayoutCalculator.recommendedColumns(for: shortEpisodes, isCompactDrawer: true), 3)
        XCTAssertEqual(EpisodeGridLayoutCalculator.recommendedColumns(for: longEpisodes, isCompactDrawer: false), 2)

        let forwardPlan = EpisodeGridLayoutCalculator.buildPlan(
            episodes: shortEpisodes,
            reversed: false,
            selectedSegmentIndex: 1,
            segmentSize: 30
        )
        XCTAssertEqual(forwardPlan.segments.count, 2)
        XCTAssertEqual(forwardPlan.segments[0].title, "1-30")
        XCTAssertEqual(forwardPlan.segments[1].title, "31-45")
        XCTAssertEqual(forwardPlan.displayedEpisodes.count, 15)
        XCTAssertEqual(forwardPlan.displayedEpisodes.first?.name, "第31集")

        let reversedPlan = EpisodeGridLayoutCalculator.buildPlan(
            episodes: shortEpisodes,
            reversed: true,
            selectedSegmentIndex: 0,
            segmentSize: 30
        )
        XCTAssertEqual(reversedPlan.segments[0].title, "45-16")
        XCTAssertEqual(reversedPlan.displayedEpisodes.first?.name, "第45集")

        let segForEp45Reversed = EpisodeGridLayoutCalculator.segmentIndex(
            forOriginalEpisodeIndex: 44,
            totalCount: 45,
            reversed: true,
            segmentSize: 30
        )
        XCTAssertEqual(segForEp45Reversed, 0)
    }
}
