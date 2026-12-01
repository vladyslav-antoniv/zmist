import Foundation
import Observation

/// What the spaces list shows: loading, a failure with "Try again", or rows.
public enum LoadState<Value: Sendable>: Sendable {
    case loading
    case failed(String)
    case loaded(Value)
}

/// Screen 3 «Spaces».
@MainActor
@Observable
public final class SpacesListModel {
    public private(set) var state: LoadState<[SpaceSummary]> = .loading
    public private(set) var lastActionError: String?

    private let store: any SpaceStore
    private var loadGeneration = 0

    public init(store: any SpaceStore) {
        self.store = store
    }

    /// Reloads the list. When two loads overlap, only the newest one lands.
    public func reload() async {
        loadGeneration += 1
        let generation = loadGeneration
        do {
            let summaries = try await store.spaceSummaries()
            guard generation == loadGeneration else { return }
            state = .loaded(summaries)
        } catch {
            guard generation == loadGeneration else { return }
            state = .failed(String(describing: error))
        }
    }

    @discardableResult
    public func createSpace(_ space: Space) async -> Space? {
        do {
            let inserted = try await store.insertSpace(space)
            lastActionError = nil
            await reload()
            return inserted
        } catch {
            lastActionError = String(describing: error)
            return nil
        }
    }

    public func deleteSpace(id: Int64) async {
        do {
            try await store.deleteSpace(id: id)
            lastActionError = nil
        } catch {
            lastActionError = String(describing: error)
        }
        await reload()
    }
}
