import Foundation
import TVBoxCore

@MainActor
final class SearchViewModel: ObservableObject {
    @Published var query: String = ""
    @Published private(set) var results: [VodItem] = []
    @Published private(set) var isLoading: Bool = false
    @Published private(set) var hasSearched: Bool = false
    @Published private(set) var errorMessage: String? = nil

    private let repository = ContentRepository.shared
    private var activeTask: Task<Void, Never>?
    private var searchGeneration: UInt64 = 0

    func executeSearch(site: SiteConfig, onRecordKeyword: ((String) -> Void)? = nil) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        activeTask?.cancel()
        activeTask = nil

        guard !trimmed.isEmpty else {
            isLoading = false
            hasSearched = false
            errorMessage = nil
            results = []
            return
        }

        onRecordKeyword?(trimmed)
        searchGeneration &+= 1
        let gen = searchGeneration

        isLoading = true
        hasSearched = true
        errorMessage = nil

        activeTask = Task { [weak self] in
            guard let self else { return }
            // Guaranteed cleanup so spinner NEVER sticks on cancel, error, or navigation return
            defer {
                if self.searchGeneration == gen {
                    self.isLoading = false
                }
            }

            do {
                let items = try await self.repository.search(site: site, query: trimmed)
                guard !Task.isCancelled, self.searchGeneration == gen else { return }
                self.results = items
                self.errorMessage = nil
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, self.searchGeneration == gen else { return }
                self.results = []
                self.errorMessage = error.localizedDescription
            }
        }
    }

    func cancelAndResetLoading() {
        activeTask?.cancel()
        activeTask = nil
        searchGeneration &+= 1
        isLoading = false
    }

    func clearSearch() {
        cancelAndResetLoading()
        query = ""
        results = []
        hasSearched = false
        errorMessage = nil
    }
}
