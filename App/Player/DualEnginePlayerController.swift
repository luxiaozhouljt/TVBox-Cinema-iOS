import Foundation
import UIKit
import TVBoxCore

@MainActor
final class DualEnginePlayerController: ObservableObject {
    @Published private(set) var snapshot = PlayerStatusSnapshot()

    let hostSurfaceView = UIView(frame: .zero)

    private let avEngine = AVPlayerEngine()
    private let vlcEngine = VLCEngine()

    private var currentURLString: String = ""
    private var currentHeaders = StreamRequestHeaders()
    private var isLiveStream: Bool = false
    private var preferredEngineSetting: PlayerEnginePreference = .auto
    private var hasAttemptedSoftwareFallback = false
    private var manifestTask: Task<Void, Never>?

    var onProgressPersist: ((_ position: Double, _ duration: Double) -> Void)?
    var onPlaybackEnded: (() -> Void)?
    private var lastPersistTimestamp: Date = .distantPast

    init() {
        hostSurfaceView.backgroundColor = .black
        hostSurfaceView.clipsToBounds = true
        attachEngineView(avEngine.containerView)
        wireCallbacks()
    }

    func play(
        urlString: String,
        headers: StreamRequestHeaders = .init(),
        startPosition: Double = 0,
        isLive: Bool = false,
        defaultAspectMode: AspectRatioMode = .fit,
        enginePreference: PlayerEnginePreference = .auto
    ) {
        manifestTask?.cancel()
        let cleaned = urlString.trimmingCharacters(in: .whitespacesAndNewlines)

        // Strict pre-flight validation -> networkOrParse error (NO "切换内核" button)
        guard !cleaned.isEmpty else {
            stopEnginesOnly()
            let err = PlayerEngineRouter.classify(.emptyURL)
            publish(updatingError: err, isLoading: false, isBuffering: false, isPlaying: false)
            return
        }

        let extracted = LivePlaylistParser.extractURLAndHeaders(
            from: cleaned,
            inheritedUA: headers.userAgent,
            inheritedReferer: headers.referer,
            inheritedExtra: headers.extraHeaders
        )

        guard let url = URL(string: extracted.url), url.scheme != nil else {
            stopEnginesOnly()
            let err = PlayerEngineRouter.classify(.invalidURL(extracted.url))
            publish(updatingError: err, isLoading: false, isBuffering: false, isPlaying: false)
            return
        }

        self.currentURLString = extracted.url
        self.currentHeaders = extracted.headers
        self.isLiveStream = isLive
        self.preferredEngineSetting = enginePreference
        self.hasAttemptedSoftwareFallback = false

        let initialEngine = PlayerEngineRouter.selectInitialEngine(
            for: extracted.url,
            preference: enginePreference
        )

        snapshot = PlayerStatusSnapshot(
            isLoading: true,
            isBuffering: false,
            isPlaying: false,
            currentTime: startPosition,
            duration: 0,
            activeEngine: initialEngine,
            decodeMode: .hardware,
            aspectMode: defaultAspectMode,
            playbackRate: snapshot.playbackRate,
            videoWidth: 0,
            videoHeight: 0,
            bytesPerSecond: 0,
            error: nil,
            qualities: [.auto],
            selectedQuality: .auto,
            audioTracks: [],
            subtitleTracks: [],
            isPiPSupported: false,
            isPiPActive: false
        )

        startActiveEngine(
            url: url,
            engine: initialEngine,
            decodeMode: .hardware,
            startPosition: startPosition
        )

        // Probe HLS master playlist asynchronously for truthful multi-bitrate quality options
        if extracted.url.lowercased().contains(".m3u8") {
            let capturedURL = extracted.url
            let capturedHeaders = extracted.headers
            manifestTask = Task { [weak self] in
                let options = await NetworkClient.shared.fetchHLSQualities(
                    urlString: capturedURL,
                    headers: capturedHeaders
                )
                guard !Task.isCancelled else { return }
                await MainActor.run { [weak self] in
                    guard let self, self.currentURLString == capturedURL else { return }
                    self.updateSnapshot(qualities: options)
                }
            }
        }
    }

    func retryCurrentStream() {
        guard !currentURLString.isEmpty else { return }
        let resumePos = isLiveStream ? 0 : snapshot.currentTime
        hasAttemptedSoftwareFallback = false
        guard let url = URL(string: currentURLString) else { return }
        updateSnapshot(isLoading: true, isBuffering: false, isPlaying: false, clearError: true)
        startActiveEngine(
            url: url,
            engine: snapshot.activeEngine,
            decodeMode: .hardware,
            startPosition: resumePos
        )
    }

    func switchEngine(to targetEngine: PlayerEngineKind? = nil) {
        let nextEngine = targetEngine ?? snapshot.activeEngine.alternate
        guard let url = URL(string: currentURLString) else { return }
        let resumePos = isLiveStream ? 0 : snapshot.currentTime
        hasAttemptedSoftwareFallback = false
        updateSnapshot(
            isLoading: true,
            isBuffering: false,
            isPlaying: false,
            activeEngine: nextEngine,
            decodeMode: .hardware,
            clearError: true
        )
        startActiveEngine(
            url: url,
            engine: nextEngine,
            decodeMode: .hardware,
            startPosition: resumePos
        )
    }

    func togglePlayPause() {
        switch snapshot.activeEngine {
        case .avPlayer: avEngine.togglePlayPause()
        case .vlcKit: vlcEngine.togglePlayPause()
        }
    }

    func pause() {
        switch snapshot.activeEngine {
        case .avPlayer: avEngine.pause()
        case .vlcKit: vlcEngine.pause()
        }
    }

    func resume() {
        switch snapshot.activeEngine {
        case .avPlayer: avEngine.resume()
        case .vlcKit: vlcEngine.resume()
        }
    }

    func seek(to seconds: Double) {
        guard !isLiveStream else { return }
        let clamped = max(0, snapshot.duration > 0 ? min(seconds, snapshot.duration) : seconds)
        switch snapshot.activeEngine {
        case .avPlayer: avEngine.seek(to: clamped)
        case .vlcKit: vlcEngine.seek(to: clamped)
        }
        updateSnapshot(currentTime: clamped)
    }

    func setPlaybackRate(_ rate: Float) {
        switch snapshot.activeEngine {
        case .avPlayer: avEngine.setRate(rate)
        case .vlcKit: vlcEngine.setRate(rate)
        }
        updateSnapshot(playbackRate: rate)
    }

    func setAspectMode(_ mode: AspectRatioMode) {
        avEngine.applyAspectMode(mode)
        vlcEngine.applyAspectMode(mode)
        updateSnapshot(aspectMode: mode)
    }

    func toggleAspectMode() {
        setAspectMode(snapshot.aspectMode.next)
    }

    func selectQuality(_ option: StreamQualityOption) {
        updateSnapshot(selectedQuality: option)

        if option.id == StreamQualityOption.auto.id {
            if snapshot.activeEngine == .avPlayer {
                // Unlimited peak bitrate -> prefer highest quality automatically
                avEngine.setPreferredPeakBitRate(0)
            }
            if let originalURL = URL(string: currentURLString) {
                let resumePos = isLiveStream ? 0 : snapshot.currentTime
                startActiveEngine(
                    url: originalURL,
                    engine: snapshot.activeEngine,
                    decodeMode: snapshot.decodeMode,
                    startPosition: resumePos
                )
            }
            return
        }

        if let variantStr = option.streamURL, let variantURL = URL(string: variantStr) {
            let resumePos = isLiveStream ? 0 : snapshot.currentTime
            startActiveEngine(
                url: variantURL,
                engine: snapshot.activeEngine,
                decodeMode: snapshot.decodeMode,
                startPosition: resumePos
            )
        } else if snapshot.activeEngine == .avPlayer, option.bandwidth > 0 {
            avEngine.setPreferredPeakBitRate(Double(option.bandwidth))
        }
    }

    func selectAudioTrack(_ track: MediaTrackOption) {
        switch snapshot.activeEngine {
        case .avPlayer: avEngine.selectAudioTrack(index: track.trackIndex)
        case .vlcKit: vlcEngine.selectAudioTrack(index: track.trackIndex)
        }
    }

    func selectSubtitleTrack(_ track: MediaTrackOption) {
        switch snapshot.activeEngine {
        case .avPlayer: avEngine.selectSubtitleTrack(index: track.trackIndex)
        case .vlcKit: vlcEngine.selectSubtitleTrack(index: track.trackIndex)
        }
    }

    func togglePiP() {
        guard snapshot.activeEngine == .avPlayer, snapshot.isPiPSupported else { return }
        avEngine.togglePiP()
    }

    func stop() {
        manifestTask?.cancel()
        manifestTask = nil
        if !isLiveStream && snapshot.currentTime > 3.0 {
            onProgressPersist?(snapshot.currentTime, snapshot.duration)
        }
        stopEnginesOnly()
        updateSnapshot(isLoading: false, isBuffering: false, isPlaying: false, bytesPerSecond: 0)
    }

    // MARK: - Internal Engine Management

    private func stopEnginesOnly() {
        avEngine.stop()
        vlcEngine.stop()
    }

    private func startActiveEngine(
        url: URL,
        engine: PlayerEngineKind,
        decodeMode: DecodeMode,
        startPosition: Double
    ) {
        stopEnginesOnly()

        switch engine {
        case .avPlayer:
            attachEngineView(avEngine.containerView)
            avEngine.play(
                url: url,
                headers: currentHeaders,
                startPosition: startPosition,
                isLive: isLiveStream,
                aspectMode: snapshot.aspectMode,
                rate: snapshot.playbackRate
            )
        case .vlcKit:
            attachEngineView(vlcEngine.containerView)
            updateSnapshot(isPiPSupported: false, isPiPActive: false)
            vlcEngine.play(
                url: url,
                headers: currentHeaders,
                startPosition: startPosition,
                isLive: isLiveStream,
                decodeMode: decodeMode,
                aspectMode: snapshot.aspectMode,
                rate: snapshot.playbackRate
            )
        }
    }

    private func attachEngineView(_ view: UIView) {
        for sub in hostSurfaceView.subviews where sub !== view {
            sub.removeFromSuperview()
        }
        if view.superview !== hostSurfaceView {
            view.translatesAutoresizingMaskIntoConstraints = false
            hostSurfaceView.addSubview(view)
            NSLayoutConstraint.activate([
                view.leadingAnchor.constraint(equalTo: hostSurfaceView.leadingAnchor),
                view.trailingAnchor.constraint(equalTo: hostSurfaceView.trailingAnchor),
                view.topAnchor.constraint(equalTo: hostSurfaceView.topAnchor),
                view.bottomAnchor.constraint(equalTo: hostSurfaceView.bottomAnchor)
            ])
        }
    }

    private func wireCallbacks() {
        avEngine.onStateUpdate = { [weak self] loading, buffering, playing, speed in
            guard let self, self.snapshot.activeEngine == .avPlayer else { return }
            self.updateSnapshot(
                isLoading: loading,
                isBuffering: buffering,
                isPlaying: playing,
                bytesPerSecond: speed,
                clearError: playing
            )
        }
        avEngine.onTimeUpdate = { [weak self] current, duration in
            guard let self, self.snapshot.activeEngine == .avPlayer else { return }
            self.handleTimeProgress(current: current, duration: duration)
        }
        avEngine.onVideoSizeUpdate = { [weak self] w, h in
            guard let self, self.snapshot.activeEngine == .avPlayer else { return }
            self.handleVideoSize(width: w, height: h)
        }
        avEngine.onTracksLoaded = { [weak self] audio, subs in
            guard let self, self.snapshot.activeEngine == .avPlayer else { return }
            self.updateSnapshot(audioTracks: audio, subtitleTracks: subs)
        }
        avEngine.onPiPStatusChanged = { [weak self] supported, active in
            guard let self, self.snapshot.activeEngine == .avPlayer else { return }
            self.updateSnapshot(isPiPSupported: supported, isPiPActive: active)
        }
        avEngine.onPlaybackEnded = { [weak self] in
            guard let self, self.snapshot.activeEngine == .avPlayer else { return }
            self.onPlaybackEnded?()
        }
        avEngine.onFailure = { [weak self] reason in
            guard let self, self.snapshot.activeEngine == .avPlayer else { return }
            self.handleEngineFailure(reason)
        }

        vlcEngine.onStateUpdate = { [weak self] loading, buffering, playing, speed in
            guard let self, self.snapshot.activeEngine == .vlcKit else { return }
            self.updateSnapshot(
                isLoading: loading,
                isBuffering: buffering,
                isPlaying: playing,
                bytesPerSecond: speed,
                clearError: playing
            )
        }
        vlcEngine.onTimeUpdate = { [weak self] current, duration in
            guard let self, self.snapshot.activeEngine == .vlcKit else { return }
            self.handleTimeProgress(current: current, duration: duration)
        }
        vlcEngine.onVideoSizeUpdate = { [weak self] w, h in
            guard let self, self.snapshot.activeEngine == .vlcKit else { return }
            self.handleVideoSize(width: w, height: h)
        }
        vlcEngine.onTracksLoaded = { [weak self] audio, subs in
            guard let self, self.snapshot.activeEngine == .vlcKit else { return }
            self.updateSnapshot(audioTracks: audio, subtitleTracks: subs)
        }
        vlcEngine.onPlaybackEnded = { [weak self] in
            guard let self, self.snapshot.activeEngine == .vlcKit else { return }
            self.onPlaybackEnded?()
        }
        vlcEngine.onFailure = { [weak self] reason in
            guard let self, self.snapshot.activeEngine == .vlcKit else { return }
            self.handleEngineFailure(reason)
        }
    }

    private func handleTimeProgress(current: Double, duration: Double) {
        updateSnapshot(currentTime: current, duration: duration)
        if !isLiveStream, current > 3.0, Date().timeIntervalSince(lastPersistTimestamp) >= 5.0 {
            lastPersistTimestamp = Date()
            onProgressPersist?(current, duration)
        }
    }

    private func handleVideoSize(width: Int, height: Int) {
        updateSnapshot(videoWidth: width, videoHeight: height)
        if OrientationManager.shared.isFullscreen {
            OrientationManager.shared.updateFullscreenVideoOrientation(
                isExplicitlyPortraitVideo: width > 0 && height > 0 && height > width
            )
        }
    }

    private func handleEngineFailure(_ reason: PlaybackFailureReason) {
        let action = PlayerEngineRouter.decideRecovery(
            reason: reason,
            currentEngine: snapshot.activeEngine,
            currentDecodeMode: snapshot.decodeMode,
            hasAttemptedSoftwareFallback: hasAttemptedSoftwareFallback
        )

        switch action {
        case .retryWithSoftwareDecode(let fallbackEngine):
            hasAttemptedSoftwareFallback = true
            guard let url = URL(string: currentURLString) else {
                publish(updatingError: PlayerEngineRouter.classify(reason), isLoading: false, isBuffering: false, isPlaying: false)
                return
            }
            let resumePos = isLiveStream ? 0 : snapshot.currentTime
            updateSnapshot(
                isLoading: true,
                isBuffering: false,
                isPlaying: false,
                activeEngine: fallbackEngine,
                decodeMode: .software,
                clearError: true
            )
            startActiveEngine(
                url: url,
                engine: fallbackEngine,
                decodeMode: .software,
                startPosition: resumePos
            )

        case .presentError(let errorInfo):
            stopEnginesOnly()
            publish(updatingError: errorInfo, isLoading: false, isBuffering: false, isPlaying: false)
        }
    }

    private func publish(
        updatingError error: PlaybackErrorInfo?,
        isLoading: Bool,
        isBuffering: Bool,
        isPlaying: Bool
    ) {
        snapshot = PlayerStatusSnapshot(
            isLoading: isLoading,
            isBuffering: isBuffering,
            isPlaying: isPlaying,
            currentTime: snapshot.currentTime,
            duration: snapshot.duration,
            activeEngine: snapshot.activeEngine,
            decodeMode: snapshot.decodeMode,
            aspectMode: snapshot.aspectMode,
            playbackRate: snapshot.playbackRate,
            videoWidth: snapshot.videoWidth,
            videoHeight: snapshot.videoHeight,
            bytesPerSecond: 0,
            error: error,
            qualities: snapshot.qualities,
            selectedQuality: snapshot.selectedQuality,
            audioTracks: snapshot.audioTracks,
            subtitleTracks: snapshot.subtitleTracks,
            isPiPSupported: snapshot.isPiPSupported,
            isPiPActive: snapshot.isPiPActive
        )
    }

    private func updateSnapshot(
        isLoading: Bool? = nil,
        isBuffering: Bool? = nil,
        isPlaying: Bool? = nil,
        currentTime: Double? = nil,
        duration: Double? = nil,
        activeEngine: PlayerEngineKind? = nil,
        decodeMode: DecodeMode? = nil,
        aspectMode: AspectRatioMode? = nil,
        playbackRate: Float? = nil,
        videoWidth: Int? = nil,
        videoHeight: Int? = nil,
        bytesPerSecond: Double? = nil,
        clearError: Bool = false,
        qualities: [StreamQualityOption]? = nil,
        selectedQuality: StreamQualityOption? = nil,
        audioTracks: [MediaTrackOption]? = nil,
        subtitleTracks: [MediaTrackOption]? = nil,
        isPiPSupported: Bool? = nil,
        isPiPActive: Bool? = nil
    ) {
        snapshot = PlayerStatusSnapshot(
            isLoading: isLoading ?? snapshot.isLoading,
            isBuffering: isBuffering ?? snapshot.isBuffering,
            isPlaying: isPlaying ?? snapshot.isPlaying,
            currentTime: currentTime ?? snapshot.currentTime,
            duration: duration ?? snapshot.duration,
            activeEngine: activeEngine ?? snapshot.activeEngine,
            decodeMode: decodeMode ?? snapshot.decodeMode,
            aspectMode: aspectMode ?? snapshot.aspectMode,
            playbackRate: playbackRate ?? snapshot.playbackRate,
            videoWidth: videoWidth ?? snapshot.videoWidth,
            videoHeight: videoHeight ?? snapshot.videoHeight,
            bytesPerSecond: bytesPerSecond ?? snapshot.bytesPerSecond,
            error: clearError ? nil : snapshot.error,
            qualities: qualities ?? snapshot.qualities,
            selectedQuality: selectedQuality ?? snapshot.selectedQuality,
            audioTracks: audioTracks ?? snapshot.audioTracks,
            subtitleTracks: subtitleTracks ?? snapshot.subtitleTracks,
            isPiPSupported: isPiPSupported ?? snapshot.isPiPSupported,
            isPiPActive: isPiPActive ?? snapshot.isPiPActive
        )
    }
}
