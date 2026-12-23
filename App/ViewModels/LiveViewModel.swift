import Foundation
import TVBoxCore

@MainActor
final class LiveViewModel: ObservableObject {
    @Published private(set) var groups: [String] = []
    @Published private(set) var channels: [LiveChannel] = []
    @Published private(set) var selectedGroup: String = ""
    @Published private(set) var selectedChannelId: String? = nil
    @Published private(set) var selectedLineIndex: Int = 0
    @Published private(set) var sourceLabel: String = "精选公开直播"
    @Published private(set) var isCustomSource: Bool = false
    @Published private(set) var epgURLs: [String] = []
    @Published private(set) var currentProgramTitle: String? = nil
    @Published private(set) var isLoading: Bool = false
    @Published private(set) var errorMessage: String? = nil

    private let repository = LiveRepository.shared
    private var loadTask: Task<Void, Never>?
    private var epgTask: Task<Void, Never>?
    private var loadGeneration: UInt64 = 0

    var filteredChannels: [LiveChannel] {
        guard !selectedGroup.isEmpty else { return channels }
        return channels.filter { $0.group == selectedGroup }
    }

    var activeChannel: LiveChannel? {
        guard let id = selectedChannelId else { return nil }
        return channels.first(where: { $0.id == id })
    }

    var activeLine: LiveLine? {
        guard let ch = activeChannel, !ch.lines.isEmpty else { return nil }
        let idx = min(max(0, selectedLineIndex), ch.lines.count - 1)
        return ch.lines[idx]
    }

    func loadPlaylist(
        customLiveSource: String,
        subscriptionLives: [LiveSourceDescriptor],
        autoPlayHandler: @escaping (LiveChannel, LiveLine) -> Void
    ) {
        loadTask?.cancel()
        epgTask?.cancel()
        loadGeneration &+= 1
        let gen = loadGeneration

        isLoading = true
        errorMessage = nil

        loadTask = Task { [weak self] in
            guard let self else { return }
            defer {
                if self.loadGeneration == gen {
                    self.isLoading = false
                }
            }

            do {
                let payload = try await self.repository.loadLivePlaylist(
                    customLiveSource: customLiveSource,
                    subscriptionLives: subscriptionLives
                )
                guard !Task.isCancelled, self.loadGeneration == gen else { return }

                self.sourceLabel = payload.sourceLabel
                self.isCustomSource = payload.isCustomSource
                self.groups = payload.result.groups
                self.channels = payload.result.channels
                self.epgURLs = payload.result.epgURLs
                self.selectedGroup = payload.result.groups.first ?? ""
                self.errorMessage = nil

                if let first = payload.result.channels.first, let firstLine = first.lines.first {
                    self.selectedChannelId = first.id
                    self.selectedLineIndex = 0
                    autoPlayHandler(first, firstLine)
                    self.refreshEPG(for: first)
                } else {
                    self.selectedChannelId = nil
                    self.currentProgramTitle = nil
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, self.loadGeneration == gen else { return }
                self.errorMessage = error.localizedDescription
            }
        }
    }

    func selectGroup(_ group: String) {
        selectedGroup = group
    }

    func selectChannel(_ channel: LiveChannel, playHandler: (LiveChannel, LiveLine) -> Void) {
        selectedChannelId = channel.id
        selectedLineIndex = 0
        if let line = channel.lines.first {
            playHandler(channel, line)
        }
        refreshEPG(for: channel)
    }

    func selectLine(index: Int, playHandler: (LiveChannel, LiveLine) -> Void) {
        guard let ch = activeChannel, index >= 0, index < ch.lines.count else { return }
        selectedLineIndex = index
        playHandler(ch, ch.lines[index])
    }

    func switchNextLine(playHandler: (LiveChannel, LiveLine) -> Void) {
        guard let ch = activeChannel, ch.lines.count > 1 else { return }
        let next = (selectedLineIndex + 1) % ch.lines.count
        selectLine(index: next, playHandler: playHandler)
    }

    private func refreshEPG(for channel: LiveChannel) {
        epgTask?.cancel()
        currentProgramTitle = nil
        guard let template = epgURLs.first, !template.isEmpty else { return }

        let chName = channel.tvgName ?? channel.name
        epgTask = Task { [weak self] in
            guard let self else { return }
            let program = await self.repository.fetchCurrentProgramTitle(
                epgURLTemplate: template,
                channelName: chName
            )
            guard !Task.isCancelled else { return }
            self.currentProgramTitle = program
        }
    }
}
