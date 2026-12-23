import SwiftUI
import TVBoxCore

struct HomeView: View {
    @EnvironmentObject private var appState: AppState
    @StateObject private var viewModel = HomeViewModel()
    @State private var showSitePicker = false
    @State private var showFilterPanel = false
    @State private var selectedVod: VodItem?

    private let gridColumns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                topHeaderBar
                categoryBar
                if showFilterPanel && !viewModel.activeFilterGroups.isEmpty {
                    filterPanel
                }
                contentArea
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
            .sheet(isPresented: $showSitePicker) {
                sitePickerSheet
                    .presentationDetents([.medium, .large])
                    .preferredColorScheme(.dark)
            }
        }
        .onAppear {
            viewModel.loadForSite(appState.activeSite, forceReload: false)
        }
        // Mandatory: switching site or subscription refreshes Home IN PLACE immediately
        .onChange(of: appState.homeRefreshRevision) { _ in
            showFilterPanel = false
            viewModel.loadForSite(appState.activeSite, forceReload: true)
        }
    }

    // MARK: - Elastic-Truncating Top Bar (Long site/subscription names NEVER crowd right buttons)

    private var topHeaderBar: some View {
        HStack(spacing: 10) {
            Button {
                showSitePicker = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "film.fill")
                        .font(.subheadline)
                        .foregroundStyle(CinemaTheme.amberGold)
                        .fixedSize()
                    VStack(alignment: .leading, spacing: 1) {
                        Text(appState.activeSite.name)
                            .font(.headline.weight(.bold))
                            .foregroundStyle(CinemaTheme.primaryText)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Text(appState.activeSubscription.name)
                            .font(.caption2)
                            .foregroundStyle(CinemaTheme.secondaryText)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(CinemaTheme.amberGold)
                        .fixedSize()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .layoutPriority(-1)

            HStack(spacing: 8) {
                if !viewModel.activeFilterGroups.isEmpty {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showFilterPanel.toggle()
                        }
                    } label: {
                        Image(systemName: showFilterPanel ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                            .font(.title3)
                            .foregroundStyle(hasActiveFilters ? CinemaTheme.amberGold : CinemaTheme.primaryText)
                            .frame(width: 34, height: 34)
                    }
                }

                Button {
                    viewModel.loadForSite(appState.activeSite, forceReload: true)
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(CinemaTheme.primaryText)
                        .frame(width: 34, height: 34)
                        .background(CinemaTheme.cardSurface)
                        .clipShape(Circle())
                }
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(CinemaTheme.obsidianBackground)
    }

    private var hasActiveFilters: Bool {
        !viewModel.activeFeed.selectedFilters.isEmpty
    }

    // MARK: - Category Tab Strip

    private var categoryBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(viewModel.categories) { cat in
                    let active = cat.id == viewModel.activeCategoryId
                    Button {
                        viewModel.selectCategory(cat.id, site: appState.activeSite)
                    } label: {
                        Text(cat.name)
                            .font(.subheadline.weight(active ? .bold : .medium))
                            .foregroundStyle(active ? CinemaTheme.obsidianBackground : CinemaTheme.secondaryText)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(active ? CinemaTheme.amberGold : CinemaTheme.cardSurface)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 10)
        }
        .background(CinemaTheme.obsidianBackground)
    }

    // MARK: - Filter Panel

    private var filterPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(viewModel.activeFilterGroups) { group in
                HStack(spacing: 8) {
                    Text(group.name)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(CinemaTheme.secondaryText)
                        .frame(width: 44, alignment: .leading)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(group.options) { opt in
                                let currentVal = viewModel.activeFeed.selectedFilters[group.key] ?? ""
                                let active = currentVal == opt.value
                                Button {
                                    viewModel.applyFilter(key: group.key, value: opt.value, site: appState.activeSite)
                                } label: {
                                    Text(opt.label)
                                        .font(.caption.weight(active ? .semibold : .regular))
                                        .foregroundStyle(active ? CinemaTheme.obsidianBackground : CinemaTheme.primaryText)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(active ? CinemaTheme.amberGold : CinemaTheme.elevatedSurface)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(CinemaTheme.cardSurface)
        .overlay(alignment: .bottom) {
            Rectangle().fill(CinemaTheme.subtleBorder).frame(height: 1)
        }
    }

    // MARK: - Main Grid Content (Per-Category Scroll Restoration + Composite Unique Keys)

    @ViewBuilder
    private var contentArea: some View {
        let feed = viewModel.activeFeed
        if viewModel.isLoadingHome || (feed.isLoading && feed.items.isEmpty) {
            VStack(spacing: 12) {
                ProgressView()
                    .tint(CinemaTheme.amberGold)
                Text("正在加载片库…")
                    .font(.caption)
                    .foregroundStyle(CinemaTheme.secondaryText)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let err = viewModel.homeError ?? feed.errorMessage, feed.items.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.largeTitle)
                    .foregroundStyle(CinemaTheme.amberGold)
                Text(err)
                    .font(.subheadline)
                    .foregroundStyle(CinemaTheme.secondaryText)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
                Button("点击重试") {
                    viewModel.retryActiveCategory(site: appState.activeSite)
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(CinemaTheme.obsidianBackground)
                .padding(.horizontal, 20)
                .padding(.vertical, 9)
                .background(CinemaTheme.amberGold)
                .clipShape(Capsule())
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if feed.items.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "film")
                    .font(.largeTitle)
                    .foregroundStyle(CinemaTheme.secondaryText)
                Text("当前分类暂无影片")
                    .font(.subheadline)
                    .foregroundStyle(CinemaTheme.secondaryText)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVGrid(columns: gridColumns, spacing: 14) {
                        ForEach(feed.items, id: \.id) { item in
                            VodPosterCard(item: item)
                                .id(item.id)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    selectedVod = item
                                }
                                .onAppear {
                                    viewModel.saveScrollAnchor(itemId: item.id, for: viewModel.activeCategoryId)
                                    viewModel.loadMoreIfNeeded(currentItem: item, site: appState.activeSite)
                                }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 24)

                    if feed.isLoadingMore {
                        HStack(spacing: 8) {
                            ProgressView()
                                .tint(CinemaTheme.amberGold)
                            Text("正在加载更多…")
                                .font(.caption)
                                .foregroundStyle(CinemaTheme.secondaryText)
                        }
                        .padding(.bottom, 24)
                    }
                }
                .id(viewModel.activeCategoryId)
                .onAppear {
                    if let anchor = viewModel.activeFeed.lastVisibleItemId {
                        proxy.scrollTo(anchor, anchor: .center)
                    }
                }
            }
        }
    }

    // MARK: - Site Picker Sheet

    private var sitePickerSheet: some View {
        NavigationStack {
            List {
                Section("当前订阅：\(appState.activeSubscription.name)") {
                    ForEach(appState.availableSites) { site in
                        let active = site.key == appState.activeSite.key
                        Button {
                            appState.selectSite(site)
                            showSitePicker = false
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(site.name)
                                        .font(.subheadline.weight(active ? .bold : .regular))
                                        .foregroundStyle(active ? CinemaTheme.amberGold : CinemaTheme.primaryText)
                                        .lineLimit(1)
                                    Text(siteTypeLabel(site.type))
                                        .font(.caption2)
                                        .foregroundStyle(CinemaTheme.secondaryText)
                                }
                                Spacer()
                                if active {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(CinemaTheme.amberGold)
                                }
                            }
                        }
                        .listRowBackground(CinemaTheme.cardSurface)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(CinemaTheme.obsidianBackground)
            .navigationTitle("切换站点")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { showSitePicker = false }
                        .foregroundStyle(CinemaTheme.amberGold)
                }
            }
        }
    }

    private func siteTypeLabel(_ type: SiteSourceType) -> String {
        switch type {
        case .builtin: return "内置公开源"
        case .jsonCMS: return "CMS JSON 接口"
        case .xmlCMS: return "CMS XML 接口"
        case .remoteAPI: return "Remote 接口"
        case .unsupported: return "不支持"
        }
    }
}
