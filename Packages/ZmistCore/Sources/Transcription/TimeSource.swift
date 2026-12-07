/// Time for code that waits: the real clock in the app, a manual one in tests.
public protocol TimeSource: Sendable {
    /// Time since an arbitrary fixed start.
    func now() -> Duration
    func sleep(for duration: Duration) async throws
}

public struct ContinuousTimeSource: TimeSource {
    private let start = ContinuousClock.now

    public init() {}

    public func now() -> Duration { ContinuousClock.now - start }

    public func sleep(for duration: Duration) async throws {
        try await Task.sleep(for: duration)
    }
}
