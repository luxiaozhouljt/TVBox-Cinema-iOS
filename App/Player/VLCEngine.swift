import Foundation
import AVFoundation
import UIKit
import TVBoxCore

#if canImport(VLCKitSPM)
@preconcurrency import VLCKitSPM
#endif

/// Container view for VLC drawable that strictly enforces non-stretching Aspect Fit / Aspect Fill.
final class VLCAspectContainerView: UIView {
    let drawableView = UIView(frame: .zero)

    var aspectMode: AspectRatioMode = .fit {
        didSet {
            if oldValue != aspectMode {
                setNeedsLayout()
                layoutIfNeeded()
            }
        }
    }

    var videoSize: CGSize = .zero {
        didSet {
            if oldValue != videoSize {
                setNeedsLayout()
                layoutIfNeeded()
            }
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        clipsToBounds = true
        drawableView.backgroundColor = .black
        addSubview(drawableView)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let containerSize = bounds.size
        guard containerSize.width > 1, containerSize.height > 1 else {
            drawableView.frame = bounds
            return
        }

        guard aspectMode == .fill, videoSize.width > 1, videoSize.height > 1 else {
            // Aspect Fit: VLC naturally fits video proportionally inside drawable bounds without distortion.
            drawableView.frame = bounds
            return
        }

        // Aspect Fill (strictly proportional scale + clip, NEVER non-proportional stretch):
        let videoAspect = videoSize.width / videoSize.height
        let containerAspect = containerSize.width / containerSize.height

        let targetWidth: CGFloat
        let targetHeight: CGFloat
        if videoAspect > containerAspect {
            // Video is wider than screen: match container height and overflow width proportionally
            targetHeight = containerSize.height
            targetWidth = targetHeight * videoAspect
        } else {
            // Video is taller than screen: match container width and overflow height proportionally
            targetWidth = containerSize.width
            targetHeight = targetWidth / videoAspect
        }

        let originX = (containerSize.width - targetWidth) / 2.0
        let originY = (containerSize.height - targetHeight) / 2.0
        drawableView.frame = CGRect(x: originX, y: originY, width: targetWidth, height: targetHeight)
    }
}

@MainActor
final class VLCEngine: NSObject {
    let containerView = VLCAspectContainerView(frame: .zero)

    var onStateUpdate: ((_ isLoading: Bool, _ isBuffering: Bool, _ isPlaying: Bool, _ speedBps: Double) -> Void)?
    var onTimeUpdate: ((_ current: Double, _ duration: Double) -> Void)?
    var onVideoSizeUpdate: ((_ width: Int, _ height: Int) -> Void)?
    var onTracksLoaded: ((_ audio: [MediaTrackOption], _ subtitles: [MediaTrackOption]) -> Void)?
    var onPlaybackEnded: (() -> Void)?
    var onFailure: ((_ reason: PlaybackFailureReason) -> Void)?

    private var isLiveStream = false
    private var pendingSeekSeconds: Double?
    private var currentPlaybackRate: Float = 1.0
    private var currentDecodeMode: DecodeMode = .hardware
    private var progressTimer: Timer?
    private var openTimeoutWorkItem: DispatchWorkItem?
    private var hasEnteredPlaying = false

    #if canImport(VLCKitSPM)
    private var mediaPlayer: VLCMediaPlayer?
    #endif

    override init() {
        super.init()
    }

    func play(
        url: URL,
        headers: StreamRequestHeaders,
        startPosition: Double,
        isLive: Bool,
        decodeMode: DecodeMode,
        aspectMode: AspectRatioMode,
        rate: Float
    ) {
        stop()

        configureAudioSession()
        self.isLiveStream = isLive
        self.pendingSeekSeconds = (!isLive && startPosition > 1.0) ? startPosition : nil
        self.currentPlaybackRate = rate
        self.currentDecodeMode = decodeMode
        self.hasEnteredPlaying = false

        containerView.videoSize = .zero
        containerView.aspectMode = aspectMode

        #if canImport(VLCKitSPM)
        var playerOptions = [
            "--no-drop-late-frames",
            "--no-skip-frames"
        ]
        if decodeMode == .software {
            playerOptions.append("--avcodec-hw=none")
        }

        let player = VLCMediaPlayer(options: playerOptions)
        player.delegate = self
        player.drawable = containerView.drawableView
        player.scaleFactor = 0.0
        player.videoAspectRatio = nil
        player.videoCropGeometry = nil

        let media = VLCMedia(url: url)
        var mediaOptions: [String: Any] = [
            "network-caching": isLive ? 1500 : 2000,
            "live-caching": 1500,
            "file-caching": 1000,
            "http-reconnect": 1
        ]
        if let ua = headers.userAgent, !ua.isEmpty {
            mediaOptions["http-user-agent"] = ua
        } else {
            mediaOptions["http-user-agent"] = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15"
        }
        if let ref = headers.referer, !ref.isEmpty {
            mediaOptions["http-referrer"] = ref
        }
        if decodeMode == .software {
            mediaOptions["avcodec-hw"] = "none"
        }
        if url.scheme?.lowercased() == "rtsp" {
            mediaOptions["rtsp-tcp"] = 1
        }
        media.addOptions(mediaOptions)

        self.mediaPlayer = player
        player.media = media
        onStateUpdate?(true, false, false, 0)
        player.play()
        player.rate = rate
        startProgressTimer()
        scheduleOpenTimeout()
        #else
        onFailure?(.unsupportedFormat("当前构建未启用 VLCKitSPM 内核"))
        #endif
    }

    func pause() {
        #if canImport(VLCKitSPM)
        mediaPlayer?.pause()
        #endif
    }

    func resume() {
        configureAudioSession()
        #if canImport(VLCKitSPM)
        mediaPlayer?.play()
        mediaPlayer?.rate = currentPlaybackRate
        #endif
    }

    func togglePlayPause() {
        #if canImport(VLCKitSPM)
        guard let player = mediaPlayer else { return }
        if player.isPlaying {
            player.pause()
        } else {
            resume()
        }
        #endif
    }

    func seek(to seconds: Double) {
        guard !isLiveStream else { return }
        #if canImport(VLCKitSPM)
        guard let player = mediaPlayer else { return }
        let clampedMs = Int32(max(0, min(seconds * 1000.0, Double(Int32.max - 1))))
        player.time = VLCTime(int: clampedMs)
        #endif
    }

    func setRate(_ rate: Float) {
        currentPlaybackRate = rate
        #if canImport(VLCKitSPM)
        mediaPlayer?.rate = rate
        #endif
    }

    func applyAspectMode(_ mode: AspectRatioMode) {
        containerView.aspectMode = mode
        #if canImport(VLCKitSPM)
        mediaPlayer?.scaleFactor = 0.0
        mediaPlayer?.videoAspectRatio = nil
        mediaPlayer?.videoCropGeometry = nil
        #endif
    }

    func selectAudioTrack(index: Int) {
        #if canImport(VLCKitSPM)
        guard let player = mediaPlayer else { return }
        player.currentAudioTrackIndex = Int32(index)
        refreshTracks()
        #endif
    }

    func selectSubtitleTrack(index: Int) {
        #if canImport(VLCKitSPM)
        guard let player = mediaPlayer else { return }
        player.currentVideoSubTitleIndex = Int32(index)
        refreshTracks()
        #endif
    }

    func stop() {
        cancelOpenTimeout()
        progressTimer?.invalidate()
        progressTimer = nil
        pendingSeekSeconds = nil
        hasEnteredPlaying = false

        #if canImport(VLCKitSPM)
        if let player = mediaPlayer {
            mediaPlayer = nil
            player.delegate = nil
            player.audio?.volume = 0
            // Release VLCMediaPlayer off the main thread to avoid libvlc_media_player_release blocking UI.
            nonisolated(unsafe) let captured = player
            DispatchQueue.global(qos: .utility).async { [captured] in
                captured.stop()
            }
        }
        #endif
    }

    // MARK: - Private

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .moviePlayback)
            try session.setActive(true)
        } catch {
            // Best effort
        }
    }

    private func scheduleOpenTimeout() {
        cancelOpenTimeout()
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.hasEnteredPlaying else { return }
            self.onFailure?(.networkTimeout)
        }
        openTimeoutWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 18.0, execute: work)
    }

    private func cancelOpenTimeout() {
        openTimeoutWorkItem?.cancel()
        openTimeoutWorkItem = nil
    }

    private func startProgressTimer() {
        progressTimer?.invalidate()
        progressTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pollVLCState()
            }
        }
    }

    private func pollVLCState() {
        #if canImport(VLCKitSPM)
        guard let player = mediaPlayer else { return }

        let size = player.videoSize
        if size.width > 0 && size.height > 0 && size != containerView.videoSize {
            containerView.videoSize = size
            onVideoSizeUpdate?(Int(size.width), Int(size.height))
        }

        let currentMs = Double(player.time.intValue)
        let currentSec = max(0, currentMs / 1000.0)
        let lengthMs = Double(player.media?.length.intValue ?? 0)
        let durationSec = (!isLiveStream && lengthMs > 0) ? (lengthMs / 1000.0) : 0
        onTimeUpdate?(currentSec, durationSec)
        #endif
    }

    private func refreshTracks() {
        #if canImport(VLCKitSPM)
        guard let player = mediaPlayer else { return }

        var audioTracks: [MediaTrackOption] = []
        let audioIds = (player.audioTrackIndexes as? [NSNumber]) ?? []
        let audioNames = (player.audioTrackNames as? [String]) ?? []
        let activeAudio = Int(player.currentAudioTrackIndex)
        for (i, num) in audioIds.enumerated() {
            let idx = num.intValue
            if idx < 0 { continue }
            let name = i < audioNames.count ? audioNames[i] : "音轨 \(idx)"
            audioTracks.append(
                MediaTrackOption(
                    id: "vlc-audio-\(idx)",
                    title: name,
                    languageCode: nil,
                    trackIndex: idx,
                    isSelected: idx == activeAudio
                )
            )
        }

        var subtitleTracks: [MediaTrackOption] = []
        let subIds = (player.videoSubTitlesIndexes as? [NSNumber]) ?? []
        let subNames = (player.videoSubTitlesNames as? [String]) ?? []
        let activeSub = Int(player.currentVideoSubTitleIndex)
        if !subIds.isEmpty {
            subtitleTracks.append(
                MediaTrackOption(
                    id: "vlc-sub-off",
                    title: "关闭字幕",
                    languageCode: nil,
                    trackIndex: -1,
                    isSelected: activeSub < 0
                )
            )
            for (i, num) in subIds.enumerated() {
                let idx = num.intValue
                if idx < 0 { continue }
                let name = i < subNames.count ? subNames[i] : "字幕 \(idx)"
                subtitleTracks.append(
                    MediaTrackOption(
                        id: "vlc-sub-\(idx)",
                        title: name,
                        languageCode: nil,
                        trackIndex: idx,
                        isSelected: idx == activeSub
                    )
                )
            }
        }

        onTracksLoaded?(audioTracks, subtitleTracks)
        #endif
    }
}

#if canImport(VLCKitSPM)
extension VLCEngine: VLCMediaPlayerDelegate {
    nonisolated func mediaPlayerStateChanged(_ aNotification: Notification) {
        Task { @MainActor [weak self] in
            guard let self, let player = self.mediaPlayer else { return }
            switch player.state {
            case .opening:
                self.onStateUpdate?(true, false, false, 0)
            case .buffering:
                let isPlayingNow = player.isPlaying
                if isPlayingNow {
                    self.hasEnteredPlaying = true
                    self.cancelOpenTimeout()
                }
                self.onStateUpdate?(!self.hasEnteredPlaying, self.hasEnteredPlaying && !isPlayingNow, isPlayingNow, 0)
            case .playing:
                self.hasEnteredPlaying = true
                self.cancelOpenTimeout()
                if let seekPos = self.pendingSeekSeconds, seekPos > 1.0 {
                    self.pendingSeekSeconds = nil
                    self.seek(to: seekPos)
                }
                player.rate = self.currentPlaybackRate
                let size = player.videoSize
                if size.width > 0 && size.height > 0 {
                    self.containerView.videoSize = size
                    self.onVideoSizeUpdate?(Int(size.width), Int(size.height))
                }
                self.refreshTracks()
                self.onStateUpdate?(false, false, true, 0)
            case .paused:
                self.onStateUpdate?(false, false, false, 0)
            case .ended:
                self.cancelOpenTimeout()
                self.onStateUpdate?(false, false, false, 0)
                self.onPlaybackEnded?()
            case .error:
                self.cancelOpenTimeout()
                let reason: PlaybackFailureReason = self.currentDecodeMode == .hardware
                    ? .hardwareDecoderFailed("VLC 硬件解码失败，正在尝试软解回退")
                    : .decoderRuntimeError("VLC 内核解码失败")
                self.onFailure?(reason)
            case .stopped, .esAdded:
                break
            @unknown default:
                break
            }
        }
    }
}
#endif
