import XCTest
@testable import TVBoxCore

final class TVBoxCMSParserTests: XCTestCase {
    func testSubscriptionJSONWithCommentsFiltersJarAndKeepsCMS() {
        let raw = """
        // Top comment
        {
          /* Block comment */
          "sites": [
            { "key": "cms_json", "name": "JSON资源站", "type": 1, "api": "https://api.example.com/provide/vod/", "searchable": 1 },
            { "key": "cms_xml", "name": "XML资源站", "type": 0, "api": "https://xml.example.com/provide/vod/at/xml/", "searchable": 1 },
            { "key": "jar_spider", "name": "安卓爬虫", "type": 3, "api": "csp_Demo", "searchable": 1 },
            { "key": "remote_api", "name": "远端站", "type": 4, "api": "http://remote.example.com/vod", "searchable": 0 }
          ],
          "lives": [
            { "name": "默认直播", "url": "https://live.example.com/tv.m3u", "epg": "https://epg.example.com/epg.xml" }
          ]
        }
        """

        let payload = TVBoxCMSParser.parseSubscriptionJSON(raw)
        XCTAssertEqual(payload.sites.count, 3)
        XCTAssertEqual(payload.ignoredUnsupportedCount, 1)
        XCTAssertEqual(payload.sites[0].type, .jsonCMS)
        XCTAssertEqual(payload.sites[1].type, .xmlCMS)
        XCTAssertEqual(payload.sites[2].type, .remoteAPI)
        XCTAssertFalse(payload.sites[2].searchable)
        XCTAssertEqual(payload.lives.count, 1)
        XCTAssertEqual(payload.lives[0].url, "https://live.example.com/tv.m3u")
        XCTAssertEqual(payload.lives[0].epgURL, "https://epg.example.com/epg.xml")
    }

    func testJSONCMSResponseHandlesNullsDuplicatesAndPlaySources() {
        let json = """
        {
          "page": "1",
          "pagecount": 5,
          "class": [
            { "type_id": 1, "type_name": "电影" },
            { "type_id": "2", "type_name": "电视剧" }
          ],
          "list": [
            {
              "vod_id": 1001,
              "vod_name": "星际穿越",
              "vod_pic": null,
              "vod_remarks": "1080P",
              "type_id": 1,
              "type_name": "电影",
              "vod_actor": null,
              "vod_content": "<p>太空科幻&nbsp;史诗</p>",
              "vod_play_from": "主线HLS$$$备用MP4",
              "vod_play_url": "第1集$https://a.example.com/1.m3u8#第2集$https://a.example.com/2.m3u8$$$正片$https://b.example.com/movie.mp4"
            },
            {
              "vod_id": 1001,
              "vod_name": "星际穿越",
              "vod_remarks": "重复项",
              "type_id": 1
            }
          ]
        }
        """

        let page = TVBoxCMSParser.parseCMSResponse(json, siteKey: "demo_site")
        XCTAssertEqual(page.categories.count, 2)
        XCTAssertEqual(page.page, 1)
        XCTAssertEqual(page.pageCount, 5)
        XCTAssertTrue(page.hasMorePages)
        XCTAssertEqual(page.items.count, 1)

        let vod = page.items[0]
        XCTAssertEqual(vod.title, "星际穿越")
        XCTAssertEqual(vod.posterURL, "")
        XCTAssertEqual(vod.synopsis, "太空科幻 史诗")
        XCTAssertEqual(vod.playSources.count, 2)
        XCTAssertEqual(vod.playSources[0].name, "主线HLS")
        XCTAssertEqual(vod.playSources[0].episodes.count, 2)
        XCTAssertEqual(vod.playSources[1].episodes[0].url, "https://b.example.com/movie.mp4")
    }

    func testXMLCMSResponseParsing() {
        let xml = """
        <?xml version="1.0" encoding="utf-8"?>
        <rss version="5.1">
          <class>
            <ty id="1">电影</ty>
            <ty id="2">动漫</ty>
          </class>
          <list page="1" pagecount="2">
            <video>
              <id>88</id>
              <tid>2</tid>
              <name><![CDATA[大雄兔]]></name>
              <type>动漫</type>
              <note>1080P</note>
              <dl>
                <dd flag="m3u8"><![CDATA[正片$https://test.example.com/bbb.m3u8]]></dd>
              </dl>
            </video>
          </list>
        </rss>
        """

        let page = TVBoxCMSParser.parseCMSResponse(xml, siteKey: "xml_site")
        XCTAssertEqual(page.categories.count, 2)
        XCTAssertEqual(page.pageCount, 2)
        XCTAssertEqual(page.items.count, 1)
        XCTAssertEqual(page.items[0].title, "大雄兔")
        XCTAssertEqual(page.items[0].playSources.first?.name, "m3u8")
        XCTAssertEqual(page.items[0].playSources.first?.episodes.first?.url, "https://test.example.com/bbb.m3u8")
    }

    func testHLSManifestParserPrefersHighestResolutionAndTruthfulLabels() {
        let manifest = """
        #EXTM3U
        #EXT-X-STREAM-INF:BANDWIDTH=800000,RESOLUTION=640x360
        low.m3u8
        #EXT-X-STREAM-INF:BANDWIDTH=6200000,RESOLUTION=1920x1080
        high.m3u8
        #EXT-X-STREAM-INF:BANDWIDTH=2500000,RESOLUTION=1280x720
        mid.m3u8
        """
        let base = URL(string: "https://cdn.example.com/video/master.m3u8")!
        let options = HLSManifestParser.parseMasterPlaylist(manifest, baseURL: base)

        XCTAssertEqual(options.map(\.label), ["自动优选", "1080P", "720P", "360P"])
        XCTAssertEqual(options[1].streamURL, "https://cdn.example.com/video/high.m3u8")
    }
}
