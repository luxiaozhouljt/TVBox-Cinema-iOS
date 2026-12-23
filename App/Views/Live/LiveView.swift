import SwiftUI
import TVBoxCore

struct LiveView: View {
    @EnvironmentObject private var appState: AppState
    let isActiveTab: Bool

    @StateObject private var viewModel = LiveViewModel()
    @StateObject private var playerController = DualEnginePlayerController()
    @State private var isFullscreen = false
    @State private var dummyReversed = false
    @State private var dummySegment = 0
    @State private var hasLoadedOnce = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                topBar

                CinemaPlayerView(
                    controller: playerController,
                    title: viewModel.activeChannel?.name ?? "电视直播",
                    subtitle: liveSubtitle,
                    isLive: true,
                    playSources: [],
                    activeSourceIndex: 0,
                    activeEpisodeIndex: 0,
                    isReversedEpisodes: $dummyReversed,
                    selectedEpisodeSegment: $dummySegment,
                    isFullscreen: $isFullscreen,
                    onSelectSource: nil,
                    onSelectEpisode: nil,
                    onSwitchNextSource: (viewModel.activeChannel?.lines.count ?? 0) > 1 ? {
                        viewModel.switchNextLine { ch, line in
                            playLive(channel: ch, line: line)
                        }
                    } : nil
                )

                if let ch = viewModel.activeChannel, ch.lines.count > 1 {
                    lineSwitcherBar(channel: ch)
                }

                channelBody
            }
            .background(CinemaTheme.obsidianBackground.ignoresSafeArea())
            .navigationBarHidden(true)
        }
        .onAppear {
            if !hasLoadedOnce {
                hasLoadedOnce = true
                reloadLivePlaylist()
            } else if isActiveTab {
                playerController.resume()
            }
        }
        .onChange(of: isActiveTab) { active in
            if active {
                if !hasLoadedOnce {
                    hasLoadedOnce = true
                    reloadLivePlaylist()
                } else if viewModel.activeChannel != nil {
                    playerController.resume()
                }
            } else if !isFullscreen {
                playerController.pause()
            }
        }
        // Mandatory: changing/clearing Custom Live Source or switching subscription refreshes Live IN PLACE immediately
        .onChange(of: appState.liveRefreshRevision) { _ in
            reloadLivePlaylist()
        }
        .onDisappear {
            if !isFullscreen {
                playerController.pause()
            }
        }
    }

    private var liveSubtitle: String {
        var parts: [String] = []
        if let line = viewModel.activeLine {
            parts.append(line.label)
        }
        if let epg = viewModel.currentProgramTitle, !epg.isEmpty {
            parts.append(epg)
        }
        return parts.joined(separator: " · ")
    }

    // MARK: - Top Bar (Elastic Truncation)

    private var topBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .font(.subheadline)
                    .foregroundStyle(CinemaTheme.amberGold)
                    .fixedSize()
                Text(viewModel.sourceLabel)
                    .font(.headline.weight(.bold))
                    .foregroundStyle(CinemaTheme.primaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if viewModel.isCustomSource {
                    Text("自定义")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(CinemaTheme.obsidianBackground)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(CinemaTheme.amberGold)
                        .clipShape(Capsule())
                        .fixedSize()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .layoutPriority(-1)

            Button {
                reloadLivePlaylist()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(CinemaTheme.primaryText)
                    .frame(width: 34, height: 34)
                    .background(CinemaTheme.cardSurface)
                    .clipShape(Circle())
            }
            .fixedSize()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    // MARK: - Multi-Line Bar for Same-Name Channel

    private func lineSwitcherBar(channel: LiveChannel) -> some View {
        HStack(spacing: 8) {
            Text("信号线路")
                .font(.caption.weight(.semibold))
                .foregroundStyle(CinemaTheme.secondaryText)
                .fixedSize()

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Array(channel.lines.enumerated()), id: \.element.id) { idx, line in
                        let selected = idx == viewModel.selectedLineIndex
                        Button {
                            viewModel.selectLine(index: idx) { ch, chosen in
                                playLive(channel: ch, line: chosen)
                            }
                        } label: {
                            Text(line.label)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(selected ? CinemaTheme.obsidianBackground : CinemaTheme.primaryText)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 5)
                                .background(selected ? CinemaTheme.amberGold : CinemaTheme.elevatedSurface)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(CinemaTheme.cardSurface)
        .overlay(alignment: .bottom) {
            Rectangle().fill(CinemaTheme.subtleBorder).frame(height: 1)
        }
    }

    // MARK: - Groups & Channels

    @ViewBuilder
    private var channelBody: some View {
        if viewModel.isLoading && viewModel.channels.isEmpty {
            VStack(spacing: 10) {
                ProgressView().tint(CinemaTheme.amberGold)
                Text("正在解析直播源…")
                    .font(.caption)
                    .foregroundStyle(CinemaTheme.secondaryText)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let err = viewModel.errorMessage, viewModel.channels.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: "tv.slash")
                    .font(.largeTitle)
                    .foregroundStyle(CinemaTheme.amberGold)
                Text(err)
                    .font(.subheadline)
                    .foregroundStyle(CinemaTheme.secondaryText)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                Button("重新加载") {
                    reloadLivePlaylist()
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(CinemaTheme.obsidianBackground)
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
                .background(CinemaTheme.amberGold)
                .clipShape(Capsule())
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 0) {
                if !viewModel.groups.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(viewModel.groups, id: \.self) { group in
                                let active = group == viewModel.selectedGroup
                                Button {
                                    viewModel.selectGroup(group)
                                } label: {
                                    Text(group)
                                        .font(.caption.weight(active ? .bold : .medium))
                                        .foregroundStyle(active ? CinemaTheme.obsidianBackground : CinemaTheme.secondaryText)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(active ? CinemaTheme.amberGold : CinemaTheme.cardSurface)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    }
                }

                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(viewModel.filteredChannels) { channel in
                            let isCurrent = channel.id == viewModel.selectedChannelId
                            Button {
                                viewModel.selectChannel(channel) { ch, line in
                                    playLive(channel: ch, line: line)
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(isCurrent ? CinemaTheme.amberGoldSoft : CinemaTheme.elevatedSurface)
                                            .frame(width: 40, height: 40)
                                        Image(systemName: isCurrent ? "waveform" : "tv")
                                            .foregroundStyle(isCurrent ? CinemaTheme.amberGold : CinemaTheme.secondaryText)
                                    }

                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(channel.name)
                                            .font(.subheadline.weight(isCurrent ? .bold : .medium))
                                            .foregroundStyle(isCurrent ? CinemaTheme.amberGold : CinemaTheme.primaryText)
                                            .lineLimit(1)
                                            .truncationMode(.tail)
                                        Text(channel.group)
                                            .font(.caption2)
                                            .foregroundStyle(CinemaTheme.secondaryText)
                                            .lineLimit(1)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                    if channel.lines.count > 1 {
                                        Text("\(channel.lines.count) 线路")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(CinemaTheme.amberGold)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(CinemaTheme.amberGoldSoft)
                                            .clipShape(Capsule())
                                            .fixedSize()
                                    }
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .background(isCurrent ? CinemaTheme.elevatedSurface : CinemaTheme.cardSurface)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .stroke(isCurrent ? CinemaTheme.amberGold.opacity(0.6) : CinemaTheme.subtleBorder, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 20)
                }
            }
        }
    }

    private func reloadLivePlaylist() {
        viewModel.loadPlaylist(
            customLiveSource: appState.config.customLiveSource,
            subscriptionLives: appState.activeSubscription.lives
        ) { ch, line in
            // Only auto-start playback if Live tab is currently visible to avoid background audio overlap
            if isActiveTab {
                playLive(channel: ch, line: line)
            }
        }
    }

    private func playLive(channel: LiveChannel, line: LiveLine) {
        playerController.play(
            urlString: line.url,
            headers: line.headers,
            startPosition: 0,
            isLive: true,
            defaultAspectMode: appState.config.defaultAspectMode,
            enginePreference: appState.config.enginePreference
        )
    }
}
