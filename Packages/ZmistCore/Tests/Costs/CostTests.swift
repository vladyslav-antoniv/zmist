import Foundation
import Testing
@testable import ZmistCore

struct DailyLimitTests {
    private let calendar = Calendar(identifier: .gregorian)
    private let today = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func eightyPercentWarnsAndAHundredAsks() {
        let settings = AppSettings(dailyLimit: .dollars(5))
        #expect(DailyLimit.state(spent: .dollars(3.99), settings: settings, today: today, calendar: calendar) == .normal)
        #expect(DailyLimit.state(spent: .dollars(4), settings: settings, today: today, calendar: calendar) == .warning)
        #expect(DailyLimit.state(spent: .dollars(5), settings: settings, today: today, calendar: calendar) == .reachedAsking)
    }

    @Test func doublingLastsUntilMidnight() {
        var settings = AppSettings(dailyLimit: .dollars(5))
        settings.dailyLimitDoubledOn = today
        #expect(DailyLimit.state(spent: .dollars(6), settings: settings, today: today, calendar: calendar) == .normal)
        let tomorrow = today.addingTimeInterval(86_400)
        #expect(DailyLimit.state(spent: .dollars(6), settings: settings, today: tomorrow, calendar: calendar) == .reachedAsking)
    }

    @Test func declinedMeansSilentTodayOnly() {
        var settings = AppSettings(dailyLimit: .dollars(5))
        settings.dailyLimitDeclinedOn = today
        let state = DailyLimit.state(spent: .dollars(5), settings: settings, today: today, calendar: calendar)
        #expect(state == .reachedDeclined)
        #expect(!DailyLimit.allowsAnswers(state))
    }

    @Test func settingsSavedBeforeTheseFieldsStillLoad() throws {
        let old = #"{"hotkeyHands":"both","dailyLimit":{"nanodollars":5000000000},"jsonExportFormat":"simple","keepsHistory":true,"finishedOnboarding":true}"#
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(old.utf8))
        #expect(settings.dailyLimitDoubledOn == nil)
    }
}

struct CostLedgerTests {
    @Test func usageIsGroupedIntoTheFourRowsAndSummedPerDay() async throws {
        let database = try AppDatabase.inMemory()
        let space = try await DatabaseSpaceStore(database: database).insertSpace(Space(name: "s", icon: .book))
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let conversation = try await DatabaseConversationStore(database: database).startConversation(spaceId: space.id!, topic: "", at: start, recordOnly: false)
        let recorder = DatabaseUsageRecorder(database: database)
        let rows: [(UsageStep, Money)] = [(.transcription, .dollars(0.14)), (.quickAnswer, .dollars(0.001)), (.cacheWarm, .dollars(0.01)),
                                         (.pageSelection, .dollars(0.001)), (.detailedAnswer, .dollars(0.08)), (.pageDescription, .dollars(0.0002))]
        for (step, price) in rows {
            try await recorder.recordUsage(UsageEntry(conversationId: conversation.id, step: step, model: "m", startedAt: start, durationMilliseconds: 1, price: price))
        }
        let ledger = DatabaseCostLedger(database: database)
        let breakdown = try await ledger.breakdown(conversationId: conversation.id!)
        #expect(breakdown.row(.quickAnswers).total == .dollars(0.011))
        #expect(breakdown.row(.quickAnswers).count == 1)
        #expect(breakdown.row(.detailedAnswers).total == .dollars(0.081))
        #expect(breakdown.row(.detailedAnswers).count == 1)
        #expect(breakdown.row(.filePreparation).total == .dollars(0.0002))
        #expect(breakdown.total == .dollars(0.2322))
        #expect(try await ledger.spent(from: start, to: start.addingTimeInterval(1)) == .dollars(0.2322))
        #expect(try await ledger.spent(from: start.addingTimeInterval(1), to: start.addingTimeInterval(2)) == .zero)
    }
}

struct HotkeyConflictTests {
    @Test func theDefaultsHaveNoConflicts() {
        for hands in HotkeyHands.allCases {
            #expect(HotkeyConflicts.find(in: HotkeyConflicts.defaults(hands: hands)).isEmpty)
        }
    }

    @Test func aKeyUsedTwiceAndTheTeamsMuteKeyAreConflicts() {
        let combo = KeyCombo([.control, .option], "A")
        let conflicts = HotkeyConflicts.find(in: [.quickAnswer: [combo], .detailedAnswer: [combo, KeyCombo([.command, .shift], "M")]])
        #expect(conflicts.contains(.usedTwice(combo, [.quickAnswer, .detailedAnswer])))
        #expect(conflicts.contains(.mutesCallApp(KeyCombo([.command, .shift], "M"), .detailedAnswer)))
    }

    @Test func quitIsReserved() {
        #expect(HotkeyConflicts.find(in: [.summary: [KeyCombo([.command], "Q")]]) == [.reservedBySystem(KeyCombo([.command], "Q"), .summary)])
    }
}
