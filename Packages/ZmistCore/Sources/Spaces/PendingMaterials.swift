import Foundation
import Observation

/// Adds one material to its owner: the ingestion pipeline in the app.
public protocol MaterialAdding: Sendable {
    func add(_ source: MaterialSource, owner: MaterialOwner) async throws -> AddOutcome
}

extension IngestionPipeline: MaterialAdding {}

/// Files and pasted text picked on screen 5 «New conversation» before the
/// conversation exists. They join it when recording starts and from then
/// on follow 1.0 spec §3.9 «A file added during a call».
@MainActor
@Observable
public final class PendingMaterials {
    public struct Item: Identifiable, Equatable, Sendable {
        public let id = UUID()
        public let source: MaterialSource
    }

    public private(set) var items: [Item] = []
    /// Why the last pick was not taken: an unsupported format, or picked twice.
    public private(set) var refusal: String?

    public init() {}

    public var sources: [MaterialSource] { items.map(\.source) }

    public func add(_ sources: [MaterialSource]) {
        refusal = nil
        for source in sources {
            if items.contains(where: { $0.source == source }) {
                refusal = String(localized: "Already added")
                continue
            }
            if case .file(let url) = source {
                do {
                    _ = try FormatRegistry.format(of: url)
                } catch {
                    refusal = IngestionPipeline.describe(error)
                    continue
                }
            }
            items.append(Item(source: source))
        }
    }

    public func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
    }

    public func clear() {
        items.removeAll()
        refusal = nil
    }
}
