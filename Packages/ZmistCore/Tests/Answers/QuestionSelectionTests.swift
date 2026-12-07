import Foundation
import Testing
@testable import ZmistCore

/// Which line a hotkey answers, what the files are searched for, and how
/// lines still being said join the stored ones.
struct QuestionSelectionTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func line(_ second: Double, _ speaker: Speaker, _ text: String) -> StoredMessage {
        StoredMessage(conversationId: 1, kind: .utterance, speaker: speaker, text: text,
                      startedAt: start.addingTimeInterval(second), endedAt: start.addingTimeInterval(second + 2))
    }

    @Test func anEmptyConversationHasNoQuestionAndNothingToSearch() {
        #expect(ConversationWindow.lastQuestion(in: []) == nil)
        #expect(ConversationWindow.recentLines(in: []) == "")
    }

    @Test func withOnlyMyLinesMyLastLineOfRealLengthIsTheQuestion() {
        let lines = [line(0, .me, "Я розповім про живлення схеми."), line(5, .me, "Угу.")]
        #expect(ConversationWindow.lastQuestion(in: lines)?.text == "Я розповім про живлення схеми.")
    }

    @Test func aReactionGivesWayToTheLastLineOfRealLengthWithinTheMinute() {
        let lines = [line(0, .them, "Яка напруга живлення схеми?"), line(10, .me, "Секунду."), line(20, .them, "Так, так.")]
        #expect(ConversationWindow.lastQuestion(in: lines)?.text == "Яка напруга живлення схеми?")
    }

    @Test func aLineOlderThanTheLookBackIsNotTaken() {
        let lookBack = Budgets.questionLookBack.seconds
        let lines = [line(0, .them, "Яка напруга живлення схеми?"), line(lookBack + 1, .them, "Так.")]
        #expect(ConversationWindow.lastQuestion(in: lines)?.text == "Так.")
    }

    @Test func oneShortLineIsItsOwnQuestion() {
        #expect(ConversationWindow.lastQuestion(in: [line(0, .them, "Чому?")])?.text == "Чому?")
    }

    @Test func theFilesAreSearchedForTheLastLinesOfTheMinuteOnly() {
        let lookBack = Budgets.questionLookBack.seconds
        var lines = [line(0, .them, "стара")]
        lines += (1...Budgets.retrievalLines + 1).map { line(lookBack + Double($0), .them, "рядок \($0)") }
        let expected = (2...Budgets.retrievalLines + 1).map { "рядок \($0)" }.joined(separator: "\n")
        #expect(ConversationWindow.recentLines(in: lines) == expected)
    }

    @Test func aLiveLineAlreadyStoredIsDroppedAndTheRestIsInTimeOrder() {
        let stored = [line(0, .them, "Добрий день."), line(10, .me, "Угу.")]
        let live = [line(5, .them, "А яке живлення?"), line(10, .me, "Угу")]
        let merged = ConversationWindow.merging(live: live, into: stored)
        #expect(merged.map(\.text) == ["Добрий день.", "А яке живлення?", "Угу."])
    }

    @Test func anotherSpeakersLaterLineDoesNotDropALiveLine() {
        let merged = ConversationWindow.merging(live: [line(5, .them, "А живлення?")], into: [line(8, .me, "Так.")])
        #expect(merged.map(\.text) == ["А живлення?", "Так."])
    }

    @Test func linesThatStartTogetherKeepTheirOrder() {
        let stored = [line(3, .them, "перша"), line(3, .me, "друга")]
        let merged = ConversationWindow.merging(live: [line(3, .me, "третя")], into: stored)
        #expect(merged.map(\.text) == ["перша", "друга"])
        let kept = ConversationWindow.merging(live: [line(3, .them, "жива")], into: [line(3, .me, "друга"), line(1, .them, "раніше")])
        #expect(kept.map(\.text) == ["раніше", "друга", "жива"])
    }

    @Test func anOldLineOfTheOtherSideGivesWayToTheUsersRecentQuestion() {
        let lookBack = Budgets.questionLookBack.seconds
        let lines = [line(0, .them, "Розкажіть про вашу роботу."), line(lookBack + 30, .me, "А яка напруга живлення схеми?")]
        #expect(ConversationWindow.lastQuestion(in: lines)?.text == "А яка напруга живлення схеми?")
    }

    @Test func aLineOfExactlyTheMinimumWordsIsAQuestionAndOneWordLessIsAReaction() {
        let question = [line(0, .them, "Розкажіть про живлення схеми."), line(10, .them, "Чому саме так?")]
        #expect(ConversationWindow.lastQuestion(in: question)?.text == "Чому саме так?")
        let reaction = [line(0, .them, "Розкажіть про живлення схеми."), line(10, .them, "Так, так.")]
        #expect(ConversationWindow.lastQuestion(in: reaction)?.text == "Розкажіть про живлення схеми.")
    }

    @Test func linesOlderThanTheLookBackAreNotSearchedEvenWhenThereAreFewLines() {
        let lookBack = Budgets.questionLookBack.seconds
        let lines = [line(0, .them, "стара"), line(lookBack + 5, .them, "нова 1"), line(lookBack + 10, .me, "нова 2")]
        #expect(ConversationWindow.recentLines(in: lines) == "нова 1\nнова 2")
    }

    @Test func aLiveLineMergedIntoTheSpeakersStoredLineIsNotSentTwice() {
        let merged = StoredMessage(conversationId: 1, kind: .utterance, speaker: .them, text: "Яка напруга? А струм який?",
                                   startedAt: start, endedAt: start.addingTimeInterval(4))
        let result = ConversationWindow.merging(live: [line(3, .them, "А струм який?")], into: [merged])
        #expect(result.map(\.text) == ["Яка напруга? А струм який?"])
    }
}
