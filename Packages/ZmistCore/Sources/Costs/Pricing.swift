/// Every price Zmist knows, as read on 2026-12-01 (1.0 spec §7.1 «Prices»).
/// No price appears anywhere else in the code.
public enum Pricing {
    /// Per-token rates in nanodollars. $0.10 per million tokens = 100.
    public struct TokenRates: Sendable, Hashable {
        public let input: Int64
        public let cacheWrite5m: Int64
        public let cacheWrite1h: Int64
        public let cacheRead: Int64
        public let output: Int64
    }

    /// A Haiku prompt above this many tokens (cache reads included) is
    /// priced at the long-prompt rate, 5× the base.
    public static let haikuLongPromptThreshold = 100_000

    static let haikuBase = TokenRates(input: 100, cacheWrite5m: 125, cacheWrite1h: 200, cacheRead: 10, output: 500)
    static let haikuLong = TokenRates(input: 500, cacheWrite5m: 625, cacheWrite1h: 1_000, cacheRead: 50, output: 2_500)
    static let sonnet = TokenRates(input: 2_000, cacheWrite5m: 2_500, cacheWrite1h: 4_000, cacheRead: 100, output: 10_000)
    static let opus = TokenRates(input: 4_000, cacheWrite5m: 5_000, cacheWrite1h: 8_000, cacheRead: 200, output: 20_000)

    /// Soniox `stt-rt-v6`, per hour of audio per stream.
    public static let sonioxPerStreamHour = Money(nanodollars: 120_000_000)

    public static func rates(for model: ClaudeModel, promptTokens: Int) -> TokenRates {
        switch model {
        case .haiku: promptTokens > haikuLongPromptThreshold ? haikuLong : haikuBase
        case .sonnet: sonnet
        case .opus: opus
        }
    }

    /// Input and output price per million tokens at the base rate, for display.
    public static func perMillionTokens(_ model: ClaudeModel) -> (input: Money, output: Money) {
        let rates = rates(for: model, promptTokens: 0)
        let million: Int64 = 1_000_000
        return (Money(nanodollars: rates.input * million), Money(nanodollars: rates.output * million))
    }

    public static func price(of usage: TokenUsage, model: ClaudeModel) -> Money {
        let rates = rates(for: model, promptTokens: usage.promptTokens)
        let nanodollars = Int64(usage.inputTokens) * rates.input
            + Int64(usage.cacheWrite5mTokens) * rates.cacheWrite5m
            + Int64(usage.cacheWrite1hTokens) * rates.cacheWrite1h
            + Int64(usage.cacheReadTokens) * rates.cacheRead
            + Int64(usage.outputTokens) * rates.output
        return Money(nanodollars: nanodollars)
    }

    /// Transcription cost of one stream, rounded to the nearest nanodollar.
    public static func transcriptionPrice(streamMilliseconds: Int64) -> Money {
        let millisecondsPerHour: Int64 = 3_600_000
        let numerator = sonioxPerStreamHour.nanodollars * streamMilliseconds
        return Money(nanodollars: (numerator + millisecondsPerHour / 2) / millisecondsPerHour)
    }
}
