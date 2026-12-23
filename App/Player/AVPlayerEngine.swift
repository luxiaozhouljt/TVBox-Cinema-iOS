import Foundation
import AVFoundation
import AVKit
import UIKit
import TVBoxCore

final class AVPlayerLayerContainerView: UIView {
    override class var layerClass: AnyClass {
        AVPlayerLayer.self
    }

    var playerLayer: AVPlayerLayer {
        layer as! AVPlayerLayer
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        clipsToBounds = true
        playerLayer.videoGravity = .resizeAspect
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

@MainActor
final class AVPlayerEngine: NSObject {
    let containerView = AVPlayerLayerContainerView(frame: .zero)

    private var player: AVPlayer?
    private var pipController: AVPictureInPictureController?
    private var timeObserver: Any?
    private var statusObservation: NSKeyValueObservation?
    private var timeControlObservation: NSKeyValueObservation?
    private var presentationSizeObservation: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?
    private var failObserver: NSObjectProtocol?

    private var pendingSeekSeconds: Double?
    private var isLiveStream: Bool = false
    private var currentPlaybackRate: Float = 1.0
    private var currentAspectMode: AspectRatioMode = .fit
    private var currentAsset: AVURLAsset?

    var onStateUpdate: ((_ isLoading: Bool, _ isBuffering: Bool, _ isPlaying: Bool, _ speedBps: Double) -> Void)?
    var onTimeUpdate: ((_ current: Double, _ duration: Double) -> Void)?
    var onVideoSizeUpdate: ((_ width: Int, _ height: Int) -> Void)?
    var onTracksLoaded: ((_ audio: [MediaTrackOption], _ subtitles: [MediaTrackOption]) -> Void)?
    var onPiPStatusChanged: ((_ supported: Bool, _ active: Bool) -> Void)?
    var onPlaybackEnded: (() -> Void)?
    var onFailure: ((_ reason: PlaybackFailureReason) -> Void)?

    override init() {
        super.init()
    }

    deinit {
        // Observers are cleared explicitly in stop() on MainActor.
    }

    func play(
        url: URL,
        headers: StreamRequestHeaders,
        startPosition: Double,
        isLive: Bool,
        aspectMode: AspectRatioMode,
        rate: Float
    ) {
        stop()

        configureAudioSession()
        self.isLiveStream = isLive
        self.pendingSeekSeconds = (!isLive && startPosition > 1.0) ? startPosition : nil
        self.currentPlaybackRate = rate
        self.currentAspectMode = aspectMode

        var assetOptions: [String: Any] = [:]
        let headerDict = headers.mergedDictionary
        if !headerDict.isEmpty {
            assetOptions["AVURLAssetHTTPHeaderFieldsKey"] = headerDict
        }

        let asset = AVURLAsset(url: url, options: assetOptions)
        self.currentAsset = asset

        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = isLive ? 4.0 : 12.0

        let avPlayer = AVPlayer(playerItem: item)
        avPlayer.automaticallyWaitsToMinimizeStalling = true
        avPlayer.allowsExternalPlayback = true
        avPlayer.usesExternalPlaybackWhileExternalScreenIsActive = true

        self.player = avPlayer
        containerView.playerLayer.player = avPlayer
        applyAspectMode(aspectMode)
        setupPiPIfSupported()

        observe(player: avPlayer, item: item)

        onStateUpdate?(true, false, false, 0)
        avPlayer.play()
        if rate != 1.0 {
            avPlayer.rate = rate
        }

        Task { [weak self] in
            await self?.loadTracks(from: asset, item: item)
        }
    }

    func pause() {
        player?.pause()
    }

    func resume() {
        configureAudioSession()
        player?.play()
        if currentPlaybackRate != 1.0 {
            player?.rate = currentPlaybackRate
        }
    }

    func togglePlayPause() {
        guard let player else { return }
        if player.timeControlStatus == .playing {
            player.pause()
        } else {
            resume()
        }
    }

    func seek(to seconds: Double) {
        guard !isLiveStream, let player else { return }
        let clamped = max(0, seconds)
        let target = CMTime(seconds: clamped, preferredTimescale: 600)
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func setRate(_ rate: Float) {
        currentPlaybackRate = rate
        if let player, player.timeControlStatus == .playing {
            player.rate = rate
        }
    }

    func applyAspectMode(_ mode: AspectRatioMode) {
        currentAspectMode = mode
        // Strictly only non-stretching modes: .resizeAspect (Fit) and .resizeAspectFill (Fill)
        switch mode {
        case .fit:
            containerView.playerLayer.videoGravity = .resizeAspect
        case .fill:
            containerView.playerLayer.videoGravity = .resizeAspectFill
        }
    }

    func setPreferredPeakBitRate(_ bitsPerSecond: Double) {
        player?.currentItem?.preferredPeakBitRate = bitsPerSecond
    }

    func selectAudioTrack(index: Int) {
        guard let asset = currentAsset, let item = player?.currentItem else { return }
        Task { [weak self] in
            guard let group = try? await asset.loadMediaSelectionGroup(for: .audible) else { return }
            let options = group.options
            guard index >= 0, index < options.count else { return }
            await MainActor.run {
                item.select(options[index], in: group)
                self?.emitTracksFromCurrentSelection(asset: asset, item: item)
            }
        }
    }

    func selectSubtitleTrack(index: Int) {
        guard let asset = currentAsset, let item = player?.currentItem else { return }
        Task { [weak self] in
            guard let group = try? await asset.loadMediaSelectionGroup(for: .legible) else { return }
            let options = group.options
            await MainActor.run {
                if index < 0 {
                    item.select(nil, in: group)
                } else if index < options.count {
                    item.select(options[index], in: group)
                }
                self?.emitTracksFromCurrentSelection(asset: asset, item: item)
            }
        }
    }

    func togglePiP() {
        guard let pip = pipController else { return }
        if pip.isPictureInPictureActive {
            pip.stopPictureInPicture()
        } else if pip.isPictureInPicturePossible {
            pip.startPictureInPicture()
        }
    }

    func stop() {
        if let obs = timeObserver, let p = player {
            p.removeTimeObserver(obs)
        }
        timeObserver = nil
        statusObservation?.invalidate()
        statusObservation = nil
        timeControlObservation?.invalidate()
        timeControlObservation = nil
        presentationSizeObservation?.invalidate()
        presentationSizeObservation = nil
        if let end = endObserver {
            NotificationCenter.default.removeObserver(end)
            endObserver = nil
        }
        if let fail = failObserver {
            NotificationCenter.default.removeObserver(fail)
            failObserver = nil
        }
        if pipController?.isPictureInPictureActive == true {
            pipController?.stopPictureInPicture()
        }
        pipController = nil
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        containerView.playerLayer.player = nil
        player = nil
        currentAsset = nil
        pendingSeekSeconds = nil
        onPiPStatusChanged?(false, false)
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

    private func setupPiPIfSupported() {
        guard AVPictureInPictureController.isPictureInPictureSupported() else {
            pipController = nil
            onPiPStatusChanged?(false, false)
            return
        }
        let controller = AVPictureInPictureController(playerLayer: containerView.playerLayer)
        controller?.delegate = self
        controller?.canStartPictureInPictureAutomaticallyFromInline = true
        self.pipController = controller
        onPiPStatusChanged?(controller != nil, false)
    }

    private func observe(player: AVPlayer, item: AVPlayerItem) {
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] observedItem, _ in
            let status = observedItem.status
            let error = observedItem.error
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch status {
                case .readyToPlay:
                    if let seekPos = self.pendingSeekSeconds, seekPos > 1.0 {
                        self.pendingSeekSeconds = nil
                        self.seek(to: seekPos)
                    }
                    let size = observedItem.presentationSize
                    if size.width > 0 && size.height > 0 {
                        self.onVideoSizeUpdate?(Int(size.width), Int(size.height))
                    }
                    self.emitPlaybackState()
                case .failed:
                    let reason: PlaybackFailureReason
                    if let err = error {
                        reason = PlayerEngineRouter.classifySystemError(err, activeEngine: .avPlayer)
                    } else {
                        reason = .decoderRuntimeError("AVPlayer 加载失败")
                    }
                    self.onFailure?(reason)
                case .unknown:
                    break
                @unknown default:
                    break
                }
            }
        }

        timeControlObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in
                self?.emitPlaybackState()
            }
        }

        presentationSizeObservation = item.observe(\.presentationSize, options: [.new]) { [weak self] observedItem, _ in
            let size = observedItem.presentationSize
            Task { @MainActor [weak self] in
                guard let self, size.width > 0, size.height > 0 else { return }
                self.onVideoSizeUpdate?(Int(size.width), Int(size.height))
            }
        }

        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor [weak self] in
                guard let self, let currentItem = self.player?.currentItem else { return }
                let current = time.seconds.isFinite ? max(0, time.seconds) : 0
                let rawDuration = currentItem.duration.seconds
                let duration = (rawDuration.isFinite && rawDuration > 0 && !self.isLiveStream) ? rawDuration : 0
                self.onTimeUpdate?(current, duration)

                if self.player?.timeControlStatus == .waitingToPlayAtSpecifiedRate {
                    self.emitPlaybackState()
                }
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.onPlaybackEnded?()
            }
        }

        failObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] notification in
            let err = notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
            Task { @MainActor [weak self] in
                guard let self else { return }
                let reason = err.map { PlayerEngineRouter.classifySystemError($0, activeEngine: .avPlayer) }
                    ?? .decoderRuntimeError("播放中断")
                self.onFailure?(reason)
            }
        }
    }

    private func emitPlaybackState() {
        guard let player else { return }
        let isPlaying = player.timeControlStatus == .playing
        let isWaiting = player.timeControlStatus == .waitingToPlayAtSpecifiedRate
        let isLoading = (player.currentItem?.status == .unknown)
        let isBuffering = isWaiting && !isLoading

        var speedBps: Double = 0
        if isBuffering || isLoading,
           let event = player.currentItem?.accessLog()?.events.last {
            if event.observedBitrate > 0 {
                speedBps = event.observedBitrate / 8.0
            }
        }
        onStateUpdate?(isLoading, isBuffering, isPlaying, speedBps)
    }

    private func loadTracks(from asset: AVURLAsset, item: AVPlayerItem) async {
        _ = try? await asset.load(.availableMediaCharacteristicsWithMediaSelectionOptions)
        emitTracksFromCurrentSelection(asset: asset, item: item)
    }

    private func emitTracksFromCurrentSelection(asset: AVURLAsset, item: AVPlayerItem) {
        Task { [weak self] in
            let audibleGroup = try? await asset.loadMediaSelectionGroup(for: .audible)
            let legibleGroup = try? await asset.loadMediaSelectionGroup(for: .legible)

            await MainActor.run {
                guard let self else { return }
                var audioTracks: [MediaTrackOption] = []
                if let group = audibleGroup {
                    let selected = item.currentMediaSelection.selectedMediaOption(in: group)
                    for (idx, opt) in group.options.enumerated() {
                        audioTracks.append(
                            MediaTrackOption(
                                id: "av-audio-\(idx)",
                                title: opt.displayName,
                                languageCode: opt.extendedLanguageTag,
                                trackIndex: idx,
                                isSelected: opt == selected
                            )
                        )
                    }
                }

                var subtitleTracks: [MediaTrackOption] = []
                if let group = legibleGroup, !group.options.isEmpty {
                    let selected = item.currentMediaSelection.selectedMediaOption(in: group)
                    subtitleTracks.append(
                        MediaTrackOption(
                            id: "av-sub-off",
                            title: "关闭字幕",
                            languageCode: nil,
                            trackIndex: -1,
                            isSelected: selected == nil
                        )
                    )
                    for (idx, opt) in group.options.enumerated() {
                        subtitleTracks.append(
                            MediaTrackOption(
                                id: "av-sub-\(idx)",
                                title: opt.displayName,
                                languageCode: opt.extendedLanguageTag,
                                trackIndex: idx,
                                isSelected: opt == selected
                            )
                        )
                    }
                }

                self.onTracksLoaded?(audioTracks, subtitleTracks)
            }
        }
    }
}

extension AVPlayerEngine: AVPictureInPictureControllerDelegate {
    nonisolated func pictureInPictureControllerDidStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor [weak self] in
            self?.onPiPStatusChanged?(true, true)
        }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor [weak self] in
            self?.onPiPStatusChanged?(true, false)
        }
    }
}
