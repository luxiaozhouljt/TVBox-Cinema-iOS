import SwiftUI
import TVBoxCore

struct CinemaPlayerView: View {
    @ObservedObject var controller: DualEnginePlayerController
    let title: String
    let subtitle: String
    let isLive: Bool
    let playSources: [PlaySource]
    let activeSourceIndex: Int
    let activeEpisodeIndex: Int
    @Binding var isReversedEpisodes: Bool
    @Binding var selectedEpisodeSegment: Int
    @Binding var isFullscreen: Bool

    let onSelectSource: ((Int) -> Void)?
    let onSelectEpisode: ((PlayEpisode) -> Void)?
    let onSwitchNextSource: (() -> Void)?

    @State private var showControls = true
    @State private var isLocked = false
    @State private var gestureHUD: PlayerGestureHUDState?
    @State private var isScrubbing = false
    @State private var scrubValue: Double = 0
    @State private var showEpisodeDrawer = false
    @State private var showQualityMenu = false
    @State private var showTrackSheet = false
    @State private var autoHideWorkItem: DispatchWorkItem?

    private let speedOptions: [Float] = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]

    private var snap: PlayerStatusSnapshot {
        controller.snapshot
    }

    var body: some View {
        ZStack {
            Color.black

            if !isFullscreen {
                PlayerVideoSurfaceView(hostSurfaceView: controller.hostSurfaceView)
                playerInteractiveLayer(fullscreenMode: false)
            } else {
                // Lightweight placeholder while fullscreen cover owns the live UIKit host surface
                VStack(spacing: 8) {
                    Image(systemName: "play.rectangle.fill")
                        .font(.title2)
                        .foregroundStyle(CinemaTheme.amberGold)
                    Text("全屏播放中")
                        .font(.caption)
                        .foregroundStyle(CinemaTheme.secondaryText)
                }
            }
        }
        .aspectRatio(16.0 / 9.0, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 0))
        .fullScreenCover(isPresented: $isFullscreen, onDismiss: {
            OrientationManager.shared.exitFullscreen()
            showEpisodeDrawer = false
            showQualityMenu = false
            isLocked = false
        }) {
            fullscreenBody
        }
        .onChange(of: isFullscreen) { entering in
            if entering {
                OrientationManager.shared.enterFullscreen(
                    isExplicitlyPortraitVideo: snap.isExplicitlyPortraitVideo
                )
                scheduleControlsAutoHide()
            } else {
                OrientationManager.shared.exitFullscreen()
            }
        }
        .sheet(isPresented: $showTrackSheet) {
            trackAndSettingsSheet
                .presentationDetents([.medium])
                .preferredColorScheme(.dark)
        }
    }

    // MARK: - Fullscreen Container (Safe-Area Aware for Dynamic Island / Notch / Home Indicator)

    private var fullscreenBody: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            PlayerVideoSurfaceView(hostSurfaceView: controller.hostSurfaceView)
                .ignoresSafeArea()

            playerInteractiveLayer(fullscreenMode: true)

            if showEpisodeDrawer && !playSources.isEmpty {
                fullscreenEpisodeDrawerOverlay
                    .transition(.move(edge: .trailing))
            }

            if showQualityMenu {
                fullscreenQualityPickerOverlay
                    .transition(.opacity)
            }
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .preferredColorScheme(.dark)
    }

    // MARK: - Unified Controls + Gestures + Buffering + Error Layer

    private func playerInteractiveLayer(fullscreenMode: Bool) -> some View {
        ZStack {
            // Native UIKit gesture recognizer layer
            PlayerGestureOverlay(
                isLocked: isLocked,
                isLive: isLive,
                currentTime: snap.currentTime,
                duration: snap.duration,
                onSingleTap: {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showControls.toggle()
                    }
                    if showControls {
                        scheduleControlsAutoHide()
                    }
                },
                onDoubleTap: {
                    controller.togglePlayPause()
                    scheduleControlsAutoHide()
                },
                onHUDChanged: { hud in
                    gestureHUD = hud
                },
                onSeekCommit: { target in
                    controller.seek(to: target)
                    scheduleControlsAutoHide()
                }
            )

            // Center Loading / Buffering (Speed badge strictly hidden when no speed or not buffering)
            if snap.error == nil && (snap.isLoading || snap.isBuffering) {
                VStack(spacing: 8) {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(CinemaTheme.amberGold)
                        .scaleEffect(1.1)

                    if let speedText = snap.formattedBufferingSpeed {
                        Text(speedText)
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .foregroundStyle(CinemaTheme.amberGold)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.black.opacity(0.65))
                            .clipShape(Capsule())
                    }
                }
                .allowsHitTesting(false)
            }

            // Center Gesture Feedback HUD
            if let hud = gestureHUD {
                gestureHUDCard(hud)
                    .allowsHitTesting(false)
            }

            // Granular Error Recovery Overlay
            if let error = snap.error {
                errorOverlayCard(error)
            }

            // Controls Chrome (Strictly respects Safe Area insets so Dynamic Island / Notch / Home Indicator never overlap)
            if showControls && snap.error == nil {
                if isLocked {
                    HStack {
                        Button {
                            isLocked = false
                            scheduleControlsAutoHide()
                        } label: {
                            Image(systemName: "lock.fill")
                                .font(.title3)
                                .foregroundStyle(CinemaTheme.amberGold)
                                .frame(width: 44, height: 44)
                                .background(Color.black.opacity(0.65))
                                .clipShape(Circle())
                        }
                        Spacer()
                    }
                    .padding(.horizontal, fullscreenMode ? 24 : 14)
                    .safeAreaPaddingIfNeeded(fullscreenMode)
                } else {
                    VStack(spacing: 0) {
                        topBar(fullscreenMode: fullscreenMode)
                        Spacer()
                        bottomBar(fullscreenMode: fullscreenMode)
                    }
                    .background(
                        VStack(spacing: 0) {
                            LinearGradient(colors: [Color.black.opacity(0.75), .clear], startPoint: .top, endPoint: .bottom)
                                .frame(height: fullscreenMode ? 96 : 64)
                            Spacer()
                            LinearGradient(colors: [.clear, Color.black.opacity(0.82)], startPoint: .top, endPoint: .bottom)
                                .frame(height: fullscreenMode ? 112 : 76)
                        }
                        .allowsHitTesting(false)
                    )
                }
            }
        }
    }

    // MARK: - Top Control Bar

    private func topBar(fullscreenMode: Bool) -> some View {
        HStack(spacing: 10) {
            if fullscreenMode {
                Button {
                    isFullscreen = false
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .contentShape(Rectangle())
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(fullscreenMode ? .subheadline.weight(.semibold) : .caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(Color.white.opacity(0.75))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 8) {
                // Active engine & real resolution indicator
                Text(engineStatusTag)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(CinemaTheme.amberGold)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.black.opacity(0.5))
                    .clipShape(Capsule())
                    .fixedSize()

                // AirPlay native route picker
                AirPlayRoutePickerButton()
                    .frame(width: 30, height: 30)

                // Picture-in-Picture (shown only when AVPlayer PiP is supported)
                if snap.isPiPSupported {
                    Button {
                        controller.togglePiP()
                    } label: {
                        Image(systemName: snap.isPiPActive ? "pip.exit" : "pip.enter")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 32, height: 32)
                    }
                }

                if fullscreenMode {
                    Button {
                        isLocked = true
                        showControls = true
                        scheduleControlsAutoHide()
                    } label: {
                        Image(systemName: "lock.open")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 32, height: 32)
                    }
                }

                Button {
                    showTrackSheet = true
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                }
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, fullscreenMode ? 20 : 12)
        .padding(.top, fullscreenMode ? 12 : 8)
        .padding(.bottom, 6)
    }

    private var engineStatusTag: String {
        let engineLabel = snap.activeEngine == .avPlayer
            ? "AV"
            : (snap.decodeMode == .software ? "VLC·软解" : "VLC")
        if let res = snap.currentResolutionLabel {
            return "\(engineLabel) · \(res)"
        }
        return engineLabel
    }

    // MARK: - Bottom Control Bar

    private func bottomBar(fullscreenMode: Bool) -> some View {
        VStack(spacing: 6) {
            if !isLive {
                HStack(spacing: 10) {
                    Text(CinemaTheme.formatTime(isScrubbing ? scrubValue : snap.currentTime))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.white)
                        .frame(minWidth: 42, alignment: .leading)

                    Slider(
                        value: Binding(
                            get: { isScrubbing ? scrubValue : snap.currentTime },
                            set: { newValue in
                                isScrubbing = true
                                scrubValue = newValue
                            }
                        ),
                        in: 0...max(snap.duration, 1),
                        onEditingChanged: { editing in
                            if !editing {
                                controller.seek(to: scrubValue)
                                isScrubbing = false
                                scheduleControlsAutoHide()
                            } else {
                                cancelAutoHide()
                            }
                        }
                    )
                    .tint(CinemaTheme.amberGold)

                    Text(CinemaTheme.formatTime(snap.duration))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(Color.white.opacity(0.8))
                        .frame(minWidth: 42, alignment: .trailing)
                }
            }

            HStack(spacing: 12) {
                Button {
                    controller.togglePlayPause()
                    scheduleControlsAutoHide()
                } label: {
                    Image(systemName: snap.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title3)
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                }

                if isLive {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(CinemaTheme.amberGold)
                            .frame(width: 7, height: 7)
                        Text("直播中")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                    }
                }

                Spacer(minLength: 4)

                // Fullscreen bottom bar quick toggles: Aspect Mode (Fit / Fill ONLY) + Quality + Speed + Episodes
                if fullscreenMode {
                    Button {
                        controller.toggleAspectMode()
                        scheduleControlsAutoHide()
                    } label: {
                        Text(snap.aspectMode.displayTitle)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(CinemaTheme.amberGold)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.white.opacity(0.12))
                            .clipShape(Capsule())
                    }

                    if snap.qualities.count > 1 {
                        Button {
                            cancelAutoHide()
                            showQualityMenu = true
                        } label: {
                            Text(snap.selectedQuality.label)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.white.opacity(0.12))
                                .clipShape(Capsule())
                        }
                    }

                    if !isLive {
                        Button {
                            cycleSpeed()
                            scheduleControlsAutoHide()
                        } label: {
                            Text(formatSpeed(snap.playbackRate))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.white.opacity(0.12))
                                .clipShape(Capsule())
                        }
                    }

                    if !playSources.isEmpty {
                        Button {
                            cancelAutoHide()
                            withAnimation(.easeOut(duration: 0.22)) {
                                showEpisodeDrawer = true
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "square.grid.2x2")
                                    .font(.caption)
                                Text("选集")
                                    .font(.caption.weight(.semibold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.white.opacity(0.14))
                            .clipShape(Capsule())
                        }
                    }
                } else {
                    Button {
                        controller.toggleAspectMode()
                    } label: {
                        Text(snap.aspectMode.displayTitle)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(CinemaTheme.amberGold)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.white.opacity(0.12))
                            .clipShape(Capsule())
                    }
                }

                Button {
                    isFullscreen.toggle()
                } label: {
                    Image(systemName: fullscreenMode ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                }
            }
        }
        .padding(.horizontal, fullscreenMode ? 20 : 12)
        .padding(.bottom, fullscreenMode ? 14 : 8)
        .padding(.top, 4)
    }

    // MARK: - Fullscreen Right-Side Episode Drawer (Synced Header Count + Dynamic 2/3/4 Columns + Highlight)

    private var fullscreenEpisodeDrawerOverlay: some View {
        let safeSourceIdx = min(max(0, activeSourceIndex), max(0, playSources.count - 1))
        let currentSource = playSources[safeSourceIdx]

        return HStack(spacing: 0) {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation(.easeIn(duration: 0.2)) {
                        showEpisodeDrawer = false
                    }
                    scheduleControlsAutoHide()
                }

            VStack(alignment: .leading, spacing: 12) {
                // Header synced immediately with active source count
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("选集列表")
                            .font(.headline.weight(.semibold))
                            .foregroundStyle(.white)
                        Text("\(currentSource.name) · 共 \(currentSource.episodes.count) 集")
                            .font(.caption)
                            .foregroundStyle(CinemaTheme.amberGold)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button {
                        withAnimation(.easeIn(duration: 0.2)) {
                            showEpisodeDrawer = false
                        }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title3)
                            .foregroundStyle(CinemaTheme.secondaryText)
                    }
                }

                // Line switcher pills: switching refreshes top count, grid columns, and active highlight immediately
                if playSources.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Array(playSources.enumerated()), id: \.element.id) { idx, src in
                                let selected = idx == safeSourceIdx
                                Button {
                                    onSelectSource?(idx)
                                } label: {
                                    Text("\(src.name) (\(src.episodes.count))")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(selected ? CinemaTheme.obsidianBackground : CinemaTheme.primaryText)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(selected ? CinemaTheme.amberGold : CinemaTheme.elevatedSurface)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                ScrollView {
                    EpisodeGridView(
                        episodes: currentSource.episodes,
                        selectedEpisodeIndex: activeEpisodeIndex,
                        isReversed: $isReversedEpisodes,
                        selectedSegmentIndex: $selectedEpisodeSegment,
                        isCompactDrawer: true,
                        onSelectEpisode: { ep in
                            onSelectEpisode?(ep)
                            withAnimation(.easeIn(duration: 0.2)) {
                                showEpisodeDrawer = false
                            }
                            scheduleControlsAutoHide()
                        }
                    )
                    .id("\(safeSourceIdx)#\(currentSource.episodes.count)")
                }
            }
            .padding(16)
            .frame(width: 340)
            .frame(maxHeight: .infinity)
            .background(CinemaTheme.obsidianBackground.opacity(0.96))
            .overlay(alignment: .leading) {
                Rectangle()
                    .fill(CinemaTheme.subtleBorder)
                    .frame(width: 1)
            }
        }
    }

    // MARK: - Quality Picker Overlay

    private var fullscreenQualityPickerOverlay: some View {
        ZStack {
            Color.black.opacity(0.55)
                .ignoresSafeArea()
                .onTapGesture { showQualityMenu = false }

            VStack(alignment: .leading, spacing: 10) {
                Text("选择清晰度")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .padding(.bottom, 4)

                ForEach(snap.qualities) { option in
                    let isSelected = option.id == snap.selectedQuality.id
                    Button {
                        controller.selectQuality(option)
                        showQualityMenu = false
                        scheduleControlsAutoHide()
                    } label: {
                        HStack {
                            Text(option.label)
                                .font(.subheadline.weight(isSelected ? .semibold : .regular))
                                .foregroundStyle(isSelected ? CinemaTheme.amberGold : .white)
                            Spacer()
                            if option.width > 0 && option.height > 0 {
                                Text("\(option.width)×\(option.height)")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(CinemaTheme.secondaryText)
                            }
                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(CinemaTheme.amberGold)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(isSelected ? CinemaTheme.amberGoldSoft : CinemaTheme.elevatedSurface)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(18)
            .frame(width: 280)
            .cinemaCard(cornerRadius: 16)
        }
    }

    // MARK: - Granular Error Overlay

    private func errorOverlayCard(_ error: PlaybackErrorInfo) -> some View {
        VStack(spacing: 12) {
            Image(systemName: error.category == .networkOrParse ? "wifi.exclamationmark" : "film.stack")
                .font(.title2)
                .foregroundStyle(CinemaTheme.amberGold)

            Text(error.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)

            Text(error.detail)
                .font(.caption)
                .foregroundStyle(CinemaTheme.secondaryText)
                .multilineTextAlignment(.center)
                .lineLimit(3)

            HStack(spacing: 10) {
                Button {
                    controller.retryCurrentStream()
                } label: {
                    Text("点击重试")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(CinemaTheme.obsidianBackground)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(CinemaTheme.amberGold)
                        .clipShape(Capsule())
                }

                if let switchSource = onSwitchNextSource {
                    Button {
                        switchSource()
                    } label: {
                        Text("切换线路")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(CinemaTheme.elevatedSurface)
                            .clipShape(Capsule())
                    }
                }

                // Strictly offered ONLY on decoder/engine failures, NEVER on parse/network/empty URL failures
                if error.canSwitchEngine {
                    Button {
                        controller.switchEngine()
                    } label: {
                        Text("切换内核")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(CinemaTheme.amberGold)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(CinemaTheme.amberGoldSoft)
                            .clipShape(Capsule())
                    }
                }
            }
        }
        .padding(18)
        .frame(maxWidth: 340)
        .background(CinemaTheme.cardSurface.opacity(0.95))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(CinemaTheme.subtleBorder, lineWidth: 1)
        )
    }

    // MARK: - Gesture HUD

    private func gestureHUDCard(_ hud: PlayerGestureHUDState) -> some View {
        Group {
            switch hud {
            case .brightness(let val):
                HStack(spacing: 10) {
                    Image(systemName: "sun.max.fill")
                        .foregroundStyle(CinemaTheme.amberGold)
                    ProgressView(value: Double(val))
                        .tint(CinemaTheme.amberGold)
                        .frame(width: 96)
                    Text("\(Int(val * 100))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.white)
                }
            case .volume(let val):
                HStack(spacing: 10) {
                    Image(systemName: val <= 0.01 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .foregroundStyle(CinemaTheme.amberGold)
                    ProgressView(value: Double(val))
                        .tint(CinemaTheme.amberGold)
                        .frame(width: 96)
                    Text("\(Int(val * 100))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.white)
                }
            case .seek(let target, let delta, let duration):
                VStack(spacing: 4) {
                    Text("\(CinemaTheme.formatTime(target)) / \(CinemaTheme.formatTime(duration))")
                        .font(.subheadline.monospacedDigit().weight(.semibold))
                        .foregroundStyle(.white)
                    Text(delta >= 0 ? "+\(Int(delta))秒" : "\(Int(delta))秒")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(CinemaTheme.amberGold)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.black.opacity(0.75))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - Track, Speed, Aspect & Engine Sheet

    private var trackAndSettingsSheet: some View {
        NavigationStack {
            List {
                Section("画面比例（无拉伸）") {
                    HStack(spacing: 10) {
                        ForEach(AspectRatioMode.allCases) { mode in
                            let active = snap.aspectMode == mode
                            Button {
                                controller.setAspectMode(mode)
                            } label: {
                                VStack(spacing: 2) {
                                    Text(mode.displayTitle)
                                        .font(.subheadline.weight(.semibold))
                                    Text(mode.subtitle)
                                        .font(.caption2)
                                        .opacity(0.8)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .foregroundStyle(active ? CinemaTheme.obsidianBackground : .white)
                                .background(active ? CinemaTheme.amberGold : CinemaTheme.elevatedSurface)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .listRowBackground(CinemaTheme.cardSurface)
                }

                Section("播放内核与解码") {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("当前内核：\(snap.activeEngine.displayName)")
                                .font(.subheadline.weight(.medium))
                            Text("解码模式：\(snap.decodeMode.displayName)")
                                .font(.caption)
                                .foregroundStyle(CinemaTheme.secondaryText)
                        }
                        Spacer()
                        Button("切换到 \(snap.activeEngine.alternate.displayName)") {
                            controller.switchEngine()
                            showTrackSheet = false
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(CinemaTheme.amberGold)
                    }
                    .listRowBackground(CinemaTheme.cardSurface)
                }

                if !isLive {
                    Section("播放倍速") {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(speedOptions, id: \.self) { rate in
                                    let active = abs(snap.playbackRate - rate) < 0.01
                                    Button {
                                        controller.setPlaybackRate(rate)
                                    } label: {
                                        Text(formatSpeed(rate))
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(active ? CinemaTheme.obsidianBackground : .white)
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 7)
                                            .background(active ? CinemaTheme.amberGold : CinemaTheme.elevatedSurface)
                                            .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .listRowBackground(CinemaTheme.cardSurface)
                    }
                }

                if snap.qualities.count > 1 {
                    Section("清晰度") {
                        ForEach(snap.qualities) { opt in
                            Button {
                                controller.selectQuality(opt)
                                showTrackSheet = false
                            } label: {
                                HStack {
                                    Text(opt.label)
                                        .foregroundStyle(.white)
                                    Spacer()
                                    if opt.id == snap.selectedQuality.id {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(CinemaTheme.amberGold)
                                    }
                                }
                            }
                            .listRowBackground(CinemaTheme.cardSurface)
                        }
                    }
                }

                if !snap.audioTracks.isEmpty {
                    Section("音轨") {
                        ForEach(snap.audioTracks) { track in
                            Button {
                                controller.selectAudioTrack(track)
                            } label: {
                                HStack {
                                    Text(track.title)
                                        .foregroundStyle(.white)
                                    Spacer()
                                    if track.isSelected {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(CinemaTheme.amberGold)
                                    }
                                }
                            }
                            .listRowBackground(CinemaTheme.cardSurface)
                        }
                    }
                }

                if !snap.subtitleTracks.isEmpty {
                    Section("字幕") {
                        ForEach(snap.subtitleTracks) { track in
                            Button {
                                controller.selectSubtitleTrack(track)
                            } label: {
                                HStack {
                                    Text(track.title)
                                        .foregroundStyle(.white)
                                    Spacer()
                                    if track.isSelected {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(CinemaTheme.amberGold)
                                    }
                                }
                            }
                            .listRowBackground(CinemaTheme.cardSurface)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(CinemaTheme.obsidianBackground)
            .navigationTitle("播放设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") {
                        showTrackSheet = false
                    }
                    .foregroundStyle(CinemaTheme.amberGold)
                }
            }
        }
    }

    // MARK: - Helpers

    private func cycleSpeed() {
        let idx = speedOptions.firstIndex(where: { abs($0 - snap.playbackRate) < 0.01 }) ?? 2
        let next = speedOptions[(idx + 1) % speedOptions.count]
        controller.setPlaybackRate(next)
    }

    private func formatSpeed(_ rate: Float) -> String {
        if abs(rate - 1.0) < 0.01 { return "1.0x" }
        return String(format: "%gx", rate)
    }

    private func scheduleControlsAutoHide() {
        cancelAutoHide()
        let work = DispatchWorkItem {
            if !isScrubbing && !showEpisodeDrawer && !showQualityMenu {
                withAnimation(.easeOut(duration: 0.25)) {
                    showControls = false
                }
            }
        }
        autoHideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.5, execute: work)
    }

    private func cancelAutoHide() {
        autoHideWorkItem?.cancel()
        autoHideWorkItem = nil
    }
}

private extension View {
    @ViewBuilder
    func safeAreaPaddingIfNeeded(_ active: Bool) -> some View {
        if active {
            self.padding(.vertical, 12)
        } else {
            self
        }
    }
}
