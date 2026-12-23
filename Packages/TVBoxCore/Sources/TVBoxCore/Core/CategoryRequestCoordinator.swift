import Foundation

/// Token tracking per-category request generation and active site scope to prevent cross-category or stale data bleed.
public struct CategoryRequestToken: Equatable, Hashable, Sendable {
    public let siteKey: String
    public let categoryId: String
    public let generation: UInt64

    public init(siteKey: String, categoryId: String, generation: UInt64) {
        self.siteKey = siteKey
        self.categoryId = categoryId
        self.generation = generation
    }
}

/// Manages per-category request sequence numbers and cancellation tokens.
/// Switching categories rapidly cancels previous in-flight work and rejects stale responses.
public final class CategoryRequestGate: @unchecked Sendable {
    private let lock = NSLock()
    private var activeSiteKey: String = ""
    private var activeCategoryId: String = ""
    private var generationByScope: [String: UInt64] = [:]
    private var tasksByScope: [String: Task<Void, Never>] = [:]

    public init() {}

    private func scopeKey(siteKey: String, categoryId: String) -> String {
        "\(siteKey)#\(categoryId)"
    }

    /// Marks the active site & category, cancels previous task for this category, and issues a monotonically increasing token.
    public func beginRequest(siteKey: String, categoryId: String) -> CategoryRequestToken {
        lock.lock()
        defer { lock.unlock() }

        if activeSiteKey != siteKey {
            // Switching sites cancels all stale category tasks immediately
            for task in tasksByScope.values {
                task.cancel()
            }
            tasksByScope.removeAll()
        }

        activeSiteKey = siteKey
        activeCategoryId = categoryId

        let key = scopeKey(siteKey: siteKey, categoryId: categoryId)
        tasksByScope[key]?.cancel()
        tasksByScope[key] = nil

        let nextGen = (generationByScope[key] ?? 0) + 1
        generationByScope[key] = nextGen
        return CategoryRequestToken(siteKey: siteKey, categoryId: categoryId, generation: nextGen)
    }

    public func registerTask(_ task: Task<Void, Never>, for token: CategoryRequestToken) {
        lock.lock()
        defer { lock.unlock() }
        let key = scopeKey(siteKey: token.siteKey, categoryId: token.categoryId)
        if generationByScope[key] == token.generation {
            tasksByScope[key] = task
        } else {
            task.cancel()
        }
    }

    /// Returns true ONLY if the token matches the latest generation for its category AND the active site.
    /// When `requireActiveCategory` is true, also verifies the user hasn't switched away to another category.
    public func isValid(_ token: CategoryRequestToken, requireActiveCategory: Bool = true) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard activeSiteKey == token.siteKey else { return false }
        if requireActiveCategory && activeCategoryId != token.categoryId {
            return false
        }
        let key = scopeKey(siteKey: token.siteKey, categoryId: token.categoryId)
        return generationByScope[key] == token.generation
    }

    public func cancelAll() {
        lock.lock()
        defer { lock.unlock() }
        for task in tasksByScope.values {
            task.cancel()
        }
        tasksByScope.removeAll()
        for key in generationByScope.keys {
            generationByScope[key] = (generationByScope[key] ?? 0) + 1
        }
    }
}
