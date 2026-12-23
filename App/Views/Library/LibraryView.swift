import SwiftUI
import TVBoxCore

enum LibrarySegment: String, CaseIterable, Identifiable {
    case favorites = "收藏"
    case history = "历史"
    case offline = "离线缓存"

    var id: String { rawValue }
}

struct OfflinePlaybackTarget: Identifiable, Hashable {
    let id: String
    let vod: VodItem
    let localURL: URL
    let episodeTitle: String
}

struct LibraryView: View {
    @EnvironmentObject private var appState: AppState

    @State private var segment: LibrarySegment = .favorites
    @State private var selectedVod: VodItem?
    @State private var selectedOfflineTarget: OfflinePlaybackTarget?

    var body: some View {
        LibraryContentView(
            offlineManager: appState.offlineManager,
            segment: $segment,
            selectedVod: $selectedVod,
            selectedOfflineTarget: $selectedOfflineTarget
        )
    }
}

private struct LibraryContentView: View {
    @EnvironmentObject private var appState: AppState
    @ObservedObject var offlineManager: OfflineDownloadManager

    @Binding var segment: LibrarySegment
    @Binding var selectedVod: VodItem?
    @Binding var selectedOfflineTarget: OfflinePlaybackTarget?

    private let posterColumns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                headerAndStatsCard

                Picker("", selection: $segment) {
                    ForEach(LibrarySegment.allCases) { seg in
                        Text(seg.rawValue).tag(seg)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)

                segmentContent
            }
            .background(CinemaTheme.obsidianBackground.ignoresSafeArea())
            .navigationBarHidden(true)
            .navigationDestination(isPresented: Binding(
                get: { selectedVod != nil },
                set: { if !$0 { selectedVod = nil } }
            )) {
                if let vod = selectedVod {
                    VodDetailView(vod: vod, site: appState.activeSite)
                }
            }
            .navigationDestination(isPresented: Binding(
                get: { selectedOfflineTarget != nil },
                set: { if !$0 { selectedOfflineTarget = nil } }
            )) {
                if let target = selectedOfflineTarget {
                    VodDetailView(
                        vod: target.vod,
                        site: appState.activeSite,
                        offlineOverrideURL: target.localURL,
                        offlineOverrideTitle: "\(target.episodeTitle)（离线）"
                    )
                }
            }
        }
        .onAppear {
            appState.refreshCacheMetrics()
        }
    }

    private var headerAndStatsCard: some View {
        let stats = appState.statsSnapshot
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("我的片库")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(CinemaTheme.primaryText)
                Spacer()
                if segment == .history && !appState.history.isEmpty {
                    Button("清空历史") {
                        appState.clearHistory()
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(CinemaTheme.dangerRed)
                } else if segment == .offline && !offlineManager.items.isEmpty {
                    Button("清空离线") {
                        offlineManager.deleteAllOfflineMedia()
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(CinemaTheme.dangerRed)
                }
            }

            HStack(spacing: 10) {
                statTile(title: "收藏", value: "\(stats.favoriteCount)", icon: "heart.fill")
                statTile(title: "观影时长", value: formatWatchedMinutes(stats.totalWatchedSeconds), icon: "clock.fill")
                statTile(title: "离线占用", value: CinemaTheme.formatByteSize(stats.offlineTotalBytes), icon: "internaldrive.fill")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }

    private func statTile(title: String, value: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.caption2)
                    .foregroundStyle(CinemaTheme.amberGold)
                Text(title)
                    .font(.caption2)
                    .foregroundStyle(CinemaTheme.secondaryText)
            }
            Text(value)
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(CinemaTheme.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .cinemaCard(cornerRadius: 10)
    }

    @ViewBuilder
    private var segmentContent: some View {
        switch segment {
        case .favorites:
            favoritesSection
        case .history:
            historySection
        case .offline:
            offlineSection
        }
    }

    @ViewBuilder
    private var favoritesSection: some View {
        if appState.favorites.isEmpty {
            emptyState(icon: "heart", title: "暂无收藏影片")
        } else {
            ScrollView {
                LazyVGrid(columns: posterColumns, spacing: 14) {
                    ForEach(appState.favorites) { fav in
                        VodPosterCard(item: fav.vod)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                selectedVod = fav.vod
                            }
                            .contextMenu {
                                Button(role: .destructive) {
                                    appState.toggleFavorite(fav.vod)
                                } label: {
                                    Label("取消收藏", systemImage: "heart.slash")
                                }
                            }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
    }

    @ViewBuilder
    private var historySection: some View {
        if appState.history.isEmpty {
            emptyState(icon: "clock", title: "暂无观影记录")
        } else {
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(appState.history) { record in
                        Button {
                            selectedVod = record.vod
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "play.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(CinemaTheme.amberGold)

                                VStack(alignment: .leading, spacing: 4) {
                                    Text(record.vod.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(CinemaTheme.primaryText)
                                        .lineLimit(1)
                                    HStack(spacing: 6) {
                                        Text(record.episodeName)
                                            .font(.caption)
                                            .foregroundStyle(CinemaTheme.amberGold)
                                        if record.positionSeconds > 0 {
                                            Text("观看到 \(CinemaTheme.formatTime(record.positionSeconds))")
                                                .font(.caption.monospacedDigit())
                                                .foregroundStyle(CinemaTheme.secondaryText)
                                        }
                                    }
                                    if record.durationSeconds > 0 {
                                        ProgressView(value: record.progressFraction)
                                            .tint(CinemaTheme.amberGold)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)

                                Button {
                                    appState.removeHistoryItem(id: record.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.caption)
                                        .foregroundStyle(CinemaTheme.secondaryText)
                                        .padding(6)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(12)
                            .cinemaCard(cornerRadius: 12)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
    }

    @ViewBuilder
    private var offlineSection: some View {
        if offlineManager.items.isEmpty {
            emptyState(icon: "arrow.down.circle", title: "暂无离线缓存影片")
        } else {
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(offlineManager.items) { item in
                        HStack(spacing: 12) {
                            Image(systemName: statusIcon(item.status))
                                .font(.title3)
                                .foregroundStyle(statusColor(item.status))
                                .frame(width: 28)

                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(item.vodTitle) · \(item.episodeName)")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(CinemaTheme.primaryText)
                                    .lineLimit(1)

                                HStack(spacing: 8) {
                                    Text(statusText(item))
                                        .font(.caption)
                                        .foregroundStyle(statusColor(item.status))
                                    if item.fileSizeBytes > 0 {
                                        Text(CinemaTheme.formatByteSize(item.fileSizeBytes))
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(CinemaTheme.secondaryText)
                                    }
                                }

                                if item.status == .downloading {
                                    ProgressView(value: item.progress)
                                        .tint(CinemaTheme.amberGold)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            if item.status == .completed,
                               let localURL = offlineManager.localPlayableURL(for: item) {
                                Button("播放") {
                                    let placeholderVod = VodItem(
                                        vodId: item.vodCompositeKey,
                                        siteKey: "offline",
                                        title: item.vodTitle,
                                        posterURL: item.posterURL
                                    )
                                    selectedOfflineTarget = OfflinePlaybackTarget(
                                        id: item.id,
                                        vod: placeholderVod,
                                        localURL: localURL,
                                        episodeTitle: item.episodeName
                                    )
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(CinemaTheme.obsidianBackground)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(CinemaTheme.amberGold)
                                .clipShape(Capsule())
                                .buttonStyle(.plain)
                            }

                            Button {
                                offlineManager.deleteItem(id: item.id)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.caption)
                                    .foregroundStyle(CinemaTheme.secondaryText)
                                    .padding(6)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(12)
                        .cinemaCard(cornerRadius: 12)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
    }

    private func emptyState(icon: String, title: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.largeTitle)
                .foregroundStyle(CinemaTheme.secondaryText)
            Text(title)
                .font(.subheadline)
                .foregroundStyle(CinemaTheme.secondaryText)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func statusIcon(_ status: OfflineDownloadStatus) -> String {
        switch status {
        case .completed: return "checkmark.circle.fill"
        case .downloading, .queued: return "arrow.down.circle.fill"
        case .paused: return "pause.circle.fill"
        case .failed: return "exclamationmark.circle.fill"
        }
    }

    private func statusColor(_ status: OfflineDownloadStatus) -> Color {
        switch status {
        case .completed: return CinemaTheme.amberGold
        case .downloading, .queued: return .white
        case .paused: return CinemaTheme.secondaryText
        case .failed: return CinemaTheme.dangerRed
        }
    }

    private func statusText(_ item: OfflineDownloadItem) -> String {
        switch item.status {
        case .completed: return "已完成"
        case .downloading: return String(format: "下载中 %.0f%%", item.progress * 100)
        case .queued: return "等待中"
        case .paused: return "已暂停"
        case .failed: return item.errorMessage ?? "下载失败"
        }
    }

    private func formatWatchedMinutes(_ seconds: Double) -> String {
        let mins = Int(seconds / 60)
        if mins < 60 {
            return "\(mins) 分钟"
        }
        return String(format: "%.1f 小时", Double(mins) / 60.0)
    }
}
