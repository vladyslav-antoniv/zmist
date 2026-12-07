/// The words Zmist says to the models. Kept together so a change to the
/// shared Haiku prefix is visible as a change to both requests that use it.
enum Prompts {
    /// [1] of 1.0 spec §4.5: the shared instruction. It holds no task, so the
    /// quick answer and page selection can share it byte for byte.
    static let sharedHaikuInstruction = """
    You help a person during a live call. You see the space they set up, the \
    maps of their files, the full text of some files, and the conversation so \
    far. Page text is tagged ⟦f<file>:<page>⟧. Never invent a page, a number or \
    a quote: only what the text below says counts as the materials. Answer in \
    the language the conversation is in.
    """

    static func space(_ space: Space) -> String {
        "Space: \(space.description)\nAbout me here: \(space.aboutMe)"
    }

    static func quickTask(question: String) -> String {
        """
        Task: the person pressed a key to get help with what is being discussed \
        right now. Find the latest question or request in the conversation above, \
        whoever said it; it may be a few lines before the end, and the last lines \
        may be mere reactions. Answer it in two parts.
        First, the answer in one or two short sentences, at most 30 words, close \
        to what the materials say. If you used pages, end this part with their \
        tags, for example ⟦f1:12⟧⟦f2:4⟧. If the materials do not cover it, say so \
        in a few words.
        Then start a new line with \(SpokenPart.marker) and write one or two complete \
        sentences, at most 25 words, that tell the same thing the way the person \
        would say it out loud to a teacher or a colleague: in the first person, \
        in plain, natural spoken words, clear and confident, with no filler and \
        no tags. Keep it polite: no slang and no swearing, even when the \
        conversation itself has them.
        Never describe the conversation, never say who said or confirmed what, \
        never say that something is not a question, and never mention this task: \
        just give the answer.
        The line the key was pressed after: \(question)
        """
    }

    static func selectionTask(question: String) -> String {
        """
        Task: name up to \(Budgets.selectionMaxPages) pages where the answer to the \
        latest question or request in the lines below is, most useful first, as \
        tags separated by commas, for example f1:12,f1:15,f2:4. Write only the \
        tags, or nothing if no page helps.
        Lines: \(question)
        """
    }

    static let workToolsInstruction = """
    You can read the user's Jira, Confluence and Figma with the work tools, \
    read-only. Use them only when the question is about a ticket, a page or a \
    design, and give the link to what you read.
    """

    static let detailedInstruction = """
    You help a person during a live call with a detailed answer they will read \
    and say in their own words. Write a one-sentence conclusion, then 3–5 short \
    points. After the points, start a new line with \(SpokenPart.marker) and write one or \
    two complete sentences, at most 25 words, that tell the conclusion the way the person would say it out \
    loud to a teacher or a colleague: in the first person, in plain, natural \
    spoken words, clear and confident, with no filler. Keep it polite: no slang \
    and no swearing, even when the conversation itself has them. Answer what \
    is asked or discussed; never describe the conversation or say who said \
    what. Write from \
    the pages you are given, citing them; never cite or quote \
    anything that is not in them. If the pages do not cover the question, say \
    "the pages I read don't cover this" and mark anything further as general \
    knowledge. Answer in the language the conversation is in.
    """

    static func detailedQuestion(_ question: String) -> String {
        """
        The line the key was pressed after is below. If it is only a reaction, \
        answer the latest question or request in the conversation above, whoever \
        said it.
        \(question)
        """
    }

    /// Later requests carry only a mention of a screenshot (1.0 spec §4.7).
    static let earlierScreenshot = "Earlier in the call the user shared a screenshot; it is not shown again."

    static let summaryInstruction = """
    You keep a running summary of a live call for an assistant that will only \
    see this summary plus the last minutes. Keep names, numbers, decisions and \
    open questions. Write in the language of the conversation, at most a few \
    paragraphs.
    """

    static let afterCallSummaryInstruction = """
    The call below has ended. Write its summary as 3 to 5 short bullet points, \
    each starting with "• ": what was asked and answered, what was decided, \
    what is still open. Keep names and numbers exact. Write in the language of \
    the conversation. Nothing else.
    """

    static func afterCallSummaryTask(earlier: String, transcript: String) -> String {
        earlier.isEmpty ? "Conversation:\n\(transcript)" : "Earlier part, summarized:\n\(earlier)\n\nThe rest of the conversation:\n\(transcript)"
    }

    static func summaryTask(previous: String, transcript: String) -> String {
        """
        Summary so far:
        \(previous.isEmpty ? "(none)" : previous)

        New part of the conversation:
        \(transcript)

        Write the updated summary.
        """
    }

    static func summaryHeader(_ summary: String) -> String {
        "Earlier in the conversation (summary):\n\(summary)"
    }

    static func transcriptHeader(_ transcript: String) -> String {
        "The conversation, most recent last:\n\(transcript)"
    }
}
