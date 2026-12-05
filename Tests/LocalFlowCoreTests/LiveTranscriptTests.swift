import Testing

@testable import LocalFlowCore

struct LiveTranscriptTests {
    @Test func firstUpdateIsAllTentative() {
        var live = LiveTranscript()
        live.update("hello there", isCropped: false)
        #expect(live.stable.isEmpty)
        #expect(live.tentative == ["hello", "there"])
    }

    @Test func wordsKeptFromPreviousHypothesisBecomeStable() {
        var live = LiveTranscript()
        live.update("send the report", isCropped: false)
        live.update("send the report to Anna", isCropped: false)
        #expect(live.stable == ["send", "the", "report"])
        #expect(live.tentative == ["to", "Anna"])
    }

    @Test func punctuationAndCaseChangesStayStable() {
        var live = LiveTranscript()
        live.update("send the report", isCropped: false)
        live.update("Send, the Report", isCropped: false)
        #expect(live.stable == ["Send,", "the", "Report"])
        #expect(live.tentative.isEmpty)
    }

    @Test func revisedWordMakesTheRestTentative() {
        var live = LiveTranscript()
        live.update("meet at for", isCropped: false)
        live.update("meet at four today", isCropped: false)
        #expect(live.stable == ["meet", "at"])
        #expect(live.tentative == ["four", "today"])
    }

    @Test func croppedWindowDropsPartialFirstWordAndAlignsWithPrevious() {
        var live = LiveTranscript()
        live.update("one two three four five", isCropped: false)
        live.update("wo three four five six", isCropped: true)
        #expect(live.isCropped)
        #expect(live.stable == ["three", "four", "five"])
        #expect(live.tentative == ["six"])
    }

    @Test func dropsProvisionalFullStopFromTheLastWord() {
        var live = LiveTranscript()
        live.update("Send it to Anna. Then call", isCropped: false)
        live.update("Send it to Anna. Then call Bob.", isCropped: false)
        #expect(live.words == ["Send", "it", "to", "Anna.", "Then", "call", "Bob"])
        live.update("Is it ready?", isCropped: false)
        #expect(live.words.last == "ready?")
    }

    @Test func emptyTextClearsEverything() {
        var live = LiveTranscript()
        live.update("hello", isCropped: false)
        live.update("  ", isCropped: false)
        #expect(live.isEmpty)
    }

    @Test func tailKeepsTheNewestWords() {
        var live = LiveTranscript()
        live.update("a b c d", isCropped: false)
        live.update("a b c d e f", isCropped: false)
        let tail = live.tail(maximumWords: 3)
        #expect(tail.isTruncated)
        #expect(tail.stable == ["d"])
        #expect(tail.tentative == ["e", "f"])

        let tentativeOnly = live.tail(maximumWords: 1)
        #expect(tentativeOnly.stable.isEmpty)
        #expect(tentativeOnly.tentative == ["f"])
    }

    @Test func tailReportsCroppedWindowAsTruncated() {
        var live = LiveTranscript()
        live.update("x one two", isCropped: true)
        let tail = live.tail(maximumWords: 10)
        #expect(tail.isTruncated)
        #expect(tail.tentative == ["one", "two"])
    }
}
