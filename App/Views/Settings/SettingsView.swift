import SwiftUI
import UniformTypeIdentifiers
import TVBoxCore

struct SettingsView: View {
    @EnvironmentObject private var appState: AppState

    @State private var showImportSubscriptionSheet = false
    @State private var showCustomLiveSheet = false
    @State private var showFileImporter = false

    @State private var importURLInput = ""
    @State private var importNameInput = ""
    @State private var importRawJSONInput = ""
    @State private var isImporting = false
    @State private var importError: String?

    @State private var customLiveDraft = ""
    @State private var statusBanner: String?

    var body: some View {
        NavigationStack {
            List {
                subscriptionSection
                siteSelectionSection
                customLiveSection
                playbackPreferencesSection
                storageSection
            }
            .scrollContentBackground(.hidden)
            .background(CinemaTheme.obsidianBackground.ignoresSafeArea())
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.large)
            .overlay(alignment: .bottom) {
                if let banner = statusBanner {
                    Text(banner)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(CinemaTheme.obsidianBackground)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(CinemaTheme.amberGold)
                        .clipShape(Capsule())
                        .padding(.bottom, 16)
                }
            }
            .sheet(isPresented: $showImportSubscriptionSheet) {
                importSubscriptionSheet
                    .preferredColorScheme(.dark)
            }
            .sheet(isPresented: $showCustomLiveSheet) {
                customLiveEditorSheet
                    .preferredColorScheme(.dark)
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.json, .plainText],
                allowsMultipleSelection: false
            ) { result in
                handleLocalSubscriptionFile(result)
            }
            .onAppear {
                appState.refreshCacheMetrics()
            }
        }
    }

    // MARK: - Subscription Section

    private var subscriptionSection: some View {
        Section {
            ForEach(appState.config.subscriptions) { sub in
                let isActive = sub.id == appState.activeSubscription.id
                Button {
                    appState.selectSubscription(sub)
                    showBanner("已切换订阅「\(sub.name)」，首页与直播已立即刷新")
                } label: {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(sub.name)
                                .font(.subheadline.weight(isActive ? .bold : .medium))
                                .foregroundStyle(isActive ? CinemaTheme.amberGold : CinemaTheme.primaryText)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Text("\(sub.sites.count) 个兼容站点 · \(sub.lives.count) 个直播源")
                                .font(.caption2)
                                .foregroundStyle(CinemaTheme.secondaryText)
                        }
                        Spacer(minLength: 8)
                        if isActive {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(CinemaTheme.amberGold)
                        }
                    }
                }
                .swipeActions(edge: .trailing) {
                    if !sub.isBuiltin {
                        Button(role: .destructive) {
                            appState.removeSubscription(sub)
                            showBanner("已删除订阅，已切换并刷新")
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
                .listRowBackground(CinemaTheme.cardSurface)
            }

            Button {
                importURLInput = ""
                importNameInput = ""
                importRawJSONInput = ""
                importError = nil
                showImportSubscriptionSheet = true
            } label: {
                Label("导入网络 / JSON 订阅配置", systemImage: "plus.circle.fill")
                    .foregroundStyle(CinemaTheme.amberGold)
            }
            .listRowBackground(CinemaTheme.cardSurface)

            Button {
                showFileImporter = true
            } label: {
                Label("从本地文件导入订阅 (.json)", systemImage: "doc.badge.plus")
                    .foregroundStyle(CinemaTheme.primaryText)
            }
            .listRowBackground(CinemaTheme.cardSurface)
        } header: {
            Text("订阅源管理")
        }
    }

    // MARK: - Active Site Quick Switch

    private var siteSelectionSection: some View {
        Section {
            ForEach(appState.availableSites) { site in
                let active = site.key == appState.activeSite.key
                Button {
                    appState.selectSite(site)
                    showBanner("已切换站点「\(site.name)」，首页已立即刷新")
                } label: {
                    HStack {
                        Text(site.name)
                            .font(.subheadline.weight(active ? .semibold : .regular))
                            .foregroundStyle(active ? CinemaTheme.amberGold : CinemaTheme.primaryText)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 8)
                        if active {
                            Image(systemName: "checkmark")
                                .foregroundStyle(CinemaTheme.amberGold)
                        }
                    }
                }
                .listRowBackground(CinemaTheme.cardSurface)
            }
        } header: {
            Text("当前订阅站点（点击原地切换）")
        }
    }

    // MARK: - Custom Live Source (Always Overrides, Clears Back to Subscription)

    private var customLiveSection: some View {
        Section {
            Button {
                customLiveDraft = appState.config.customLiveSource
                showCustomLiveSheet = true
            } label: {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text("自定义直播源")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(CinemaTheme.primaryText)
                            if appState.isUsingCustomLiveSource {
                                Text("已生效")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(CinemaTheme.obsidianBackground)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(CinemaTheme.amberGold)
                                    .clipShape(Capsule())
                            }
                        }
                        Text(appState.isUsingCustomLiveSource ? appState.config.customLiveSource : "未设置（当前跟随订阅直播源）")
                            .font(.caption)
                            .foregroundStyle(CinemaTheme.secondaryText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(CinemaTheme.secondaryText)
                }
            }
            .listRowBackground(CinemaTheme.cardSurface)

            if appState.isUsingCustomLiveSource {
                Button(role: .destructive) {
                    appState.updateCustomLiveSource("")
                    showBanner("已清空自定义直播源，已回退跟随订阅并刷新")
                } label: {
                    Label("清空并回退跟随订阅", systemImage: "arrow.uturn.backward")
                }
                .listRowBackground(CinemaTheme.cardSurface)
            }
        } header: {
            Text("直播源配置")
        } footer: {
            Text("支持 M3U / M3U8 / TXT / JSON 链接或文本，独立生效且优先级高于订阅配置；清空后自动回退跟随当前订阅。")
        }
    }

    // MARK: - Playback Preferences (Strictly Two Non-Stretching Modes Only)

    private var playbackPreferencesSection: some View {
        Section {
            Picker("默认画面比例", selection: Binding(
                get: { appState.config.defaultAspectMode },
                set: { appState.updateDefaultAspectMode($0) }
            )) {
                ForEach(AspectRatioMode.allCases) { mode in
                    Text(mode.displayTitle).tag(mode)
                }
            }
            .listRowBackground(CinemaTheme.cardSurface)

            Picker("默认播放内核", selection: Binding(
                get: { appState.config.enginePreference },
                set: { appState.updateEnginePreference($0) }
            )) {
                ForEach(PlayerEnginePreference.allCases) { pref in
                    Text(pref.displayTitle).tag(pref)
                }
            }
            .listRowBackground(CinemaTheme.cardSurface)
        } header: {
            Text("播放器偏好")
        }
    }

    // MARK: - Storage & Cache

    private var storageSection: some View {
        Section {
            HStack {
                Text("离线视频占用")
                Spacer()
                Text(CinemaTheme.formatByteSize(appState.statsSnapshot.offlineTotalBytes))
                    .foregroundStyle(CinemaTheme.secondaryText)
                    .monospacedDigit()
            }
            .listRowBackground(CinemaTheme.cardSurface)

            HStack {
                Text("网络与图片缓存")
                Spacer()
                Text(CinemaTheme.formatByteSize(appState.networkCacheBytes))
                    .foregroundStyle(CinemaTheme.secondaryText)
                    .monospacedDigit()
            }
            .listRowBackground(CinemaTheme.cardSurface)

            Button {
                appState.clearNetworkCache()
                showBanner("已清理网络缓存")
            } label: {
                Label("清理网络缓存", systemImage: "trash")
                    .foregroundStyle(CinemaTheme.amberGold)
            }
            .listRowBackground(CinemaTheme.cardSurface)
        } header: {
            Text("存储与缓存")
        }
    }

    // MARK: - Import Subscription Sheet

    private var importSubscriptionSheet: some View {
        NavigationStack {
            Form {
                Section("订阅名称（可选）") {
                    TextField("例如：主力影院源", text: $importNameInput)
                        .listRowBackground(CinemaTheme.cardSurface)
                }

                Section("网络订阅 URL") {
                    TextField("https://example.com/tvbox.json", text: $importURLInput)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .listRowBackground(CinemaTheme.cardSurface)
                }

                Section("或直接粘贴订阅配置 JSON") {
                    TextEditor(text: $importRawJSONInput)
                        .frame(minHeight: 130)
                        .font(.caption.monospaced())
                        .listRowBackground(CinemaTheme.cardSurface)
                }

                if let err = importError {
                    Section {
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(CinemaTheme.dangerRed)
                    }
                    .listRowBackground(CinemaTheme.cardSurface)
                }
            }
            .scrollContentBackground(.hidden)
            .background(CinemaTheme.obsidianBackground)
            .navigationTitle("导入订阅配置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { showImportSubscriptionSheet = false }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(isImporting ? "导入中…" : "保存并启用") {
                        Task { await performSubscriptionImport() }
                    }
                    .disabled(isImporting)
                    .foregroundStyle(CinemaTheme.amberGold)
                }
            }
        }
    }

    // MARK: - Custom Live Source Editor Sheet

    private var customLiveEditorSheet: some View {
        NavigationStack {
            Form {
                Section("直播源链接（M3U / M3U8 / TXT / JSON）或直接粘贴清单内容") {
                    TextEditor(text: $customLiveDraft)
                        .frame(minHeight: 180)
                        .font(.caption.monospaced())
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .listRowBackground(CinemaTheme.cardSurface)
                }

                Section {
                    Button(role: .destructive) {
                        customLiveDraft = ""
                        appState.updateCustomLiveSource("")
                        showCustomLiveSheet = false
                        showBanner("已清空自定义直播源，已回退跟随订阅并刷新")
                    } label: {
                        Text("清空并回退跟随订阅")
                    }
                    .listRowBackground(CinemaTheme.cardSurface)
                }
            }
            .scrollContentBackground(.hidden)
            .background(CinemaTheme.obsidianBackground)
            .navigationTitle("自定义直播源")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { showCustomLiveSheet = false }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存并生效") {
                        appState.updateCustomLiveSource(customLiveDraft)
                        showCustomLiveSheet = false
                        let msg = customLiveDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? "已回退跟随订阅，直播页已刷新"
                            : "自定义直播源已保存，直播页已立即刷新"
                        showBanner(msg)
                    }
                    .foregroundStyle(CinemaTheme.amberGold)
                }
            }
        }
    }

    // MARK: - Actions

    private func performSubscriptionImport() async {
        let urlTrimmed = importURLInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawTrimmed = importRawJSONInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let nameTrimmed = importNameInput.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !urlTrimmed.isEmpty || !rawTrimmed.isEmpty else {
            importError = "请输入订阅链接或粘贴 JSON 配置内容"
            return
        }

        isImporting = true
        importError = nil
        defer { isImporting = false }

        do {
            let subscription: SubscriptionSource
            if !rawTrimmed.isEmpty {
                subscription = try ContentRepository.shared.parseSubscriptionText(
                    rawTrimmed,
                    sourceURL: urlTrimmed.isEmpty ? "local://inline" : urlTrimmed,
                    customName: nameTrimmed.isEmpty ? nil : nameTrimmed
                )
            } else {
                subscription = try await ContentRepository.shared.importSubscription(
                    from: urlTrimmed,
                    customName: nameTrimmed.isEmpty ? nil : nameTrimmed
                )
            }
            appState.addAndActivateSubscription(subscription)
            showImportSubscriptionSheet = false
            showBanner("已导入「\(subscription.name)」，首页与直播已立即生效")
        } catch {
            importError = error.localizedDescription
        }
    }

    private func handleLocalSubscriptionFile(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            showBanner("读取文件失败：\(error.localizedDescription)")
        case .success(let urls):
            guard let fileURL = urls.first else { return }
            let access = fileURL.startAccessingSecurityScopedResource()
            defer {
                if access { fileURL.stopAccessingSecurityScopedResource() }
            }
            do {
                let raw = try String(contentsOf: fileURL, encoding: .utf8)
                let sub = try ContentRepository.shared.parseSubscriptionText(
                    raw,
                    sourceURL: "local://\(fileURL.lastPathComponent)",
                    customName: fileURL.deletingPathExtension().lastPathComponent
                )
                appState.addAndActivateSubscription(sub)
                showBanner("已导入本地订阅「\(sub.name)」，已原地生效")
            } catch {
                showBanner("解析失败：\(error.localizedDescription)")
            }
        }
    }

    private func showBanner(_ text: String) {
        withAnimation(.easeInOut(duration: 0.2)) {
            statusBanner = text
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) {
            withAnimation(.easeInOut(duration: 0.2)) {
                if statusBanner == text {
                    statusBanner = nil
                }
            }
        }
    }
}
