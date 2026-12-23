import Foundation

/// Strictly two non-stretching aspect ratio modes per specification.
/// Non-proportional stretching is explicitly disallowed.
public enum AspectRatioMode: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case fit = "fit"
    case fill = "fill"

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .fit: return "正常适配"
        case .fill: return "铺满全屏"
        }
    }

    public var subtitle: String {
        switch self {
        case .fit: return "保持原比例完整显示"
        case .fill: return "等比铺满裁剪无拉伸"
        }
    }

    public var next: AspectRatioMode {
        self == .fit ? .fill : .fit
    }
}

public enum PlayerEnginePreference: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case auto = "auto"
    case avPlayer = "avPlayer"
    case vlcKit = "vlcKit"

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .auto: return "智能选择"
        case .avPlayer: return "系统 AVPlayer"
        case .vlcKit: return "全能 VLC 内核"
        }
    }
}

public enum PlayerEngineKind: String, Codable, Hashable, Sendable {
    case avPlayer = "AVPlayer"
    case vlcKit = "VLC"

    public var displayName: String {
        switch self {
        case .avPlayer: return "AVPlayer"
        case .vlcKit: return "VLC 内核"
        }
    }

    public var alternate: PlayerEngineKind {
        self == .avPlayer ? .vlcKit : .avPlayer
    }
}

public enum DecodeMode: String, Codable, Hashable, Sendable {
    case hardware = "hardware"
    case software = "software"

    public var displayName: String {
        switch self {
        case .hardware: return "硬件解码"
        case .software: return "软件解码"
        }
    }
}

/// Strictly distinguishes network/parse/empty URL failures from decoder/engine failures.
public enum PlaybackErrorCategory: String, Codable, Equatable, Sendable {
    /// Parsing / network / empty URL failure -> UI shows ONLY "点击重试 | 切换线路"
    case networkOrParse
    /// Playback / decoder engine failure -> UI additionally provides "切换内核"
    case decoderOrEngine
}

public struct PlaybackErrorInfo: Equatable, Sendable {
    public let category: PlaybackErrorCategory
    public let title: String
    public let detail: String
    public let canSwitchEngine: Bool

    public init(category: PlaybackErrorCategory, title: String, detail: String) {
        self.category = category
        self.title = title
        self.detail = detail
        self.canSwitchEngine = (category == .decoderOrEngine)
    }
}

public struct StreamQualityOption: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let label: String
    public let width: Int
    public let height: Int
    public let bandwidth: Int
    public let streamURL: String?

    public init(
        id: String? = nil,
        label: String,
        width: Int = 0,
        height: Int = 0,
        bandwidth: Int = 0,
        streamURL: String? = nil
    ) {
        self.label = label
        self.width = width
        self.height = height
        self.bandwidth = bandwidth
        self.streamURL = streamURL
        self.id = id ?? "\(width)x\(height)#\(bandwidth)#\(label)"
    }

    public static let auto = StreamQualityOption(
        id: "auto",
        label: "自动优选",
        width: 0,
        height: 0,
        bandwidth: Int.max,
        streamURL: nil
    )

    public static func truthfulLabel(width: Int, height: Int, bandwidth: Int = 0) -> String {
        let maxSide = max(width, height)
        let minSide = min(width, height)
        if width >= 3800 || height >= 2160 {
            return "4K"
        } else if width >= 2500 || height >= 1440 {
            return "2K"
        } else if width >= 1900 || height >= 1080 {
            return "1080P"
        } else if height >= 720 || (width >= 1200 && height >= 500) {
            return height > 0 && height != 720 && width < 1900 ? "\(height)P" : "720P"
        } else if height >= 540 {
            return "\(height)P"
        } else if height >= 480 {
            return "480P"
        } else if height >= 360 {
            return "360P"
        } else if height > 0 {
            return "\(height)P"
        } else if minSide > 0 && maxSide > 0 {
            return "\(minSide)P"
        } else if bandwidth > 0 {
            let mbps = Double(bandwidth) / 1_000_000.0
            return String(format: "%.1f Mbps", mbps)
        }
        return "标清"
    }
}

public struct MediaTrackOption: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let languageCode: String?
    public let trackIndex: Int
    public let isSelected: Bool

    public init(
        id: String,
        title: String,
        languageCode: String? = nil,
        trackIndex: Int,
        isSelected: Bool = false
    ) {
        self.id = id
        self.title = title
        self.languageCode = languageCode
        self.trackIndex = trackIndex
        self.isSelected = isSelected
    }
}

public struct PlayerStatusSnapshot: Equatable, Sendable {
    public let isLoading: Bool
    public let isBuffering: Bool
    public let isPlaying: Bool
    public let currentTime: Double
    public let duration: Double
    public let activeEngine: PlayerEngineKind
    public let decodeMode: DecodeMode
    public let aspectMode: AspectRatioMode
    public let playbackRate: Float
    public let videoWidth: Int
    public let videoHeight: Int
    public let bytesPerSecond: Double
    public let error: PlaybackErrorInfo?
    public let qualities: [StreamQualityOption]
    public let selectedQuality: StreamQualityOption
    public let audioTracks: [MediaTrackOption]
    public let subtitleTracks: [MediaTrackOption]
    public let isPiPSupported: Bool
    public let isPiPActive: Bool

    public init(
        isLoading: Bool = false,
        isBuffering: Bool = false,
        isPlaying: Bool = false,
        currentTime: Double = 0,
        duration: Double = 0,
        activeEngine: PlayerEngineKind = .avPlayer,
        decodeMode: DecodeMode = .hardware,
        aspectMode: AspectRatioMode = .fit,
        playbackRate: Float = 1.0,
        videoWidth: Int = 0,
        videoHeight: Int = 0,
        bytesPerSecond: Double = 0,
        error: PlaybackErrorInfo? = nil,
        qualities: [StreamQualityOption] = [.auto],
        selectedQuality: StreamQualityOption = .auto,
        audioTracks: [MediaTrackOption] = [],
        subtitleTracks: [MediaTrackOption] = [],
        isPiPSupported: Bool = false,
        isPiPActive: Bool = false
    ) {
        self.isLoading = isLoading
        self.isBuffering = isBuffering
        self.isPlaying = isPlaying
        self.currentTime = currentTime
        self.duration = duration
        self.activeEngine = activeEngine
        self.decodeMode = decodeMode
        self.aspectMode = aspectMode
        self.playbackRate = playbackRate
        self.videoWidth = videoWidth
        self.videoHeight = videoHeight
        self.bytesPerSecond = bytesPerSecond
        self.error = error
        self.qualities = qualities
        self.selectedQuality = selectedQuality
        self.audioTracks = audioTracks
        self.subtitleTracks = subtitleTracks
        self.isPiPSupported = isPiPSupported
        self.isPiPActive = isPiPActive
    }

    /// True ONLY when video dimensions are explicitly known to be portrait (height > width).
    /// All other videos (landscape or unknown) enter landscape fullscreen.
    public var isExplicitlyPortraitVideo: Bool {
        videoWidth > 0 && videoHeight > 0 && videoHeight > videoWidth
    }

    /// Network speed badge MUST be completely hidden when not buffering or speed <= 0.
    public var formattedBufferingSpeed: String? {
        guard (isBuffering || isLoading), bytesPerSecond > 1024 else { return nil }
        if bytesPerSecond >= 1_048_576 {
            return String(format: "%.1f MB/s", bytesPerSecond / 1_048_576.0)
        } else {
            return String(format: "%.0f KB/s", bytesPerSecond / 1024.0)
        }
    }

    public var currentResolutionLabel: String? {
        guard videoWidth > 0, videoHeight > 0 else { return nil }
        return StreamQualityOption.truthfulLabel(width: videoWidth, height: videoHeight)
    }
}
