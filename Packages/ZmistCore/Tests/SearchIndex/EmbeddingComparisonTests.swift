import Foundation
import NaturalLanguage
import Testing
@testable import ZmistCore

/// The 20 query–passage pairs of docs/decisions/2026-12-01-embeddings.md.
/// Each query ranks all 20 passages; its own passage should come first.
enum EmbeddingPairs {
    enum Group: String, CaseIterable { case ukrainian, english, crossLanguage }

    struct Pair {
        let group: Group
        let query: String
        let passage: String
    }

    static let all: [Pair] = [
        .init(group: .ukrainian, query: "Скільки протримається пристрій без підзарядки?",
              passage: "Від одного заряду акумулятора метеостанція працює приблизно чотири місяці, бо між вимірюваннями мікроконтролер спить."),
        .init(group: .ukrainian, query: "Чому обрали саме цей мікроконтролер?",
              passage: "STM32 вибрано замість Arduino через нижче енергоспоживання в режимі сну та апаратні таймери."),
        .init(group: .ukrainian, query: "Як дані потрапляють в інтернет?",
              passage: "Модуль ESP32 передає зібрані виміри на сервер через Wi-Fi раз на п'ятнадцять хвилин."),
        .init(group: .ukrainian, query: "Яка похибка вимірювання вологості?",
              passage: "Датчик BME280 вимірює відносну вологість з точністю до трьох відсотків."),
        .init(group: .ukrainian, query: "Скільки коштували всі деталі?",
              passage: "Загальна вартість компонентів склала близько тисячі двохсот гривень."),
        .init(group: .ukrainian, query: "Що буде, якщо зникне зв'язок?",
              passage: "Коли мережа недоступна, виміри зберігаються у флеш-пам'яті й надсилаються пізніше."),
        .init(group: .ukrainian, query: "Як захищено корпус від дощу?",
              passage: "Плата розміщена в герметичній коробці класу IP65 з вентильованим екраном для датчика."),
        .init(group: .ukrainian, query: "Хто керівник проєкту?",
              passage: "Науковий керівник курсової роботи — доцент кафедри комп'ютерних систем."),
        .init(group: .english, query: "When is the release planned?",
              passage: "We expect to ship version two to customers at the end of March."),
        .init(group: .english, query: "How much did the cloud bill grow?",
              passage: "Hosting costs rose by forty percent after we moved the database to a larger instance."),
        .init(group: .english, query: "Who owns the login bug?",
              passage: "Maria is fixing the authentication issue that logs users out after five minutes."),
        .init(group: .english, query: "Why did the tests fail last night?",
              passage: "The nightly build broke because a dependency update changed its API."),
        .init(group: .english, query: "What does the customer want next?",
              passage: "The client asked for an export to Excel and a dark theme in the next sprint."),
        .init(group: .english, query: "What is the screen resolution?",
              passage: "The display shows 320 by 240 pixels."),
        .init(group: .crossLanguage, query: "Яка температура плавлення припою?",
              passage: "The solder we used melts at about 183 degrees Celsius."),
        .init(group: .crossLanguage, query: "Скільки людей у команді?",
              passage: "Our team has six developers and one designer."),
        .init(group: .crossLanguage, query: "Коли дедлайн здачі звіту?",
              passage: "The report is due on Friday, the twelfth of December."),
        .init(group: .crossLanguage, query: "Which sensor measures air pressure?",
              passage: "Атмосферний тиск вимірює датчик BME280 разом із температурою."),
        .init(group: .crossLanguage, query: "How is the board powered?",
              passage: "Плата живиться від літій-іонного акумулятора через стабілізатор на 3,3 вольта."),
        .init(group: .crossLanguage, query: "What did the reviewer criticise?",
              passage: "Рецензент зауважив, що в розділі про тестування бракує графіків."),
    ]

    struct Score: Equatable {
        var recallAt1 = 0.0
        var recallAt3 = 0.0
        var meanReciprocalRank = 0.0
    }

    /// Scores per group, plus the whole set under `nil`.
    static func score(_ embedder: any Embedder) async throws -> [Group?: Score] {
        let queries = try await embedder.embed(all.map(\.query))
        let passages = try await embedder.embed(all.map(\.passage))
        var ranks: [(Group, Int)] = []
        for (index, query) in queries.enumerated() {
            let similarities = passages.map { passage in zip(query, passage).reduce(Float(0)) { $0 + $1.0 * $1.1 } }
            let rank = similarities.filter { $0 > similarities[index] }.count + 1
            ranks.append((all[index].group, rank))
        }
        func score(_ selected: [Int]) -> Score {
            let count = Double(selected.count)
            return Score(recallAt1: Double(selected.filter { $0 == 1 }.count) / count,
                         recallAt3: Double(selected.filter { $0 <= 3 }.count) / count,
                         meanReciprocalRank: selected.reduce(0) { $0 + 1 / Double($1) } / count)
        }
        var result: [Group?: Score] = [nil: score(ranks.map(\.1))]
        for group in Group.allCases { result[group] = score(ranks.filter { $0.0 == group }.map(\.1)) }
        return result
    }
}

struct EmbeddingComparisonTests {
    @Test func theSetHasTwentyPairsInThreeGroups() {
        #expect(EmbeddingPairs.all.count == 20)
        #expect(Set(EmbeddingPairs.all.map(\.group)) == Set(EmbeddingPairs.Group.allCases))
    }

    @Test func scriptDetectionSendsUkrainianToTheCyrillicModel() {
        #expect(NLContextualEmbedder.isMostlyCyrillic("Датчик BME280 вимірює вологість"))
        #expect(!NLContextualEmbedder.isMostlyCyrillic("The STM32 sleeps between readings"))
    }

    /// Needs the Cyrillic and Latin assets on this Mac:
    /// `ZMIST_EMBEDDING_COMPARISON=1 swift test --filter EmbeddingComparison`.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ZMIST_EMBEDDING_COMPARISON"] == "1"))
    func compareEmbedders() async throws {
        let candidates: [(String, any Embedder)] = [
            ("hashing", HashingEmbedder()),
            ("contextual, model by script", try NLContextualEmbedder()),
            ("contextual, Cyrillic model only", try NLContextualEmbedder(onlyScript: .cyrillic)),
            ("contextual, Latin model only", try NLContextualEmbedder(onlyScript: .latin)),
        ]
        for (name, embedder) in candidates {
            let scores = try await EmbeddingPairs.score(embedder)
            let row = ([nil] + EmbeddingPairs.Group.allCases.map { $0 }).map { group -> String in
                let score = scores[group] ?? .init()
                return String(format: "%@ R@1 %.2f R@3 %.2f MRR %.2f", group?.rawValue ?? "all", score.recallAt1, score.recallAt3, score.meanReciprocalRank)
            }
            print("EMBEDDING \(name) | " + row.joined(separator: " | "))
        }
    }
}
