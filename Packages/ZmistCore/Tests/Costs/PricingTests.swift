import Testing
@testable import ZmistCore

struct PricingTests {
    @Test func haikuAtExactlyTheThresholdIsPricedAtTheBaseRate() {
        let usage = TokenUsage(inputTokens: 1_000, cacheReadTokens: Pricing.haikuLongPromptThreshold - 1_000)
        #expect(Pricing.rates(for: .haiku, promptTokens: usage.promptTokens) == Pricing.haikuBase)
    }

    @Test func haikuOneTokenAboveTheThresholdIsPricedFiveTimesHigher() {
        let usage = TokenUsage(inputTokens: 1_001, cacheReadTokens: Pricing.haikuLongPromptThreshold - 1_000)
        let price = Pricing.price(of: usage, model: .haiku)
        // 1,001 × $0.50/M + 99,000 × $0.05/M
        #expect(price == Money(nanodollars: 1_001 * 500 + 99_000 * 50))
    }

    @Test func cacheReadsCountTowardTheHaikuThreshold() {
        let usage = TokenUsage(inputTokens: 10, cacheReadTokens: 100_000)
        #expect(Pricing.rates(for: .haiku, promptTokens: usage.promptTokens) == Pricing.haikuLong)
    }

    @Test func opusDetailedAnswerPricesEveryUsageField() {
        let usage = TokenUsage(
            inputTokens: 12_000, cacheWrite5mTokens: 1, cacheWrite1hTokens: 2, cacheReadTokens: 3, outputTokens: 500
        )
        let expected: Int64 = 12_000 * 4_000 + 1 * 5_000 + 2 * 8_000 + 3 * 200 + 500 * 20_000
        #expect(Pricing.price(of: usage, model: .opus).nanodollars == expected)
    }

    @Test func sonnetIsHalfTheOpusPriceForTheSameUsage() {
        let usage = TokenUsage(inputTokens: 10_000, outputTokens: 600)
        #expect(Pricing.price(of: usage, model: .sonnet).nanodollars * 2 == Pricing.price(of: usage, model: .opus).nanodollars)
    }

    @Test func oneHourOfOneSonioxStreamCostsTwelveCents() {
        #expect(Pricing.transcriptionPrice(streamMilliseconds: 3_600_000) == Money.dollars(0.12))
    }

    @Test func oneSecondOfSonioxRoundsToTheNearestNanodollar() {
        // $0.12 / 3600 = 33,333.33… nanodollars
        #expect(Pricing.transcriptionPrice(streamMilliseconds: 1_000).nanodollars == 33_333)
    }
}
