import Foundation

/// The daily limit of 1.0 spec §7.4.
public enum DailyLimitState: Sendable, Equatable {
    case normal
    /// 80 % reached: the meter turns red.
    case warning
    /// 100 % reached and the user has not answered the banner yet.
    case reachedAsking
    /// 100 % reached and the user said "No": silent until tomorrow.
    case reachedDeclined
}

public enum DailyLimit {
    /// The limit in force today: doubled after "Yes, double it", until midnight.
    public static func effectiveLimit(_ settings: AppSettings, today: Date, calendar: Calendar) -> Money {
        if let doubled = settings.dailyLimitDoubledOn, calendar.isDate(doubled, inSameDayAs: today) {
            return settings.dailyLimit * 2
        }
        return settings.dailyLimit
    }

    public static func state(spent: Money, settings: AppSettings, today: Date, calendar: Calendar) -> DailyLimitState {
        let limit = effectiveLimit(settings, today: today, calendar: calendar)
        if spent >= limit {
            if let declined = settings.dailyLimitDeclinedOn, calendar.isDate(declined, inSameDayAs: today) {
                return .reachedDeclined
            }
            return .reachedAsking
        }
        let warningLine = Int64((Double(limit.nanodollars) * Budgets.dailyLimitWarningShare).rounded())
        return spent.nanodollars >= warningLine ? .warning : .normal
    }

    /// Answers are allowed below the limit only; recording never stops.
    public static func allowsAnswers(_ state: DailyLimitState) -> Bool {
        state == .normal || state == .warning
    }

    /// Midnight to midnight in the user's calendar.
    public static func today(_ now: Date, calendar: Calendar) -> (start: Date, end: Date) {
        let start = calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        return (start, end)
    }
}
