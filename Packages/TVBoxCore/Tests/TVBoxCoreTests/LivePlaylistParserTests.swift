import XCTest
@testable import TVBoxCore

final class LivePlaylistParserTests: XCTestCase {
    func testM3UWithBOMCommaGroupExtGrpEPGVLCOptPipedHeadersAndMerge() {
        let m3u = "\u{FEFF}" + """
        #EXTM3U x-tvg-url="https://epg.example.com/e1.xml,https://epg.example.com/e2.xml" url-tvg="https://epg.example.com/e3.xml"
        #EXTINF:-1 tvg-id="cctv1" tvg-name="CCTV-1" tvg-logo="https://img.example.com/c1.png" group-title="央视,卫视频道",CCTV-1 综合
        #EXTVLCOPT:http-user-agent=VLC-Agent/3.0
        #EXTVLCOPT:http-referrer=https://ref.example.com/
        https://live.example.com/cctv1/main.m3u8
        #EXTINF:-1 tvg-id="cctv1" group-title="央视,卫视频道",CCTV-1 综合
        https://live.example.com/cctv1/backup.m3u8|User-Agent=PipeAgent%2F1.0&Referer=https://pipe.example.com/
        #EXTINF:-1 tvg-id="cctv1" group-title="央视,卫视频道",CCTV-1 综合
        https://live.example.com/cctv1/backup.m3u8|User-Agent=PipeAgent%2F1.0&Referer=https://pipe.example.com/
        #EXTINF:-1,体育高清
        #EXTGRP:体育专区
        https://live.example.com/sport/index.m3u8
        """

        let result = LivePlaylistParser.parse(m3u)

        XCTAssertEqual(result.epgURLs, [
            "https://epg.example.com/e1.xml",
            "https://epg.example.com/e2.xml",
            "https://epg.example.com/e3.xml"
        ])
        XCTAssertEqual(result.groups, ["央视,卫视频道", "体育专区"])
        XCTAssertEqual(result.channels.count, 2)

        let cctv1 = result.channels[0]
        XCTAssertEqual(cctv1.name, "CCTV-1 综合")
        XCTAssertEqual(cctv1.group, "央视,卫视频道")
        XCTAssertEqual(cctv1.logoURL, "https://img.example.com/c1.png")
        // Same-name channel merged to 2 deduplicated lines (3rd identical line skipped)
        XCTAssertEqual(cctv1.lines.count, 2)
        XCTAssertEqual(cctv1.lines[0].url, "https://live.example.com/cctv1/main.m3u8")
        XCTAssertEqual(cctv1.lines[0].headers.userAgent, "VLC-Agent/3.0")
        XCTAssertEqual(cctv1.lines[0].headers.referer, "https://ref.example.com/")
        XCTAssertEqual(cctv1.lines[1].url, "https://live.example.com/cctv1/backup.m3u8")
        XCTAssertEqual(cctv1.lines[1].headers.userAgent, "PipeAgent/1.0")
        XCTAssertEqual(cctv1.lines[1].headers.referer, "https://pipe.example.com/")

        let sport = result.channels[1]
        XCTAssertEqual(sport.name, "体育高清")
        XCTAssertEqual(sport.group, "体育专区")
        XCTAssertEqual(sport.lines.count, 1)
    }

    func testTXTWithGenreAndHashMultiLinesAndPipedHeaders() {
        let txt = "\u{FEFF}" + """
        国际频道,#genre#
        DW 德国之声,https://a.example.com/dw1.m3u8#https://b.example.com/dw2.m3u8|User-Agent=CustomUA&Referer=https://dw.example.com
        DW 德国之声,https://c.example.com/dw3.m3u8
        测试专区,#genre#
        测试台,https://test.example.com/live.m3u8$标清
        """

        let result = LivePlaylistParser.parse(txt)
        XCTAssertEqual(result.groups, ["国际频道", "测试专区"])
        XCTAssertEqual(result.channels.count, 2)

        let dw = result.channels[0]
        XCTAssertEqual(dw.name, "DW 德国之声")
        XCTAssertEqual(dw.group, "国际频道")
        XCTAssertEqual(dw.lines.count, 3)
        XCTAssertEqual(dw.lines[0].url, "https://a.example.com/dw1.m3u8")
        XCTAssertEqual(dw.lines[1].url, "https://b.example.com/dw2.m3u8")
        XCTAssertEqual(dw.lines[1].headers.userAgent, "CustomUA")
        XCTAssertEqual(dw.lines[1].headers.referer, "https://dw.example.com")
        XCTAssertEqual(dw.lines[2].url, "https://c.example.com/dw3.m3u8")

        let testChannel = result.channels[1]
        XCTAssertEqual(testChannel.lines.first?.url, "https://test.example.com/live.m3u8")
    }

    func testJSONLiveFormatWithGroupsAndHeaders() {
        let json = """
        {
          "epg": "https://epg.example.com/json-epg.xml",
          "groups": [
            {
              "name": "新闻",
              "channels": [
                {
                  "name": "News HD",
                  "logo": "https://img.example.com/news.png",
                  "ua": "JsonUA/2.0",
                  "referer": "https://news.example.com",
                  "urls": [
                    "https://stream1.example.com/news.m3u8",
                    "https://stream2.example.com/news.m3u8|User-Agent=OverrideUA"
                  ]
                }
              ]
            }
          ]
        }
        """

        let result = LivePlaylistParser.parse(json)
        XCTAssertEqual(result.epgURLs, ["https://epg.example.com/json-epg.xml"])
        XCTAssertEqual(result.groups, ["新闻"])
        XCTAssertEqual(result.channels.count, 1)
        XCTAssertEqual(result.channels[0].lines.count, 2)
        XCTAssertEqual(result.channels[0].lines[0].headers.userAgent, "JsonUA/2.0")
        XCTAssertEqual(result.channels[0].lines[1].headers.userAgent, "OverrideUA")
        XCTAssertEqual(result.channels[0].lines[1].headers.referer, "https://news.example.com")
    }

    func testBuiltinLiveM3UParsesCleanlyWithMergedLines() {
        let parsed = LivePlaylistParser.parse(BuiltinCatalogProvider.builtinLiveM3U)
        XCTAssertGreaterThanOrEqual(parsed.channels.count, 5)
        let akamai = parsed.channels.first(where: { $0.name.contains("Akamai") })
        XCTAssertNotNil(akamai)
        XCTAssertEqual(akamai?.lines.count, 2)
    }
}
