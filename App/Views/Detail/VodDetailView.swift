import SwiftUI
import TVBoxCore

struct VodDetailView: View {
    @EnvironmentObject private var appState: AppState
    let initialVod: VodItem
    let site: SiteConfig
    let offlineOverrideURL: URL?
    let offlineOverrideTitle: String?

    @StateObject private var playerController = DualEnginePlayerController()
    @State private var detailedVod: VodItem
    @State private var isLoadingDetail = false
    @State private var detailError: String?

    @State private var activeSourceIndex = 0
    @State private var activeEpisodeIndex = 0
    @State private var isReversedEpisodes = false
    @State private var selectedEpisodeSegment = 0
    @State private var isFullscreen = false
    @State private var toastMessage: String?

    init(
        vod: VodItem,
        site: SiteConfig,
        offlineOverrideURL: URL? = nil,
        offlineOverrideTitle: String? = nil
    ) {
        self.initialVod = vod
        self.site = site
        self.offlineOverrideURL = offlineOverrideURL
        self.offlineOverrideTitle = offlineOverrideTitle
        self._detailedVod = State(initialValue: vod)
    }

    private var activeSource: PlaySource? {
        guard !detailedVod.playSources.isEmpty else { return nil }
        let idx = min(max(0, activeSourceIndex), detailedVod.playSources.count - 1)
        return detailedVod.playSources[idx]
    }

    private var activeEpisode: PlayEpisode? {
        guard let src = activeSource, !src.episodes.isEmpty else { return nil }
        let idx = min(max(0, activeEpisodeIndex), src.episodes.count - 1)
        return src.episodes[idx]
    }

    var body: some View {
        VStack(spacing: 0) {
            CinemaPlayerView(
                controller: playerController,
                title: detailedVod.title,
                subtitle: offlineOverrideTitle ?? activeEpisode?.name ?? "",
                isLive: false,
                playSources: detailedVod.playSources,
                activeSourceIndex: activeSourceIndex,
                activeEpisodeIndex: activeEpisodeIndex,
                isReversedEpisodes: $isReversedEpisodes,
                selectedEpisodeSegment: $selectedEpisodeSegment,
                isFullscreen: $isFullscreen,
                onSelectSource: { idx in
                    selectSource(idx)
                },
                onSelectEpisode: { ep in
                    playEpisode(ep, resumeSeconds: 0)
                },
                onSwitchNextSource: detailedVod.playSources.count > 1 ? {
                    let next = (activeSourceIndex + 1) % detailedVod.playSources.count
                    selectSource(next)
                } : nil
            )

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    titleAndActionsSection

                    if isLoadingDetail {
                        HStack(spacing: 8) {
                            ProgressView().tint(CinemaTheme.amberGold)
                            Text("正在获取剧集与线路…")
                                .font(.caption)
                                .foregroundStyle(CinemaTheme.secondaryText)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                    } else if let err = detailError, detailedVod.playSources.isEmpty {
                        VStack(spacing: 10) {
                            Text(err)
                                .font(.caption)
                                .foregroundStyle(CinemaTheme.secondaryText)
                            Button("重新加载详情") {
                                Task { await loadDetailAndStartPlayback() }
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(CinemaTheme.obsidianBackground)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(CinemaTheme.amberGold)
                            .clipShape(Capsule())
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                    }

                    if !detailedVod.playSources.isEmpty {
                        sourceAndEpisodesSection
                    }

                    if !detailedVod.synopsis.isEmpty || !detailedVod.actors.isEmpty || !detailedVod.director.isEmpty {
                        synopsisSection
                    }
                }
                .padding(16)
            }
        }
        .background(CinemaTheme.obsidianBackground.ignoresSafeArea())
        .navigationTitle(detailedVod.title)
        .navigationBarTitleDisplayMode(.inline)
        .overlay(alignment: .bottom) {
            if let toast = toastMessage {
                Text(toast)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(CinemaTheme.obsidianBackground)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(CinemaTheme.amberGold)
                    .clipShape(Capsule())
                    .padding(.bottom, 18)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .task {
            setupPlayerCallbacks()
            await loadDetailAndStartPlayback()
        }
        .onDisappear {
            playerController.stop()
            OrientationManager.shared.exitFullscreen()
        }
    }

    // MARK: - Title & Actions

    private var titleAndActionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(detailedVod.title)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(CinemaTheme.primaryText)

                    let metaLine = [
                        detailedVod.displayBadge,
                        detailedVod.year,
                        detailedVod.area,
                        detailedVod.categoryName
                    ]
                    .filter { !$0.isEmpty }
                    .joined(separator: " · ")

                    if !metaLine.isEmpty {
                        Text(metaLine)
                            .font(.caption)
                            .foregroundStyle(CinemaTheme.amberGold)
                    }
                }
                Spacer(minLength: 8)
            }

            HStack(spacing: 10) {
                Button {
                    appState.toggleFavorite(detailedVod)
                    showToast(appState.isFavorite(detailedVod) ? "已加入收藏" : "已取消收藏")
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: appState.isFavorite(detailedVod) ? "heart.fill" : "heart")
                        Text(appState.isFavorite(detailedVod) ? "已收藏" : "收藏")
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(appState.isFavorite(detailedVod) ? CinemaTheme.obsidianBackground : CinemaTheme.primaryText)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(appState.isFavorite(detailedVod) ? CinemaTheme.amberGold : CinemaTheme.cardSurface)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)

                if let ep = activeEpisode, offlineOverrideURL == nil {
                    Button {
                        if let msg = appState.offlineManager.startDownload(vod: detailedVod, episode: ep) {
                            showToast(msg)
                        } else {
                            showToast("已开始缓存：\(ep.name)")
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.down.circle")
                            Text("离线缓存")
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(CinemaTheme.primaryText)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(CinemaTheme.cardSurface)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }

                Spacer()
            }
        }
    }

    // MARK: - Play Sources & Uniform 2/3/4-Column Episodes Grid

    private var sourceAndEpisodesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("线路与选集")
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(CinemaTheme.primaryText)
                Spacer()
                if let src = activeSource {
                    Text("\(src.name) · 共 \(src.episodes.count) 集")
                        .font(.caption)
                        .foregroundStyle(CinemaTheme.amberGold)
                }
            }

            if detailedVod.playSources.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(detailedVod.playSources.enumerated()), id: \.element.id) { idx, src in
                            let selected = idx == activeSourceIndex
                            Button {
                                selectSource(idx)
                            } label: {
                                Text("\(src.name) (\(src.episodes.count))")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(selected ? CinemaTheme.obsidianBackground : CinemaTheme.primaryText)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(selected ? CinemaTheme.amberGold : CinemaTheme.cardSurface)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            if let src = activeSource {
                EpisodeGridView(
                    episodes: src.episodes,
                    selectedEpisodeIndex: activeEpisodeIndex,
                    isReversed: $isReversedEpisodes,
                    selectedSegmentIndex: $selectedEpisodeSegment,
                    isCompactDrawer: false,
                    onSelectEpisode: { ep in
                        playEpisode(ep, resumeSeconds: 0)
                    }
                )
                .id("\(activeSourceIndex)#\(src.episodes.count)")
            }
        }
        .padding(14)
        .cinemaCard(cornerRadius: 14)
    }

    // MARK: - Synopsis

    private var synopsisSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("影片详情")
                .font(.headline.weight(.semibold))
                .foregroundStyle(CinemaTheme.primaryText)

            if !detailedVod.director.isEmpty {
                Text("导演：\(detailedVod.director)")
                    .font(.caption)
                    .foregroundStyle(CinemaTheme.secondaryText)
            }
            if !detailedVod.actors.isEmpty {
                Text("主演：\(detailedVod.actors)")
                    .font(.caption)
                    .foregroundStyle(CinemaTheme.secondaryText)
            }
            if !detailedVod.synopsis.isEmpty {
                Text(detailedVod.synopsis)
                    .font(.subheadline)
                    .foregroundStyle(CinemaTheme.primaryText.opacity(0.9))
                    .lineSpacing(4)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cinemaCard(cornerRadius: 14)
    }

    // MARK: - Playback & Detail Logic

    private func setupPlayerCallbacks() {
        playerController.onProgressPersist = { pos, dur in
            guard let ep = activeEpisode else { return }
            appState.recordWatchProgress(
                vod: detailedVod,
                sourceIndex: activeSourceIndex,
                episodeIndex: activeEpisodeIndex,
                episodeName: ep.name,
                position: pos,
                duration: dur
            )
        }
        playerController.onPlaybackEnded = {
            autoAdvanceToNextEpisode()
        }
    }

    private func loadDetailAndStartPlayback() async {
        if let localURL = offlineOverrideURL {
            playerController.play(
                urlString: localURL.absoluteString,
                startPosition: 0,
                isLive: false,
                defaultAspectMode: appState.config.defaultAspectMode,
                enginePreference: appState.config.enginePreference
            )
            return
        }

        if detailedVod.playSources.isEmpty {
            isLoadingDetail = true
            detailError = nil
            do {
                let fetched = try await ContentRepository.shared.fetchVodDetail(site: site, vod: detailedVod)
                detailedVod = fetched
            } catch {
                detailError = error.localizedDescription
            }
            isLoadingDetail = false
        }

        guard !detailedVod.playSources.isEmpty else {
            playerController.play(
                urlString: "",
                isLive: false,
                defaultAspectMode: appState.config.defaultAspectMode,
                enginePreference: appState.config.enginePreference
            )
            return
        }

        // Restore saved progress if available
        if let saved = appState.historyItem(for: detailedVod) {
            let safeSrc = min(max(0, saved.sourceIndex), detailedVod.playSources.count - 1)
            activeSourceIndex = safeSrc
            let episodes = detailedVod.playSources[safeSrc].episodes
            let safeEp = min(max(0, saved.episodeIndex), max(0, episodes.count - 1))
            activeEpisodeIndex = safeEp
            selectedEpisodeSegment = EpisodeGridLayoutCalculator.segmentIndex(
                forOriginalEpisodeIndex: safeEp,
                totalCount: episodes.count,
                reversed: isReversedEpisodes
            )
            if safeEp < episodes.count {
                let resume = (saved.durationSeconds > 15 && saved.positionSeconds < saved.durationSeconds - 10)
                    ? saved.positionSeconds
                    : 0
                playEpisode(episodes[safeEp], resumeSeconds: resume)
                return
            }
        }

        activeSourceIndex = 0
        if let firstEp = detailedVod.playSources.first?.episodes.first {
            playEpisode(firstEp, resumeSeconds: 0)
        }
    }

    private func selectSource(_ newSourceIdx: Int) {
        guard newSourceIdx >= 0, newSourceIdx < detailedVod.playSources.count else { return }
        let currentPos = playerController.snapshot.currentTime
        activeSourceIndex = newSourceIdx
        let episodes = detailedVod.playSources[newSourceIdx].episodes
        let clampedEpisodeIdx = min(activeEpisodeIndex, max(0, episodes.count - 1))
        activeEpisodeIndex = clampedEpisodeIdx
        selectedEpisodeSegment = EpisodeGridLayoutCalculator.segmentIndex(
            forOriginalEpisodeIndex: clampedEpisodeIdx,
            totalCount: episodes.count,
            reversed: isReversedEpisodes
        )

        if clampedEpisodeIdx < episodes.count {
            playEpisode(episodes[clampedEpisodeIdx], resumeSeconds: currentPos)
        }
    }

    private func playEpisode(_ episode: PlayEpisode, resumeSeconds: Double) {
        activeEpisodeIndex = episode.index
        if let src = activeSource {
            selectedEpisodeSegment = EpisodeGridLayoutCalculator.segmentIndex(
                forOriginalEpisodeIndex: episode.index,
                totalCount: src.episodes.count,
                reversed: isReversedEpisodes
            )
        }

        playerController.play(
            urlString: episode.url,
            startPosition: resumeSeconds,
            isLive: false,
            defaultAspectMode: appState.config.defaultAspectMode,
            enginePreference: appState.config.enginePreference
        )

        appState.recordWatchProgress(
            vod: detailedVod,
            sourceIndex: activeSourceIndex,
            episodeIndex: episode.index,
            episodeName: episode.name,
            position: resumeSeconds,
            duration: 0
        )
    }

    private func autoAdvanceToNextEpisode() {
        guard let src = activeSource else { return }
        let nextIdx = activeEpisodeIndex + 1
        guard nextIdx < src.episodes.count else { return }
        playEpisode(src.episodes[nextIdx], resumeSeconds: 0)
    }

    private func showToast(_ text: String) {
        withAnimation(.easeInOut(duration: 0.2)) {
            toastMessage = text
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
            withAnimation(.easeInOut(duration: 0.2)) {
                if toastMessage == text {
                    toastMessage = nil
                }
            }
        }
    }
}
