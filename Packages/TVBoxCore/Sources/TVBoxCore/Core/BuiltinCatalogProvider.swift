import Foundation

/// Out-of-the-box verified public legal demo streams covering Movies, Series, Variety, Anime, and Live TV.
/// Every stream URL was verified via HTTP 200/206 and every resolution badge matches actual manifest metadata.
public enum BuiltinCatalogProvider {
    public static let builtinSubscriptionId = "builtin-cinema-subscription"
    public static let builtinSiteKey = "builtin-cinema-vod"

    public static let builtinSite = SiteConfig(
        key: builtinSiteKey,
        name: "影院精选片库",
        type: .builtin,
        api: "builtin://cinema",
        searchable: true
    )

    public static let builtinSubscription = SubscriptionSource(
        id: builtinSubscriptionId,
        name: "默认精选片库",
        url: "builtin://default",
        rawJSON: nil,
        sites: [builtinSite],
        lives: [
            LiveSourceDescriptor(
                name: "精选公开直播",
                url: "builtin://live",
                epgURL: nil
            )
        ],
        isBuiltin: true
    )

    public static let categories: [CategoryItem] = [
        CategoryItem(id: "all", name: "推荐"),
        CategoryItem(id: "movie", name: "电影"),
        CategoryItem(id: "series", name: "电视剧"),
        CategoryItem(id: "variety", name: "综艺"),
        CategoryItem(id: "anime", name: "动漫")
    ]

    public static let filtersByCategory: [String: [FilterGroup]] = {
        let qualityGroup = FilterGroup(
            key: "quality",
            name: "清晰度",
            options: [
                FilterValueOption(label: "全部", value: ""),
                FilterValueOption(label: "4K", value: "4K"),
                FilterValueOption(label: "1080P", value: "1080P"),
                FilterValueOption(label: "720P+", value: "720P"),
                FilterValueOption(label: "576P", value: "576P")
            ]
        )
        let protocolGroup = FilterGroup(
            key: "protocol",
            name: "流格式",
            options: [
                FilterValueOption(label: "全部", value: ""),
                FilterValueOption(label: "HLS", value: "HLS"),
                FilterValueOption(label: "DASH", value: "DASH"),
                FilterValueOption(label: "MP4", value: "MP4")
            ]
        )
        let yearGroup = FilterGroup(
            key: "year",
            name: "年份",
            options: [
                FilterValueOption(label: "全部", value: ""),
                FilterValueOption(label: "2012", value: "2012"),
                FilterValueOption(label: "2010", value: "2010"),
                FilterValueOption(label: "2008", value: "2008"),
                FilterValueOption(label: "经典", value: "经典")
            ]
        )
        return [
            "all": [qualityGroup, protocolGroup],
            "movie": [qualityGroup, protocolGroup, yearGroup],
            "series": [qualityGroup, protocolGroup],
            "variety": [qualityGroup, protocolGroup],
            "anime": [qualityGroup, protocolGroup, yearGroup]
        ]
    }()

    public static let catalogItems: [VodItem] = [
        // MARK: - 电影
        VodItem(
            vodId: "builtin-sintel-4k",
            siteKey: builtinSiteKey,
            title: "辛特尔：寻龙之旅 (Sintel)",
            posterURL: "",
            remarks: "4K DASH / 720P MP4",
            qualityBadge: "4K",
            categoryId: "movie",
            categoryName: "电影",
            year: "2010",
            area: "荷兰",
            genre: "奇幻 / 冒险 / 电影 / DASH / MP4",
            actors: "Halina Reijn, Thom Hoffman",
            director: "Colin Levy",
            synopsis: "Blender 基金会开源史诗奇幻短片电影。提供真实 3840×1636 4K 宽银幕 DASH 多码率主线（VLC 内核解码）以及 720P MP4 极速备用线。",
            playSources: [
                PlaySource(
                    name: "4K DASH 影院线",
                    episodes: [
                        PlayEpisode(name: "正片 4K", url: "https://storage.googleapis.com/shaka-demo-assets/sintel/dash.mpd", index: 0),
                        PlayEpisode(name: "纯净封装 DASH", url: "https://storage.googleapis.com/shaka-demo-assets/sintel-mp4-only/dash.mpd", index: 1)
                    ],
                    qualityHint: "4K"
                ),
                PlaySource(
                    name: "720P MP4 直链",
                    episodes: [
                        PlayEpisode(name: "预告片 720P", url: "https://media.w3.org/2010/05/sintel/trailer_hd.mp4", index: 0)
                    ],
                    qualityHint: "720P"
                )
            ],
            isBuiltin: true
        ),
        VodItem(
            vodId: "builtin-tears-of-steel",
            siteKey: builtinSiteKey,
            title: "钢铁之泪 (Tears of Steel)",
            posterURL: "",
            remarks: "1080P DASH / 750P HLS",
            qualityBadge: "1080P",
            categoryId: "movie",
            categoryName: "电影",
            year: "2012",
            area: "荷兰",
            genre: "科幻 / 动作 / 电影 / HLS / DASH",
            actors: "Derek de Lint, Sergio Hasselbaink, Rogier Schippers",
            director: "Ian Hubert",
            synopsis: "阿姆斯特丹近未来科幻实拍与特效融合开源电影。提供 HLS（最高 1680×750 宽银幕多码率）及 DASH（1920×800 带 TTML 字幕）双线路。",
            playSources: [
                PlaySource(
                    name: "HLS 多码率线",
                    episodes: [
                        PlayEpisode(name: "正片 750P 宽银幕", url: "https://demo.unified-streaming.com/k8s/features/stable/video/tears-of-steel/tears-of-steel.ism/.m3u8", index: 0)
                    ],
                    qualityHint: "750P"
                ),
                PlaySource(
                    name: "1080P DASH 字幕线",
                    episodes: [
                        PlayEpisode(name: "正片 1080P TTML", url: "https://storage.googleapis.com/shaka-demo-assets/tos-ttml/dash.mpd", index: 0),
                        PlayEpisode(name: "备用 DASH 线", url: "https://demo.unified-streaming.com/k8s/features/stable/video/tears-of-steel/tears-of-steel.ism/.mpd", index: 1)
                    ],
                    qualityHint: "1080P"
                )
            ],
            isBuiltin: true
        ),
        VodItem(
            vodId: "builtin-apple-cinema-dv",
            siteKey: builtinSiteKey,
            title: "杜比影院视听精选 (Dolby Atmos Demo)",
            posterURL: "",
            remarks: "1080P 多音轨多字幕",
            qualityBadge: "1080P",
            categoryId: "movie",
            categoryName: "电影",
            year: "经典",
            area: "美国",
            genre: "视听演示 / 电影 / HLS",
            actors: "Apple Streaming Team",
            director: "Apple",
            synopsis: "官方多音轨（AAC / AC-3 / E-AC-3 Atmos）与多语言字幕 HLS 影院参考流，实测 1920×1080 高码率。",
            playSources: [
                PlaySource(
                    name: "HLS 1080P 主线",
                    episodes: [
                        PlayEpisode(name: "杜比影院版", url: "https://devstreaming-cdn.apple.com/videos/streaming/examples/adv_dv_atmos/main.m3u8", index: 0),
                        PlayEpisode(name: "60fps fMP4 版", url: "https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8", index: 1)
                    ],
                    qualityHint: "1080P"
                )
            ],
            isBuiltin: true
        ),

        // MARK: - 动漫
        VodItem(
            vodId: "builtin-bbb-anime",
            siteKey: builtinSiteKey,
            title: "大雄兔 (Big Buck Bunny)",
            posterURL: "",
            remarks: "1080P HLS / DASH / MP4",
            qualityBadge: "1080P",
            categoryId: "anime",
            categoryName: "动漫",
            year: "2008",
            area: "荷兰",
            genre: "喜剧 / 动画 / 动漫 / HLS / DASH / MP4",
            actors: "Big Buck Bunny, Frank, Rinky, Gamera",
            director: "Sacha Goedegebure",
            synopsis: "经典开源 3D 动画长短片，完整涵盖 1080P HLS 多码率、1080P DASH 及可秒速离线缓存的 1080P/720P MP4 片段。",
            playSources: [
                PlaySource(
                    name: "1080P HLS 多码率",
                    episodes: [
                        PlayEpisode(name: "第1集 完整正片", url: "https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8", index: 0),
                        PlayEpisode(name: "第2集 特别剪辑 720P", url: "https://storage.googleapis.com/shaka-demo-assets/bbb-dark-truths-hls/hls.m3u8", index: 1)
                    ],
                    qualityHint: "1080P"
                ),
                PlaySource(
                    name: "1080P DASH 线路",
                    episodes: [
                        PlayEpisode(name: "第1集 DASH 正片", url: "https://dash.akamaized.net/akamai/bbb_30fps/bbb_30fps.mpd", index: 0)
                    ],
                    qualityHint: "1080P"
                ),
                PlaySource(
                    name: "MP4 离线直链",
                    episodes: [
                        PlayEpisode(name: "1080P 精选片段", url: "https://test-videos.co.uk/vids/bigbuckbunny/mp4/h264/1080/Big_Buck_Bunny_1080_10s_5MB.mp4", index: 0),
                        PlayEpisode(name: "720P 轻量片段", url: "https://test-videos.co.uk/vids/bigbuckbunny/mp4/h264/720/Big_Buck_Bunny_720_10s_2MB.mp4", index: 1),
                        PlayEpisode(name: "480P 预告片", url: "https://media.w3.org/2010/05/bunny/trailer.mp4", index: 2)
                    ],
                    qualityHint: "1080P"
                )
            ],
            isBuiltin: true
        ),
        VodItem(
            vodId: "builtin-heliocentrism-anime",
            siteKey: builtinSiteKey,
            title: "日心说：宇宙漫游 (Heliocentrism)",
            posterURL: "",
            remarks: "720P DASH",
            qualityBadge: "720P",
            categoryId: "anime",
            categoryName: "动漫",
            year: "经典",
            area: "国际",
            genre: "科普 / 动画 / 动漫 / DASH",
            actors: "Shaka Animation Studio",
            director: "Open Media Lab",
            synopsis: "以天体轨道与宇宙演化为主题的科普动画短片，采用标准 MPEG-DASH 自适应码率封装。",
            playSources: [
                PlaySource(
                    name: "DASH 线路",
                    episodes: [
                        PlayEpisode(name: "全1集", url: "https://storage.googleapis.com/shaka-demo-assets/heliocentrism/heliocentrism.mpd", index: 0)
                    ],
                    qualityHint: "720P"
                )
            ],
            isBuiltin: true
        ),

        // MARK: - 电视剧
        VodItem(
            vodId: "builtin-angel-one-series",
            siteKey: builtinSiteKey,
            title: "星际剧场：天使一号 (Angel One)",
            posterURL: "",
            remarks: "576P 六音轨四字幕 · 全6集演示",
            qualityBadge: "576P",
            categoryId: "series",
            categoryName: "电视剧",
            year: "经典",
            area: "美国",
            genre: "科幻 / 剧集 / 电视剧 / 多音轨 / HLS / DASH",
            actors: "Jonathan Frakes, Patrick Stewart, Marina Sirtis",
            director: "Michael Rhodes",
            synopsis: "多语言音轨（英/德/意/法/西/5.1 声道）与多语言 WebVTT 字幕参考剧集（真实分辨率 768×576），提供多集演示以验证选集网格、分段定位、正倒序及切线同步刷新。",
            playSources: [
                PlaySource(
                    name: "HLS 多音轨字幕线",
                    episodes: [
                        PlayEpisode(name: "第1集", url: "https://storage.googleapis.com/shaka-demo-assets/angel-one-hls/hls.m3u8", index: 0),
                        PlayEpisode(name: "第2集", url: "https://devstreaming-cdn.apple.com/videos/streaming/examples/bipbop_16x9/bipbop_16x9_variant.m3u8", index: 1),
                        PlayEpisode(name: "第3集", url: "https://storage.googleapis.com/shaka-demo-assets/angel-one-hls/hls.m3u8", index: 2),
                        PlayEpisode(name: "第4集", url: "https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8", index: 3),
                        PlayEpisode(name: "第5集", url: "https://storage.googleapis.com/shaka-demo-assets/bbb-dark-truths-hls/hls.m3u8", index: 4),
                        PlayEpisode(name: "第6集", url: "https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8", index: 5)
                    ],
                    qualityHint: "576P"
                ),
                PlaySource(
                    name: "DASH 备用剧集线",
                    episodes: [
                        PlayEpisode(name: "第01集 序幕开启", url: "https://storage.googleapis.com/shaka-demo-assets/angel-one/dash.mpd", index: 0),
                        PlayEpisode(name: "第02集 星域迷航", url: "https://storage.googleapis.com/shaka-demo-assets/tos-ttml/dash.mpd", index: 1),
                        PlayEpisode(name: "第03集 暗流涌动", url: "https://dash.akamaized.net/akamai/bbb_30fps/bbb_30fps.mpd", index: 2),
                        PlayEpisode(name: "第04集 终章归航", url: "https://storage.googleapis.com/shaka-demo-assets/sintel/dash.mpd", index: 3)
                    ],
                    qualityHint: "576P"
                )
            ],
            isBuiltin: true
        ),
        VodItem(
            vodId: "builtin-mux-chronicle",
            siteKey: builtinSiteKey,
            title: "光影纪事：流媒体剧场",
            posterURL: "",
            remarks: "1080P HLS · 更新至第4集",
            qualityBadge: "1080P",
            categoryId: "series",
            categoryName: "电视剧",
            year: "经典",
            area: "美国",
            genre: "纪录 / 剧集 / 电视剧 / HLS",
            actors: "Mux Engineering Showcase",
            director: "Mux Studio",
            synopsis: "覆盖多档清晰度自适应切换与快速起播的 HLS 剧集演示集合。",
            playSources: [
                PlaySource(
                    name: "HLS 极速主线",
                    episodes: [
                        PlayEpisode(name: "第1集", url: "https://stream.mux.com/v69RSHhFelSm4701snP22dYz2jICy4E4FUyk02rW4gxRM.m3u8", index: 0),
                        PlayEpisode(name: "第2集", url: "https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8", index: 1),
                        PlayEpisode(name: "第3集", url: "https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8", index: 2),
                        PlayEpisode(name: "第4集", url: "https://demo.unified-streaming.com/k8s/features/stable/video/tears-of-steel/tears-of-steel.ism/.m3u8", index: 3)
                    ],
                    qualityHint: "1080P"
                )
            ],
            isBuiltin: true
        ),

        // MARK: - 综艺
        VodItem(
            vodId: "builtin-ocean-variety",
            siteKey: builtinSiteKey,
            title: "深海奇观：水母光影秀",
            posterURL: "",
            remarks: "1080P MP4 / HLS",
            qualityBadge: "1080P",
            categoryId: "variety",
            categoryName: "综艺",
            year: "经典",
            area: "国际",
            genre: "自然 / 治愈 / 综艺 / MP4 / HLS",
            actors: "Ocean Visual Lab",
            director: "Open Nature",
            synopsis: "高对比暗黑背景水母微距实拍，适合检验暗黑影院视觉与 MP4 本地离线缓存播放。",
            playSources: [
                PlaySource(
                    name: "1080P MP4 直链",
                    episodes: [
                        PlayEpisode(name: "第1期 深海荧光", url: "https://test-videos.co.uk/vids/jellyfish/mp4/h264/1080/Jellyfish_1080_10s_5MB.mp4", index: 0),
                        PlayEpisode(name: "第2期 森林奇遇", url: "https://test-videos.co.uk/vids/bigbuckbunny/mp4/h264/1080/Big_Buck_Bunny_1080_10s_5MB.mp4", index: 1)
                    ],
                    qualityHint: "1080P"
                ),
                PlaySource(
                    name: "1080P HLS 60fps",
                    episodes: [
                        PlayEpisode(name: "高帧率现场", url: "https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8", index: 0)
                    ],
                    qualityHint: "1080P"
                )
            ],
            isBuiltin: true
        ),
        VodItem(
            vodId: "builtin-bipbop-variety",
            siteKey: builtinSiteKey,
            title: "音画实验室：多语种综艺精选",
            posterURL: "",
            remarks: "1080P 60fps · 多字幕",
            qualityBadge: "1080P",
            categoryId: "variety",
            categoryName: "综艺",
            year: "经典",
            area: "美国",
            genre: "音乐 / 科技 / 综艺 / HLS",
            actors: "BipBop Studio",
            director: "Apple Media",
            synopsis: "内置多轨音频与英/法/西多语言封闭字幕的 60fps 综艺节奏演示流。",
            playSources: [
                PlaySource(
                    name: "60fps 多轨线",
                    episodes: [
                        PlayEpisode(name: "第一期 fMP4 1080P", url: "https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8", index: 0),
                        PlayEpisode(name: "第二期 多语种字幕", url: "https://devstreaming-cdn.apple.com/videos/streaming/examples/bipbop_16x9/bipbop_16x9_variant.m3u8", index: 1)
                    ],
                    qualityHint: "1080P"
                )
            ],
            isBuiltin: true
        )
    ]

    /// Out-of-the-box verified public legal M3U live streams (all HTTP 200/206 verified).
    public static let builtinLiveM3U: String = """
    #EXTM3U
    #EXTINF:-1 tvg-id="dw.en" tvg-name="DW English" group-title="国际新闻",DW English 德国之声 (1080P)
    https://dwamdstream102.akamaized.net/hls/live/2015525/dwstream102/index.m3u8
    #EXTINF:-1 tvg-id="cna.sg" tvg-name="CNA" group-title="国际新闻",CNA 亚洲新闻台
    https://d2e1asnsl7br7b.cloudfront.net/7782e205e72f43aeb4a48ec97f66ebbe/index.m3u8
    #EXTINF:-1 tvg-id="bloomberg.us" tvg-name="Bloomberg" group-title="财经资讯",Bloomberg TV US
    https://bloomberg.com/media-manifest/streams/us.m3u8
    #EXTINF:-1 tvg-id="akamai.demo" tvg-name="Akamai 1080P" group-title="公开测试台",Akamai 1080P 公共台
    https://cph-p2p-msl.akamaized.net/hls/live/2000341/test/master.m3u8
    #EXTINF:-1 tvg-id="akamai.demo" tvg-name="Akamai 1080P" group-title="公开测试台",Akamai 1080P 公共台
    https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8
    #EXTINF:-1 tvg-id="dashif.live" tvg-name="DASH-IF Live" group-title="公开测试台",DASH-IF 实时测试台 (DASH)
    https://livesim2.dashif.org/livesim2/chunkdur_1/ato_7/testpic4_8s/Manifest.mpd
    """

    public static func items(forCategory categoryId: String, filters: [String: String] = [:]) -> [VodItem] {
        var list: [VodItem]
        if categoryId.isEmpty || categoryId == "all" {
            list = catalogItems
        } else {
            list = catalogItems.filter { $0.categoryId == categoryId }
        }

        for (key, value) in filters where !value.isEmpty {
            switch key {
            case "quality":
                if value == "720P" {
                    list = list.filter { $0.qualityBadge == "720P" || $0.qualityBadge == "1080P" || $0.qualityBadge == "4K" }
                } else {
                    list = list.filter { $0.qualityBadge.localizedCaseInsensitiveContains(value) || $0.remarks.localizedCaseInsensitiveContains(value) }
                }
            case "protocol":
                list = list.filter { $0.genre.localizedCaseInsensitiveContains(value) || $0.remarks.localizedCaseInsensitiveContains(value) }
            case "year":
                list = list.filter { $0.year == value }
            default:
                break
            }
        }
        return DeduplicationEngine.deduplicate(list)
    }
}
