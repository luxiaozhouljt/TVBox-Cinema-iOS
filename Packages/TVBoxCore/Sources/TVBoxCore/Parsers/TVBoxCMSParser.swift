import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

public struct CMSPageResult: Equatable, Sendable {
    public let categories: [CategoryItem]
    public let filtersByCategory: [String: [FilterGroup]]
    public let items: [VodItem]
    public let page: Int
    public let pageCount: Int

    public init(
        categories: [CategoryItem] = [],
        filtersByCategory: [String: [FilterGroup]] = [:],
        items: [VodItem] = [],
        page: Int = 1,
        pageCount: Int = 1
    ) {
        self.categories = categories
        self.filtersByCategory = filtersByCategory
        self.items = items
        self.page = max(1, page)
        self.pageCount = max(1, pageCount)
    }

    public var hasMorePages: Bool {
        page < pageCount
    }
}

public struct ParsedSubscriptionPayload: Equatable, Sendable {
    public let sites: [SiteConfig]
    public let lives: [LiveSourceDescriptor]
    public let ignoredUnsupportedCount: Int

    public init(sites: [SiteConfig], lives: [LiveSourceDescriptor], ignoredUnsupportedCount: Int) {
        self.sites = sites
        self.lives = lives
        self.ignoredUnsupportedCount = ignoredUnsupportedCount
    }
}

public enum TVBoxCMSParser {
    // MARK: - Subscription Config JSON Parser

    /// Strips `//` line comments and `/* ... */` block comments while preserving `http://` and `https://` inside JSON strings.
    public static func stripJSONComments(_ raw: String) -> String {
        let input = LivePlaylistParser.stripUTF8BOM(raw)
        let chars = Array(input)
        let n = chars.count
        var output: [Character] = []
        output.reserveCapacity(n)

        var i = 0
        var inString = false
        var isEscaped = false

        while i < n {
            let c = chars[i]
            if inString {
                output.append(c)
                if isEscaped {
                    isEscaped = false
                } else if c == "\\" {
                    isEscaped = true
                } else if c == "\"" {
                    inString = false
                }
                i += 1
                continue
            }

            if c == "\"" {
                inString = true
                output.append(c)
                i += 1
                continue
            }

            if c == "/" && i + 1 < n {
                let next = chars[i + 1]
                if next == "/" {
                    i += 2
                    while i < n && chars[i] != "\n" && chars[i] != "\r" {
                        i += 1
                    }
                    continue
                } else if next == "*" {
                    i += 2
                    while i + 1 < n && !(chars[i] == "*" && chars[i + 1] == "/") {
                        i += 1
                    }
                    i = min(n, i + 2)
                    continue
                }
            }

            output.append(c)
            i += 1
        }
        return String(output)
    }

    public static func parseSubscriptionJSON(_ raw: String) -> ParsedSubscriptionPayload {
        let cleaned = stripJSONComments(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = cleaned.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) as? [String: Any] else {
            return ParsedSubscriptionPayload(sites: [], lives: [], ignoredUnsupportedCount: 0)
        }

        var sites: [SiteConfig] = []
        var ignoredCount = 0
        var seenKeys = Set<String>()

        if let rawSites = root["sites"] as? [[String: Any]] {
            for dict in rawSites {
                let key = stringValue(dict["key"])
                let name = stringValue(dict["name"])
                let api = stringValue(dict["api"])
                let rawType = intValue(dict["type"], default: -1)
                let searchable = intValue(dict["searchable"], default: 1) != 0
                let ext = stringValue(dict["ext"]).nilIfEmpty

                let sourceType: SiteSourceType
                switch rawType {
                case 0: sourceType = .xmlCMS
                case 1: sourceType = .jsonCMS
                case 4: sourceType = .remoteAPI
                default: sourceType = .unsupported
                }

                // Only standard iOS-compatible CMS/Remote HTTP(S) endpoints are accepted; Android JAR spiders (type=3) are skipped.
                let isHTTPAPI = api.lowercased().hasPrefix("http://") || api.lowercased().hasPrefix("https://")
                guard sourceType != .unsupported, isHTTPAPI else {
                    ignoredCount += 1
                    continue
                }

                let finalKey = key.isEmpty ? "\(name)#\(api)" : key
                guard seenKeys.insert(finalKey).inserted else { continue }
                sites.append(
                    SiteConfig(
                        key: finalKey,
                        name: name.isEmpty ? finalKey : name,
                        type: sourceType,
                        api: api,
                        searchable: searchable,
                        ext: ext
                    )
                )
            }
        }

        var lives: [LiveSourceDescriptor] = []
        if let rawLives = root["lives"] as? [[String: Any]] {
            for liveDict in rawLives {
                let name = stringValue(liveDict["name"]).nilIfEmpty ?? "订阅直播"
                let epg = stringValue(liveDict["epg"]).nilIfEmpty
                if let url = stringValue(liveDict["url"]).nilIfEmpty,
                   (url.lowercased().hasPrefix("http://") || url.lowercased().hasPrefix("https://")) {
                    lives.append(LiveSourceDescriptor(name: name, url: url, epgURL: epg))
                } else if let channels = liveDict["channels"] as? [[String: Any]] {
                    for ch in channels {
                        if let urls = ch["urls"] as? [String] {
                            for rawURL in urls {
                                let normalized = rawURL.replacingOccurrences(of: "proxy://do=live&type=txt&ext=", with: "")
                                if normalized.lowercased().hasPrefix("http://") || normalized.lowercased().hasPrefix("https://") {
                                    lives.append(LiveSourceDescriptor(name: stringValue(ch["name"]).nilIfEmpty ?? name, url: normalized, epgURL: epg))
                                }
                            }
                        }
                    }
                }
            }
        }

        return ParsedSubscriptionPayload(
            sites: sites,
            lives: lives,
            ignoredUnsupportedCount: ignoredCount
        )
    }

    // MARK: - CMS Response Parser (Auto-detect JSON / XML)

    public static func parseCMSResponse(
        _ raw: String,
        siteKey: String,
        requestedCategoryId: String = ""
    ) -> CMSPageResult {
        let cleaned = LivePlaylistParser.stripUTF8BOM(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return CMSPageResult() }

        if cleaned.hasPrefix("<") {
            return parseXMLResponse(cleaned, siteKey: siteKey, requestedCategoryId: requestedCategoryId)
        }
        return parseJSONResponse(cleaned, siteKey: siteKey, requestedCategoryId: requestedCategoryId)
    }

    public static func parseJSONResponse(
        _ raw: String,
        siteKey: String,
        requestedCategoryId: String = ""
    ) -> CMSPageResult {
        let cleaned = stripJSONComments(raw)
        guard let data = cleaned.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) as? [String: Any] else {
            return CMSPageResult()
        }

        // Categories
        var categories: [CategoryItem] = []
        var seenCatIds = Set<String>()
        if let rawClasses = root["class"] as? [[String: Any]] {
            for cls in rawClasses {
                let id = stringValue(cls["type_id"])
                let name = stringValue(cls["type_name"])
                guard !id.isEmpty, seenCatIds.insert(id).inserted else { continue }
                categories.append(CategoryItem(id: id, name: name.isEmpty ? id : name))
            }
        }

        // Filters
        var filtersByCategory: [String: [FilterGroup]] = [:]
        if let rawFilters = root["filters"] as? [String: [[String: Any]]] {
            for (catId, groups) in rawFilters {
                var parsedGroups: [FilterGroup] = []
                for g in groups {
                    let key = stringValue(g["key"])
                    let name = stringValue(g["name"])
                    guard !key.isEmpty else { continue }
                    var options: [FilterValueOption] = []
                    if let vals = g["value"] as? [[String: Any]] {
                        for v in vals {
                            let label = stringValue(v["n"])
                            let value = stringValue(v["v"])
                            if !label.isEmpty {
                                options.append(FilterValueOption(label: label, value: value))
                            }
                        }
                    }
                    if !options.isEmpty {
                        parsedGroups.append(FilterGroup(key: key, name: name.isEmpty ? key : name, options: options))
                    }
                }
                if !parsedGroups.isEmpty {
                    filtersByCategory[catId] = parsedGroups
                }
            }
        }

        // VOD List (null-safe on every single field)
        var rawItems: [VodItem] = []
        if let list = root["list"] as? [[String: Any]] {
            for entry in list {
                let vodId = stringValue(entry["vod_id"])
                let title = stringValue(entry["vod_name"])
                if vodId.isEmpty && title.isEmpty { continue }

                let poster = stringValue(entry["vod_pic"])
                let remarks = stringValue(entry["vod_remarks"])
                let typeId = stringValue(entry["type_id"]).nilIfEmpty ?? requestedCategoryId
                let typeName = stringValue(entry["type_name"])
                let year = stringValue(entry["vod_year"])
                let area = stringValue(entry["vod_area"])
                let genre = stringValue(entry["vod_class"]).nilIfEmpty ?? typeName
                let actors = stringValue(entry["vod_actor"])
                let director = stringValue(entry["vod_director"])
                let synopsis = stripHTMLTags(stringValue(entry["vod_content"]).nilIfEmpty ?? stringValue(entry["vod_blurb"]))

                let playFrom = stringValue(entry["vod_play_from"])
                let playURL = stringValue(entry["vod_play_url"])
                let sources = parsePlaySources(playFrom: playFrom, playURL: playURL)

                rawItems.append(
                    VodItem(
                        vodId: vodId,
                        siteKey: siteKey,
                        title: title,
                        posterURL: poster,
                        remarks: remarks,
                        qualityBadge: inferTruthfulBadge(from: remarks),
                        categoryId: typeId,
                        categoryName: typeName,
                        year: year,
                        area: area,
                        genre: genre,
                        actors: actors,
                        director: director,
                        synopsis: synopsis,
                        playSources: sources,
                        isBuiltin: false
                    )
                )
            }
        }

        let deduped = DeduplicationEngine.deduplicate(rawItems)
        let page = intValue(root["page"], default: 1)
        let pageCount = intValue(root["pagecount"], default: 1)

        return CMSPageResult(
            categories: categories,
            filtersByCategory: filtersByCategory,
            items: deduped,
            page: page,
            pageCount: pageCount
        )
    }

    // MARK: - CMS XML Response Parser (type=0)

    public static func parseXMLResponse(
        _ raw: String,
        siteKey: String,
        requestedCategoryId: String = ""
    ) -> CMSPageResult {
        guard let data = raw.data(using: .utf8) else { return CMSPageResult() }
        let delegate = CMSXMLParserDelegate(siteKey: siteKey, requestedCategoryId: requestedCategoryId)
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        _ = parser.parse()
        return delegate.buildResult()
    }

    // MARK: - Play Sources Parser (`vod_play_from` + `vod_play_url`)

    public static func parsePlaySources(playFrom: String, playURL: String) -> [PlaySource] {
        let trimmedURL = playURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedURL.isEmpty else { return [] }

        let fromParts = playFrom
            .components(separatedBy: "$$$")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let urlGroups = trimmedURL
            .components(separatedBy: "$$$")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }

        var sources: [PlaySource] = []
        for (groupIdx, groupString) in urlGroups.enumerated() {
            guard !groupString.isEmpty else { continue }
            let sourceName: String
            if groupIdx < fromParts.count && !fromParts[groupIdx].isEmpty {
                sourceName = fromParts[groupIdx]
            } else {
                sourceName = "线路\(groupIdx + 1)"
            }

            let rawEpisodes = groupString.components(separatedBy: "#")
            var episodes: [PlayEpisode] = []
            for rawEp in rawEpisodes {
                let piece = rawEp.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !piece.isEmpty else { continue }

                let epName: String
                let epURL: String
                if let dollarIdx = piece.firstIndex(of: "$") {
                    epName = String(piece[..<dollarIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
                    epURL = String(piece[piece.index(after: dollarIdx)...]).trimmingCharacters(in: .whitespacesAndNewlines)
                } else {
                    epName = "第\(episodes.count + 1)集"
                    epURL = piece
                }

                guard !epURL.isEmpty else { continue }
                episodes.append(
                    PlayEpisode(
                        id: "\(groupIdx)#\(episodes.count)#\(epName)#\(epURL)",
                        name: epName.isEmpty ? "第\(episodes.count + 1)集" : epName,
                        url: epURL,
                        index: episodes.count
                    )
                )
            }

            if !episodes.isEmpty {
                sources.append(
                    PlaySource(
                        id: "\(groupIdx)#\(sourceName)",
                        name: sourceName,
                        episodes: episodes
                    )
                )
            }
        }
        return sources
    }

    // MARK: - Helpers

    public static func stripHTMLTags(_ input: String) -> String {
        guard !input.isEmpty else { return "" }
        let noTags = input.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        return noTags
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func inferTruthfulBadge(from remarks: String) -> String {
        let trimmed = remarks.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        return trimmed
    }

    static func stringValue(_ value: Any?) -> String {
        if value == nil || value is NSNull { return "" }
        if let s = value as? String { return s.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let n = value as? NSNumber { return n.stringValue }
        return ""
    }

    static func intValue(_ value: Any?, default fallback: Int) -> Int {
        if let i = value as? Int { return i }
        if let n = value as? NSNumber { return n.intValue }
        if let s = value as? String, let parsed = Int(s.trimmingCharacters(in: .whitespacesAndNewlines)) {
            return parsed
        }
        return fallback
    }
}

// MARK: - Internal XML Delegate

private final class CMSXMLParserDelegate: NSObject, XMLParserDelegate {
    private let siteKey: String
    private let requestedCategoryId: String

    private var categories: [CategoryItem] = []
    private var seenCatIds = Set<String>()
    private var items: [VodItem] = []
    private var page: Int = 1
    private var pageCount: Int = 1

    private var currentElement = ""
    private var currentText = ""
    private var currentCategoryId = ""
    private var currentDDFlag = ""

    private var inVideo = false
    private var vodId = ""
    private var vodName = ""
    private var vodPic = ""
    private var vodRemarks = ""
    private var vodTypeId = ""
    private var vodTypeName = ""
    private var vodYear = ""
    private var vodArea = ""
    private var vodActors = ""
    private var vodDirector = ""
    private var vodDesc = ""
    private var ddFlags: [String] = []
    private var ddURLs: [String] = []

    init(siteKey: String, requestedCategoryId: String) {
        self.siteKey = siteKey
        self.requestedCategoryId = requestedCategoryId
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        currentElement = elementName.lowercased()
        currentText = ""

        switch currentElement {
        case "list":
            if let p = attributeDict["page"], let val = Int(p) { page = val }
            if let pc = attributeDict["pagecount"], let val = Int(pc) { pageCount = val }
        case "ty":
            currentCategoryId = attributeDict["id"] ?? ""
        case "video":
            inVideo = true
            vodId = ""
            vodName = ""
            vodPic = ""
            vodRemarks = ""
            vodTypeId = ""
            vodTypeName = ""
            vodYear = ""
            vodArea = ""
            vodActors = ""
            vodDirector = ""
            vodDesc = ""
            ddFlags = []
            ddURLs = []
        case "dd":
            currentDDFlag = attributeDict["flag"] ?? ""
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        currentText += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        if let str = String(data: CDATABlock, encoding: .utf8) {
            currentText += str
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let tag = elementName.lowercased()
        let text = currentText.trimmingCharacters(in: .whitespacesAndNewlines)

        if tag == "ty" {
            if !currentCategoryId.isEmpty && seenCatIds.insert(currentCategoryId).inserted {
                categories.append(CategoryItem(id: currentCategoryId, name: text.isEmpty ? currentCategoryId : text))
            }
            currentCategoryId = ""
        } else if inVideo {
            switch tag {
            case "id": vodId = text
            case "name": vodName = text
            case "pic": vodPic = text
            case "note": vodRemarks = text
            case "tid": vodTypeId = text
            case "type": vodTypeName = text
            case "year": vodYear = text
            case "area": vodArea = text
            case "actor": vodActors = text
            case "director": vodDirector = text
            case "des": vodDesc = TVBoxCMSParser.stripHTMLTags(text)
            case "dd":
                if !text.isEmpty {
                    ddFlags.append(currentDDFlag.isEmpty ? "线路\(ddFlags.count + 1)" : currentDDFlag)
                    ddURLs.append(text)
                }
                currentDDFlag = ""
            case "video":
                let playFrom = ddFlags.joined(separator: "$$$")
                let playURL = ddURLs.joined(separator: "$$$")
                let sources = TVBoxCMSParser.parsePlaySources(playFrom: playFrom, playURL: playURL)
                if !vodId.isEmpty || !vodName.isEmpty {
                    items.append(
                        VodItem(
                            vodId: vodId,
                            siteKey: siteKey,
                            title: vodName,
                            posterURL: vodPic,
                            remarks: vodRemarks,
                            qualityBadge: vodRemarks,
                            categoryId: vodTypeId.isEmpty ? requestedCategoryId : vodTypeId,
                            categoryName: vodTypeName,
                            year: vodYear,
                            area: vodArea,
                            genre: vodTypeName,
                            actors: vodActors,
                            director: vodDirector,
                            synopsis: vodDesc,
                            playSources: sources,
                            isBuiltin: false
                        )
                    )
                }
                inVideo = false
            default:
                break
            }
        }
        currentText = ""
    }

    func buildResult() -> CMSPageResult {
        CMSPageResult(
            categories: categories,
            filtersByCategory: [:],
            items: DeduplicationEngine.deduplicate(items),
            page: page,
            pageCount: pageCount
        )
    }
}
