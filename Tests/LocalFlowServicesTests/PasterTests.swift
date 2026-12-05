import AppKit
import Testing

@testable import LocalFlowServices

@MainActor
struct PasterTests {
  let pasteboard = NSPasteboard(name: NSPasteboard.Name("dev.localflow.tests.\(UUID().uuidString)"))

  func makePaster(posts: Box, restoreDelay: Duration = .zero, pasteSpacing: Duration = .zero) -> Paster {
    Paster(pasteboard: pasteboard, restoreDelay: restoreDelay, pasteSpacing: pasteSpacing) {
      posts.count += 1
      posts.times.append(.now)
    }
  }

  @Test func insertsTextMarkedTransientAndPostsShortcutOnce() {
    let posts = Box()
    let paster = makePaster(posts: posts)
    _ = paster.insert("Hello there.")
    #expect(pasteboard.string(forType: .string) == "Hello there.")
    for type in Paster.transientTypes {
      #expect(pasteboard.types?.contains(type) == true)
    }
    #expect(posts.count == 1)
  }

  @Test func restoresPreviousClipboard() {
    pasteboard.clearContents()
    pasteboard.setString("user clipboard", forType: .string)
    pasteboard.setData(Data([1, 2, 3]), forType: NSPasteboard.PasteboardType("dev.localflow.custom"))
    let paster = makePaster(posts: Box())

    let pending = paster.insert("dictated")
    paster.restore(pending)

    #expect(pasteboard.string(forType: .string) == "user clipboard")
    #expect(pasteboard.data(forType: NSPasteboard.PasteboardType("dev.localflow.custom")) == Data([1, 2, 3]))
  }

  @Test func doesNotRestoreWhenClipboardChangedMeanwhile() {
    pasteboard.clearContents()
    pasteboard.setString("old", forType: .string)
    let paster = makePaster(posts: Box())

    let pending = paster.insert("dictated")
    pasteboard.clearContents()
    pasteboard.setString("copied by user", forType: .string)
    paster.restore(pending)

    #expect(pasteboard.string(forType: .string) == "copied by user")
  }

  @Test func backToBackPastesAreSpacedAndRestoreTheOriginalClipboard() async throws {
    pasteboard.clearContents()
    pasteboard.setString("user clipboard", forType: .string)
    let posts = Box()
    let paster = makePaster(posts: posts, restoreDelay: .milliseconds(80), pasteSpacing: .milliseconds(40))

    await paster.paste("first")
    #expect(pasteboard.string(forType: .string) == "first")
    await paster.paste("second")
    #expect(pasteboard.string(forType: .string) == "second")
    #expect(posts.count == 2)
    let gap = try #require(posts.times.last) - (try #require(posts.times.first))
    #expect(gap >= .milliseconds(40))

    try await Task.sleep(for: .milliseconds(250))
    #expect(pasteboard.string(forType: .string) == "user clipboard")
  }

  @Test func pasteKeepsClipboardCopiedByUserBetweenPastes() async throws {
    pasteboard.clearContents()
    pasteboard.setString("old", forType: .string)
    let paster = makePaster(posts: Box(), restoreDelay: .milliseconds(80))

    await paster.paste("first")
    pasteboard.clearContents()
    pasteboard.setString("copied by user", forType: .string)
    await paster.paste("second")

    try await Task.sleep(for: .milliseconds(250))
    #expect(pasteboard.string(forType: .string) == "copied by user")
  }

  @Test func restoringEmptyClipboardLeavesItEmpty() {
    pasteboard.clearContents()
    let paster = makePaster(posts: Box())
    let pending = paster.insert("dictated")
    paster.restore(pending)
    #expect(pasteboard.pasteboardItems?.isEmpty ?? true)
  }
}

@MainActor
final class Box {
  var count = 0
  var times: [ContinuousClock.Instant] = []
}
