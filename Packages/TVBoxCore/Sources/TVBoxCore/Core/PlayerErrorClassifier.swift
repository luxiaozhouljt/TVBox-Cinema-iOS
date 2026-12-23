import Foundation

public enum PlaybackFailureReason: Equatable, Sendable {
    case emptyURL
    case invalidURL(String)
    case parseFailed(String)
    case networkTimeout
    case networkHTTPStatus(Int)
    case networkUnreachable(String)
    case unsupportedFormat(String)
    case hardwareDecoderFailed(String)
    case decoderRuntimeError(String)
}

public enum RecoveryAction: Equatable, Sendable {
    /// Retry with software decoding on VLC engine (or switch from AVPlayer to VLC software decode).
    case retryWithSoftwareDecode(engine: PlayerEngineKind)
    /// Surface structured error UI to the user.
    case presentError(PlaybackErrorInfo)
}

public enum PlayerEngineRouter {
    /// Selects initial playback engine based on user preference and stream format.
    /// AVPlayer is preferred for HLS/MP4 (native VideoToolbox, PiP, AirPlay);
    /// VLCKit is automatically selected for MPEG-DASH (.mpd), RTMP, RTSP, FLV, MKV, etc.
    public static func selectInitialEngine(
        for urlString: String,
        preference: PlayerEnginePreference
    ) -> PlayerEngineKind {
        switch preference {
        case .avPlayer:
            return .avPlayer
        case .vlcKit:
            return .vlcKit
        case .auto:
            let lower = urlString.lowercased()
            let vlcPreferredIndicators = [
                ".mpd",
                "manifest.mpd",
                "dash",
                ".flv",
                ".mkv",
                ".avi",
                ".wmv",
                ".rmvb",
                "rtmp://",
                "rtsp://",
                "rtp://",
                "udp://",
                "mms://"
            ]
            if vlcPreferredIndicators.contains(where: { lower.contains($0) }) {
                return .vlcKit
            }
            return .avPlayer
        }
    }

    /// Classifies playback failure strictly into Network/Parse vs Decoder/Engine.
    public static func classify(_ reason: PlaybackFailureReason) -> PlaybackErrorInfo {
        switch reason {
        case .emptyURL:
            return PlaybackErrorInfo(
                category: .networkOrParse,
                title: "播放地址为空",
                detail: "当前线路未返回有效播放地址，请重试或切换其他线路。"
            )
        case .invalidURL(let url):
            return PlaybackErrorInfo(
                category: .networkOrParse,
                title: "播放地址格式无效",
                detail: url.isEmpty ? "地址无法解析，请切换线路。" : "无法识别的地址格式，请重试或切换线路。"
            )
        case .parseFailed(let message):
            return PlaybackErrorInfo(
                category: .networkOrParse,
                title: "片源解析失败",
                detail: message.isEmpty ? "解析播放地址失败，请重试或切换线路。" : message
            )
        case .networkTimeout:
            return PlaybackErrorInfo(
                category: .networkOrParse,
                title: "网络连接超时",
                detail: "请求视频流响应超时，请检查网络或切换线路。"
            )
        case .networkHTTPStatus(let code):
            return PlaybackErrorInfo(
                category: .networkOrParse,
                title: "片源服务器异常（HTTP \(code)）",
                detail: "当前线路暂时不可访问，建议点击重试或切换线路。"
            )
        case .networkUnreachable(let message):
            return PlaybackErrorInfo(
                category: .networkOrParse,
                title: "网络加载失败",
                detail: message.isEmpty ? "无法连接视频服务器，请检查网络后重试或切换线路。" : message
            )
        case .unsupportedFormat(let message):
            return PlaybackErrorInfo(
                category: .decoderOrEngine,
                title: "当前内核不支持该视频格式",
                detail: message.isEmpty ? "建议切换播放内核继续观看。" : message
            )
        case .hardwareDecoderFailed(let message):
            return PlaybackErrorInfo(
                category: .decoderOrEngine,
                title: "视频解码异常",
                detail: message.isEmpty ? "硬解与软解回退均未成功，可尝试切换内核或切换线路。" : message
            )
        case .decoderRuntimeError(let message):
            return PlaybackErrorInfo(
                category: .decoderOrEngine,
                title: "播放器内核解码失败",
                detail: message.isEmpty ? "解码器遇到异常，可重试、切换内核或切换线路。" : message
            )
        }
    }

    /// Decides whether to automatically fall back from VideoToolbox hardware decoding to software decoding,
    /// or immediately surface an error to the user.
    public static func decideRecovery(
        reason: PlaybackFailureReason,
        currentEngine: PlayerEngineKind,
        currentDecodeMode: DecodeMode,
        hasAttemptedSoftwareFallback: Bool
    ) -> RecoveryAction {
        let classified = classify(reason)
        // Network / parse / empty URL errors NEVER waste time switching to software decoding
        guard classified.category == .decoderOrEngine else {
            return .presentError(classified)
        }

        // First decoder failure under hardware decoding automatically falls back to VLC software decoding
        if currentDecodeMode == .hardware && !hasAttemptedSoftwareFallback {
            return .retryWithSoftwareDecode(engine: .vlcKit)
        }

        return .presentError(classified)
    }

    /// Maps an NSError from AVPlayer / URLSession into a precise `PlaybackFailureReason`.
    public static func classifySystemError(_ error: Error, activeEngine: PlayerEngineKind) -> PlaybackFailureReason {
        let nsError = error as NSError
        let domain = nsError.domain
        let code = nsError.code

        if domain == NSURLErrorDomain {
            if code == NSURLErrorTimedOut {
                return .networkTimeout
            }
            return .networkUnreachable(nsError.localizedDescription)
        }

        if domain == "AVFoundationErrorDomain" {
            // Network-like AVFoundation codes vs decode/format codes
            switch code {
            case -11800, -11828, -11829, -11838, -11839, -11848, -11850:
                return .unsupportedFormat(nsError.localizedDescription)
            case -11819, -11847:
                return .hardwareDecoderFailed(nsError.localizedDescription)
            default:
                if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? NSError {
                    if underlying.domain == NSURLErrorDomain {
                        return underlying.code == NSURLErrorTimedOut
                            ? .networkTimeout
                            : .networkUnreachable(underlying.localizedDescription)
                    }
                    // CoreMedia HTTP errors (-12938 = 404, -12660 = 403, -12661 = 401, -12666 = 503)
                    if underlying.domain == "CoreMediaErrorDomain" {
                        if underlying.code == -12938 { return .networkHTTPStatus(404) }
                        if underlying.code == -12660 { return .networkHTTPStatus(403) }
                        if underlying.code == -12661 { return .networkHTTPStatus(401) }
                        if underlying.code == -12666 { return .networkHTTPStatus(503) }
                        if underlying.code == -12889 || underlying.code == -12939 {
                            return .networkUnreachable(underlying.localizedDescription)
                        }
                    }
                }
                return activeEngine == .avPlayer
                    ? .decoderRuntimeError(nsError.localizedDescription)
                    : .hardwareDecoderFailed(nsError.localizedDescription)
            }
        }

        return .decoderRuntimeError(nsError.localizedDescription)
    }
}
