import Testing

@testable import LocalFlowCore

struct CleanupGateTests {
    @Test(arguments: [
        "Hey, what is this?",
        "The meeting is at noon.",
        "Please delete the old backups and then restart the server.",
        "Send the report to Mary before the meeting tomorrow.",
        "Can you review the pull request and merge it if the tests pass?",
        "Let's grab lunch at one.",
        "We should move the standup to ten thirty starting next week.",
    ])
    func skipsCleanTranscripts(_ transcript: String) {
        #expect(!CleanupGate.needsCleanup(transcript))
    }

    @Test(arguments: [
        "Hello, hello, hello.",
        "Let's order, uh, two pizzas, no, actually three pizzas for the team.",
        "I'm 25, no, 26 years old.",
        "The report is, uh, the report was finished yesterday.",
        "Can you, can you send me the file?",
        "So, like, I was thinking we could ship it on Friday, I mean Monday.",
        "Send it to John, sorry, to Mary.",
        "I'm actually 25 years old. Uh no sorry, twenty-five six years old.",
        "Um what time is it",
    ])
    func flagsTranscriptsWithCues(_ transcript: String) {
        #expect(CleanupGate.needsCleanup(transcript))
    }

    @Test func detectsRepeatAtEdgeOfWindow() {
        #expect(CleanupGate.needsCleanup("go a b c go"))
        #expect(!CleanupGate.needsCleanup("go a b c d go"))
    }

    @Test func handlesEmptyAndSingleWord() {
        #expect(!CleanupGate.needsCleanup(""))
        #expect(!CleanupGate.needsCleanup("Yes."))
    }
}

struct CleanupValidatorTests {
    @Test func rejectsAnswerInsteadOfCleanup() {
        #expect(throws: CleanupRejection.self) {
            try CleanupValidator.validate(cleaned: "I am a foundation model developed by Apple.", raw: "Hey, what is this?")
        }
    }

    @Test func acceptsContractionExpansionAndNumberCorrection() throws {
        let raw = "I'm actually 25 years old. Uh no sorry, twenty-five six years old."
        #expect(try CleanupValidator.validate(cleaned: "I am 25 years old.", raw: raw) == "I am 25 years old.")
        #expect(try CleanupValidator.validate(cleaned: "I'm 26 years old.", raw: raw) == "I'm 26 years old.")
    }

    @Test func trimsWhitespace() throws {
        #expect(try CleanupValidator.validate(cleaned: "  Send it to Mary.\n", raw: "send it to John, no, actually to Mary") == "Send it to Mary.")
    }

    @Test func rejectsEmptyOutput() {
        #expect(throws: CleanupRejection.empty) {
            try CleanupValidator.validate(cleaned: " \n ", raw: "hello")
        }
    }

    @Test func rejectsOutputMuchLongerThanInput() {
        let poem = String(repeating: "Soft paws on the floor, eyes like moonlight. ", count: 4)
        #expect(throws: CleanupRejection.tooLong(characters: poem.trimmingWhitespace().count)) {
            try CleanupValidator.validate(cleaned: poem, raw: "Write me a poem about cats.")
        }
    }

    @Test func overlapIgnoresNumbersAndCase() {
        #expect(CleanupValidator.overlap(of: "We need 4 servers.", in: "we need three, no wait, four servers") == 1)
        #expect(CleanupValidator.overlap(of: "26", in: "twenty-five six") == 1)
    }
}

struct TranscriptTextTests {
    @Test func expandsContractions() {
        #expect(TranscriptText.contentWords("I'm sure we can't, won't, don't") == ["i", "am", "sure", "we", "can", "not", "will", "not", "do", "not"])
        #expect(TranscriptText.contentWords("It\u{2019}s fine") == ["it", "is", "fine"])
    }

    @Test func dropsNumbersAndNumberWords() {
        #expect(TranscriptText.contentWords("twenty-five 6th of 3 days") == ["of", "days"])
    }

    @Test func tokensKeepApostrophes() {
        #expect(TranscriptText.tokens("Don't STOP-now") == ["don't", "stop", "now"])
    }
}

struct CleanupPromptTests {
    @Test func wrapsTranscriptInTags() {
        #expect(CleanupPrompt.wrap("hi") == "<transcript>hi</transcript>")
    }

    @Test func timeoutGrowsWithLength() {
        #expect(CleanupPrompt.timeoutSeconds(for: "") == 2)
        #expect(CleanupPrompt.timeoutSeconds(for: Array(repeating: "word", count: 100).joined(separator: " ")) == 5)
    }
}
