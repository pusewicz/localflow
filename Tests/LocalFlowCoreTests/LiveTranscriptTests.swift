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

  @Test func croppedWindowKeepsWordsThatLeftTheAudioWindow() {
    var live = LiveTranscript()
    live.update("one two three four five", isCropped: false)
    live.update("wo three four five six", isCropped: true)
    #expect(live.stable == ["one", "two", "three", "four", "five"])
    #expect(live.tentative == ["six"])
    live.update("our five six seven", isCropped: true)
    #expect(live.words == ["one", "two", "three", "four", "five", "six", "seven"])
    #expect(live.tentative == ["seven"])
  }

  @Test func croppedWindowRevisesOnlyTheWindow() {
    var live = LiveTranscript()
    live.update("send the report to Anna by for", isCropped: false)
    live.update("he report to Anna by four today", isCropped: true)
    #expect(live.words == ["send", "the", "report", "to", "Anna", "by", "four", "today"])
    #expect(live.tentative == ["four", "today"])
  }

  @Test func croppedWindowWithoutOverlapReplacesTheSameNumberOfWords() {
    var live = LiveTranscript()
    live.update("alpha beta gamma delta", isCropped: false)
    live.update("x one two", isCropped: true)
    #expect(live.words == ["alpha", "beta", "one", "two"])
    #expect(live.stable == ["alpha", "beta"])
  }

  @Test func emptyCroppedWindowKeepsTheHistory() {
    var live = LiveTranscript()
    live.update("hello there", isCropped: false)
    live.update("", isCropped: true)
    #expect(live.words == ["hello", "there"])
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
}
