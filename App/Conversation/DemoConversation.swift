import ZmistCore

/// The conversation of the mockups, for `-ZmistDemoSpeech YES`.
enum DemoConversation {
    static let lines: [ScriptedSpeechProvider.Line] = [
        .init(.them, "Розкажіть, як живиться ваша метеостанція."),
        .init(.me, "Живлення — від акумулятора, а між вимірюваннями мікроконтролер спить."),
        .init(.them, "А скільки він пропрацює без заряджання?"),
        .init(.me, "За розрахунком у записці — кілька місяців."),
        .init(.them, "А як ви захищали плату від вологи?"),
    ]
}
