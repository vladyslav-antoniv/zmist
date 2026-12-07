import Foundation

/// Every budget, length, size and timing Zmist works with. Each value names
/// the 1.0 spec section it comes from. No such number appears anywhere else.
public enum Budgets {
    // MARK: Haiku context (§3.5 «File modes», §4.5 «Requests»)

    /// All «reads in full» files together.
    public static let readsInFullTokens = 70_000
    /// A Haiku request is refused above this, cache reads included.
    public static let haikuMaxInputTokens = Pricing.haikuLongPromptThreshold
    /// Both Haiku cache breakpoints live this long.
    public static let haikuCacheTTL: Duration = .seconds(3_600)

    // MARK: Answers (§4.1–§4.3, §4.6)

    /// Room for both parts of an answer: what the materials say, and the same
    /// in the user's own words (`SpokenPart`).
    /// A ceiling, not a target: the prompt asks for about 55 words, and a
    /// Ukrainian word takes several tokens. At 220 the second part was cut
    /// in the middle of a word.
    public static let quickAnswerMaxTokens = 400
    public static let pageSelectionMaxTokens = 30
    /// Opus 5.5 cannot turn thinking off, and its thinking counts against
    /// `max_tokens`: at 1,000 the answer itself could be cut or empty.
    public static func detailedAnswerMaxTokens(for model: ClaudeModel) -> Int {
        model == .opus ? 3_000 : 1_000
    }
    /// A line shorter than this is a reaction, not something to answer.
    public static let questionMinimumWords = 3
    /// Lines of the conversation the files are searched for.
    public static let retrievalLines = 4
    /// How far back from a reaction the line to answer is looked for.
    public static let questionLookBack: Duration = .seconds(60)
    /// Utterances sent verbatim with a quick answer.
    public static let quickConversationWindow: Duration = .seconds(5 * 60)
    /// Utterances sent verbatim with a detailed answer.
    public static let detailedConversationWindow: Duration = .seconds(10 * 60)
    public static let rollingSummaryInterval: Duration = .seconds(10 * 60)
    /// How often the recording asks whether the summary is due.
    public static let summaryCheckInterval: Duration = .seconds(60)
    /// Pages local search adds to a quick answer when some files are «searched».
    public static let quickSearchPages = 4
    /// Snippets that travel with page selection when some files are «searched».
    public static let selectionSearchSnippets = 30
    /// Characters of each snippet shown to page selection.
    public static let snippetCharacters = 200
    public static let selectionMaxPages = 8
    /// The safety net: local search adds its own best pages to a detailed answer.
    public static let safetyNetSearchPages = 3
    /// Ceiling for original pages in one detailed request.
    public static let detailedPagesTokenCeiling = 10_000
    /// "Wider": the same question again, with up to this many pages.
    public static let widerMaxPages = 20
    /// Neighbor pages that may join the selection when text stops midway.
    public static let neighborPagesAllowance = 4
    /// The detailed model may call a tool this many times.
    public static let detailedToolRounds = 1
    /// The rolling summary's length. Not in the spec: about 600 words.
    public static let rollingSummaryMaxTokens = 800
    /// Screen 13's summary: a few bullet points.
    public static let afterCallSummaryMaxTokens = 400
    /// The newest part of a call the summary reads verbatim, at one token per
    /// character well under the 100,000-token Haiku ceiling; older parts come
    /// from the rolling summary.
    public static let afterCallTranscriptMaxCharacters = 60_000
    /// Haiku 5.5 caches nothing shorter than this; warming a smaller prefix
    /// would only pay for an uncached request.
    public static let haikuMinimumCacheableTokens = 512
    /// A failed answer request is repeated automatically this many times.
    public static let automaticRetries = 1
    public static let automaticRetryDelay: Duration = .seconds(1)

    // MARK: Files (§1.3 «Spaces», §3.3 «Pipeline», §3.4, §3.6–§3.8)

    public static let spaceMaxFiles = 50
    public static let fileMaxBytes = 100 * 1_024 * 1_024
    public static let spaceTextMaxCharacters = 4_000
    public static let otherSideNameMaxCharacters = 40
    /// A page of text that has no pages of its own.
    public static let textPartTokens = 600
    public static let chunkTokens = 400
    /// The map is written from parts of at most this many tokens.
    public static let mapPartMaxTokens = 90_000
    public static let descriptionParallelRequests = 8
    /// A description is 2–5 sentences; a scan transcription is a whole page.
    public static let descriptionMaxTokens = 1_500
    /// A map line is ~20 tokens (§3.6); room for sections and the file line.
    public static func mapMaxTokens(pages: Int) -> Int { 300 + pages * 40 }
    /// Estimate of one description before it is paid: a 1,280 px page image
    /// is about 1,600 input tokens, a few sentences about 200 out.
    public static let descriptionEstimateInputTokens = 1_600
    public static let descriptionEstimateOutputTokens = 200
    /// Pages per `count_tokens` request when weighing a file.
    public static let pagesPerCountRequest = 200
    /// Chunks per embedder call.
    public static let embeddingBatch = 32
    /// Preparation above this asks the user first.
    public static let preparationConfirmAbove = Money.dollars(0.10)
    /// Under this many characters a page counts as visual.
    public static let visualPageMinTextCharacters = 200
    /// The box around the non-text shapes that remain once decoration is
    /// dropped must cover more than this share of the page (1.0 spec §3.4).
    public static let visualPageShapeBoxShare = 0.03
    /// A shape no thicker than this is a rule: a divider, a header or footer line.
    public static let visualPageRuleMaxThicknessPoints = 3.0
    /// A frame whose box covers this share of the page's width and height is a page border.
    public static let visualPageBorderCoverage = 0.85
    /// Small marks inside this outer band of the page are decoration: a logo, a stamp.
    public static let visualPageMarginShare = 0.1
    /// "Small" for a margin mark: its box is under this share of the page.
    public static let visualPageSmallShapeShare = 0.01
    /// Fewer dark pixels than this is a speck left around masked text.
    public static let visualPageSpeckPixels = 6
    /// Long side of a rendered page image and of a screenshot for the quick model.
    public static let imageLongSidePixels = 1_280
    /// Only for cutting text into ~600-token parts before it is counted;
    /// never for weights or prices.
    public static let splitCharactersPerToken = 3
    public static let jpegQuality = 0.8
    /// Long side of the render used to find "ink outside the text": at 800 px
    /// a 0.75 pt line is about one pixel wide and still dark enough to see.
    public static let inkProbeLongSidePixels = 800
    public static let tableRowsPerPage = 200
    public static let tableMaxRows = 2_000

    // MARK: Token estimates

    /// Conversation text is never counted with `count_tokens` on a key press
    /// (it would add a round-trip). One token per character over-counts both
    /// English and Ukrainian, so a request estimated under the Haiku ceiling
    /// is under it for real.
    public static let conservativeCharactersPerToken = 1
    /// Anthropic's image token formula: width × height / 750.
    public static let imagePixelsPerToken = 750

    // MARK: Transcription (§2.3 «Soniox», §2.4 «Utterances»)

    public static let audioSampleRate = 16_000
    /// Echo cancellation on the microphone (voice processing). Off: on the
    /// first live run, starting it stopped the call-audio tap ten seconds
    /// into the recording, and the speakers' sound reached the microphone
    /// anyway. Headphones do the job until this is solved.
    public static let microphoneVoiceProcessing = false
    /// On loudspeakers the microphone is muted while the other side sounds
    /// and this long after, so their voice is not written down as the user's.
    public static let loudspeakerEchoTail: Duration = .milliseconds(250)
    /// After a device change the microphone that could not start is tried
    /// once more this much later, then reported.
    public static let microphoneRestartRetryDelay: Duration = .seconds(1)
    /// A source that has delivered no audio this long after the start is reported.
    public static let audioArrivalDeadline: Duration = .seconds(10)
    /// How often the debug log gets a line about each channel.
    public static let debugMeterInterval: Duration = .seconds(5)
    /// At launch a debug log larger than this keeps only its newest `debugLogKeptBytes`.
    public static let debugLogMaxBytes = 5 * 1_048_576
    public static let debugLogKeptBytes = 1_048_576
    /// Empty conversions in a row before the debug log reports a fault.
    public static let converterEmptyOutputsReported = 10
    /// Soniox ends a stream idle for 20 s. A ping every quarter of that keeps
    /// it open and finds a dead connection; a pong later than this means the
    /// connection is lost. Also the time one reconnect attempt gets.
    public static let sonioxPingInterval: Duration = .seconds(5)
    /// How long Soniox's own reconnect is tried before a new stream: its
    /// 20-second idle timeout, less the time it takes to notice the drop.
    public static let sonioxReconnectWindow: Duration = .seconds(10)
    /// How long «Stop» waits for Soniox's last words before closing the stream itself.
    public static let sonioxFinishTimeout: Duration = .seconds(5)
    /// Audio kept in memory and resent after a drop.
    public static let sonioxResendBuffer: Duration = .seconds(60)
    /// Soniox refuses a context above 8,000 tokens (≈10,000 characters of
    /// English); Ukrainian takes more tokens per character, so a margin.
    public static let sonioxContextMaxCharacters = 6_000
    /// One audio message to Soniox.
    public static let audioMessageDuration: Duration = .milliseconds(100)
    /// A Soniox stream lasts at most 300 minutes. After this long a new one
    /// opens at the next pause…
    public static let sonioxStreamRollover: Duration = .seconds(290 * 60)
    /// …or here, pause or not.
    public static let sonioxStreamForcedRollover: Duration = .seconds(298 * 60)
    /// Neighbor utterances of one channel closer than this are merged.
    public static let utteranceMergeGap: Duration = .milliseconds(1_500)
    /// Silence from the other side before the "check the sound" hint (§6.3).
    public static let otherSideSilenceHint: Duration = .seconds(30)
    /// How often recording checks that silence; local, nothing is sent.
    public static let otherSideSilenceCheckInterval: Duration = .seconds(5)
    /// A "me" utterance this close in time to a "them" one may be its echo.
    public static let echoWindow: Duration = .seconds(5)
    /// Share of words two utterances must share to count as an echo.
    public static let echoWordOverlap = 0.6
    /// Shorter utterances ("так", "добре") repeat without any echo.
    public static let echoMinimumWords = 3

    // MARK: Voice-activity gate (§2.3 «Silence is not sent»)

    public static let gateFrameDuration: Duration = .milliseconds(20)
    /// A frame louder than this (RMS, dBFS) counts as voice.
    public static let gateVoiceThresholdDBFS = -45.0
    /// Voice must last this long to open the gate; a click does not.
    public static let gateMinimumVoice: Duration = .milliseconds(60)
    /// Audio before the first voiced frame, so the first syllable is not cut.
    public static let gatePreRoll: Duration = .milliseconds(300)
    /// Audio kept after the last voiced frame. Soniox asks for ~200 ms of
    /// silence before a `finalize`.
    public static let gateHangover: Duration = .milliseconds(500)

    // MARK: Search (§3.7 «Search»)

    public static let embeddingDimensions = 768
    /// Longest input the embedding model takes; a chunk is ~400 tokens.
    public static let embeddingMaxTokens = 512
    /// Each index returns this many candidates per result wanted.
    public static let searchCandidatesPerResult = 4
    /// vec0 cannot filter by file inside the search: fetch more, filter after.
    public static let vectorOverfetch = 4
    /// Shorter words are not searched; longer ones lose their case ending.
    public static let minimumSearchWordLength = 3
    public static let stemmingMinimumWordLength = 5
    /// The constant of reciprocal rank fusion.
    public static let rankFusionK = 60

    /// For price estimates only: a conversation window and summary.
    public static let estimateConversationTokens = 5_000

    // MARK: Evaluation (§4.8)

    /// The right page must be among the selected ones this often.
    public static let evaluationRequiredHitRate = 0.95

    // MARK: Costs (§7.4 «Daily limit»)

    public static let defaultDailyLimit = Money.dollars(5)
    public static let dailyLimitWarningShare = 0.8
}
