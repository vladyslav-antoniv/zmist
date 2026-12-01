/// File modes under the «reads in full» budget (1.0 spec §3.5).
///
/// Files the user switched keep their mode; the rest read in full while the
/// budget allows, in the order they were added. A file with no counted
/// weight yet is «searched»: nothing goes into the cache on a guess.
public enum FileModePlanner {
    public struct Candidate: Sendable, Equatable {
        public let fileId: Int64
        /// Enabled pages only; nil until counted.
        public let weight: Int?
        public let userChoice: FileMode?

        public init(fileId: Int64, weight: Int?, userChoice: FileMode?) {
            self.fileId = fileId
            self.weight = weight
            self.userChoice = userChoice
        }
    }

    public enum SwitchCheck: Sendable, Equatable {
        case fits
        /// Tokens the user must free (switch off pages or other files).
        case refused(needToFree: Int)
        case notCounted
    }

    /// Candidates in the order added.
    public static func plan(_ candidates: [Candidate], budget: Int) -> [Int64: FileMode] {
        var modes: [Int64: FileMode] = [:]
        var left = budget
        for candidate in candidates where candidate.userChoice == .readsInFull {
            modes[candidate.fileId] = .readsInFull
            left -= candidate.weight ?? 0
        }
        for candidate in candidates where candidate.userChoice != .readsInFull {
            if candidate.userChoice == .searched {
                modes[candidate.fileId] = .searched
            } else if let weight = candidate.weight, weight <= left {
                modes[candidate.fileId] = .readsInFull
                left -= weight
            } else {
                modes[candidate.fileId] = .searched
            }
        }
        return modes
    }

    /// Whether the user may switch a file to «reads in full».
    public static func checkSwitchToFull(_ fileId: Int64, candidates: [Candidate], budget: Int) -> SwitchCheck {
        guard let target = candidates.first(where: { $0.fileId == fileId }), let weight = target.weight else { return .notCounted }
        let current = plan(candidates, budget: budget)
        let taken = candidates.filter { $0.fileId != fileId && current[$0.fileId] == .readsInFull }.reduce(0) { $0 + ($1.weight ?? 0) }
        let left = budget - taken
        return weight <= left ? .fits : .refused(needToFree: weight - left)
    }

    /// How a file's weight compares to the budget, for screens and tests.
    public enum WeightClass: Sendable, Equatable {
        /// Fits next to others (under a fifth of the budget).
        case light
        /// Fits alone.
        case medium
        /// Larger than the whole budget: always «searched».
        case heavy
    }

    public static func weightClass(_ weight: Int) -> WeightClass {
        if weight > Budgets.readsInFullTokens { return .heavy }
        return weight * 5 <= Budgets.readsInFullTokens ? .light : .medium
    }
}
