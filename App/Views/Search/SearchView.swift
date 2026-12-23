import SwiftUI
import TVBoxCore

struct SearchView: View {
    @EnvironmentObject private var appState: AppState
    @StateObject private var viewModel = SearchViewModel()
    @State private var selectedVod: VodItem?
    @FocusState private var isSearchFieldFocused: Bool

    private let quickTags = ["4K", "1080P", "科幻", "动漫", "多音轨", "DASH"]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                searchHeaderBar
                contentBody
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
        }
        // Returning from detail view must NEVER leave a stale spinner running
        .onAppear {
            if !viewModel.isLoading {
                return
            }
            viewModel.cancelAndResetLoading()
        }
        .onDisappear {
            // Cancel in-flight request cleanly when navigating away
            if viewModel.isLoading {
                viewModel.cancelAndResetLoading()
            }
        }
        .onChange(of: appState.homeRefreshRevision) { _ in
            if viewModel.hasSearched && !viewModel.query.isEmpty {
                triggerSearch()
            }
        }
    }

    private var searchHeaderBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(CinemaTheme.secondaryText)

                    TextField("搜索片名、清晰度、类型或演员…", text: $viewModel.query)
                        .foregroundStyle(CinemaTheme.primaryText)
                        .submitLabel(.search)
                        .focused($isSearchFieldFocused)
                        .onSubmit {
                            triggerSearch()
                        }

                    if !viewModel.query.isEmpty {
                        Button {
                            viewModel.clearSearch()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(CinemaTheme.secondaryText)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(CinemaTheme.cardSurface)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(isSearchFieldFocused ? CinemaTheme.amberGold.opacity(0.6) : CinemaTheme.subtleBorder, lineWidth: 1)
                )

                Button("搜索") {
                    isSearchFieldFocused = false
                    triggerSearch()
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(CinemaTheme.obsidianBackground)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(CinemaTheme.amberGold)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .fixedSize()
            }

            HStack(spacing: 6) {
                Text("当前检索站点：")
                    .font(.caption2)
                    .foregroundStyle(CinemaTheme.secondaryText)
                Text(appState.activeSite.name)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(CinemaTheme.amberGold)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var contentBody: some View {
        if viewModel.isLoading {
            VStack(spacing: 12) {
                ProgressView()
                    .tint(CinemaTheme.amberGold)
                Text("正在检索片源…")
                    .font(.caption)
                    .foregroundStyle(CinemaTheme.secondaryText)
                Button("取消") {
                    viewModel.cancelAndResetLoading()
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(CinemaTheme.amberGold)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let err = viewModel.errorMessage {
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.magnifyingglass")
                    .font(.largeTitle)
                    .foregroundStyle(CinemaTheme.amberGold)
                Text(err)
                    .font(.subheadline)
                    .foregroundStyle(CinemaTheme.secondaryText)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                Button("重试") {
                    triggerSearch()
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(CinemaTheme.obsidianBackground)
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
                .background(CinemaTheme.amberGold)
                .clipShape(Capsule())
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if viewModel.hasSearched {
            if viewModel.results.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "film.stack")
                        .font(.largeTitle)
                        .foregroundStyle(CinemaTheme.secondaryText)
                    Text("未找到与「\(viewModel.query)」相关的影片")
                        .font(.subheadline)
                        .foregroundStyle(CinemaTheme.secondaryText)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(viewModel.results, id: \.id) { vod in
                            Button {
                                isSearchFieldFocused = false
                                viewModel.cancelAndResetLoading()
                                selectedVod = vod
                            } label: {
                                searchResultRow(vod)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                }
            }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("快捷筛选词")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(CinemaTheme.primaryText)

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 8)], spacing: 8) {
                            ForEach(quickTags, id: \.self) { tag in
                                Button {
                                    viewModel.query = tag
                                    isSearchFieldFocused = false
                                    triggerSearch()
                                } label: {
                                    Text(tag)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(CinemaTheme.amberGold)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 8)
                                        .background(CinemaTheme.amberGoldSoft)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    if !appState.config.searchHistory.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("搜索历史")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(CinemaTheme.primaryText)
                                Spacer()
                                Button("清空") {
                                    appState.clearSearchHistory()
                                }
                                .font(.caption)
                                .foregroundStyle(CinemaTheme.secondaryText)
                            }

                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), spacing: 8)], spacing: 8) {
                                ForEach(appState.config.searchHistory, id: \.self) { keyword in
                                    Button {
                                        viewModel.query = keyword
                                        isSearchFieldFocused = false
                                        triggerSearch()
                                    } label: {
                                        Text(keyword)
                                            .font(.caption)
                                            .foregroundStyle(CinemaTheme.primaryText)
                                            .lineLimit(1)
                                            .frame(maxWidth: .infinity)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 8)
                                            .background(CinemaTheme.cardSurface)
                                            .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
                .padding(16)
            }
        }
    }

    private func searchResultRow(_ vod: VodItem) -> some View {
        HStack(spacing: 12) {
            VodPosterCard(item: VodItem(
                vodId: vod.vodId,
                siteKey: vod.siteKey,
                title: "",
                posterURL: vod.posterURL,
                remarks: "",
                qualityBadge: vod.displayBadge,
                categoryId: vod.categoryId,
                categoryName: vod.categoryName
            ))
            .frame(width: 72)

            VStack(alignment: .leading, spacing: 5) {
                Text(vod.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(CinemaTheme.primaryText)
                    .lineLimit(2)

                let tags = [vod.displayBadge, vod.categoryName, vod.year, vod.area]
                    .filter { !$0.isEmpty }
                    .joined(separator: " · ")
                if !tags.isEmpty {
                    Text(tags)
                        .font(.caption)
                        .foregroundStyle(CinemaTheme.amberGold)
                        .lineLimit(1)
                }

                if !vod.genre.isEmpty {
                    Text(vod.genre)
                        .font(.caption2)
                        .foregroundStyle(CinemaTheme.secondaryText)
                        .lineLimit(1)
                }

                if !vod.actors.isEmpty {
                    Text("主演：\(vod.actors)")
                        .font(.caption2)
                        .foregroundStyle(CinemaTheme.secondaryText)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(CinemaTheme.secondaryText)
        }
        .padding(10)
        .cinemaCard(cornerRadius: 12)
    }

    private func triggerSearch() {
        viewModel.executeSearch(site: appState.activeSite) { keyword in
            appState.recordSearchKeyword(keyword)
        }
    }
}
