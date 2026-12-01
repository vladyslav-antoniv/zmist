import Foundation

/// Without headphones the other side's voice reaches the microphone and is
/// transcribed twice: once as "them", once as "me" (1.0 spec §6.3).
enum EchoDetector {
    static func isEcho(_ mine: StoredMessage, among messages: [StoredMessage]) -> Bool {
        let myWords = words(mine.text)
        guard myWords.count >= Budgets.echoMinimumWords else { return false }
        return messages.contains { theirs in
            guard theirs.kind == .utterance, theirs.speaker == .them,
                  abs(theirs.startedAt.timeIntervalSince(mine.startedAt)) <= Budgets.echoWindow.seconds else { return false }
            let theirWords = words(theirs.text)
            guard theirWords.count >= Budgets.echoMinimumWords else { return false }
            let shared = myWords.intersection(theirWords).count
            return Double(shared) / Double(min(myWords.count, theirWords.count)) >= Budgets.echoWordOverlap
        }
    }

    private static func words(_ text: String) -> Set<String> {
        Set(text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init))
    }
}
