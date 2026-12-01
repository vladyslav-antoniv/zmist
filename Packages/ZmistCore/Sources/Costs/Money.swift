import Foundation

/// An amount of US dollars stored as whole nanodollars (10⁻⁹ $).
///
/// Every per-token price in 1.0 spec §7.1 «Prices» is a whole number of
/// nanodollars, so sums stay exact with integer arithmetic.
public struct Money: Sendable, Hashable, Comparable, Codable {
    public let nanodollars: Int64

    public init(nanodollars: Int64) {
        self.nanodollars = nanodollars
    }

    public static let zero = Money(nanodollars: 0)

    public static func dollars(_ value: Double) -> Money {
        Money(nanodollars: Int64((value * 1_000_000_000).rounded()))
    }

    public var dollars: Double { Double(nanodollars) / 1_000_000_000 }

    /// `$4`, `$0.12`, `$0.0002`: as few digits as the amount needs, at least cents.
    public var formatted: String {
        let style = FloatingPointFormatStyle<Double>.Currency(code: "USD", locale: Locale(identifier: "en_US"))
        let digits: Int
        if dollars != 0 && abs(dollars) < 0.01 {
            digits = 4
        } else if dollars == dollars.rounded() {
            digits = 0
        } else {
            digits = 2
        }
        return dollars.formatted(style.precision(.fractionLength(digits)))
    }

    public static func + (lhs: Money, rhs: Money) -> Money {
        Money(nanodollars: lhs.nanodollars + rhs.nanodollars)
    }

    public static func * (lhs: Money, rhs: Int64) -> Money {
        Money(nanodollars: lhs.nanodollars * rhs)
    }

    public static func < (lhs: Money, rhs: Money) -> Bool {
        lhs.nanodollars < rhs.nanodollars
    }
}
