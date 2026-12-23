import Foundation
import TVBoxCore

enum NetworkClientError: LocalizedError {
    case invalidURL
    case httpStatus(Int)
    case emptyBody

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "无效的请求地址"
        case .httpStatus(let code): return "服务器返回异常状态码（HTTP \(code)）"
        case .emptyBody: return "服务器未返回有效数据"
        }
    }
}

final class NetworkClient: @unchecked Sendable {
    static let shared = NetworkClient()

    private let session: URLSession
    private let defaultUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148"

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpAdditionalHeaders = [
            "Accept": "*/*",
            "User-Agent": defaultUserAgent
        ]
        self.session = URLSession(configuration: config)
    }

    func fetchText(urlString: String, headers: [String: String] = [:]) async throws -> String {
        guard let url = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw NetworkClientError.invalidURL
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue(defaultUserAgent, forHTTPHeaderField: "User-Agent")
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }

        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw NetworkClientError.httpStatus(http.statusCode)
        }
        guard !data.isEmpty else {
            throw NetworkClientError.emptyBody
        }

        if let utf8 = String(data: data, encoding: .utf8) {
            return utf8
        }
        // Fallback for GBK/GB18030 external TVBox sources
        let gb18030 = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        if let gbString = String(data: data, encoding: String.Encoding(rawValue: gb18030)) {
            return gbString
        }
        return String(decoding: data, as: UTF8.self)
    }

    func fetchHLSQualities(urlString: String, headers: StreamRequestHeaders = .init()) async -> [StreamQualityOption] {
        guard urlString.lowercased().contains(".m3u8"),
              let url = URL(string: urlString) else {
            return [.auto]
        }
        do {
            let text = try await fetchText(urlString: urlString, headers: headers.mergedDictionary)
            let parsed = HLSManifestParser.parseMasterPlaylist(text, baseURL: url)
            return parsed.isEmpty ? [.auto] : parsed
        } catch {
            return [.auto]
        }
    }
}
