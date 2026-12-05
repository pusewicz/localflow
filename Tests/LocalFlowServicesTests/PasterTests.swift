import AppKit
import Testing

@testable import LocalFlowServices

@MainActor
struct PasterTests {
    let pasteboard = NSPasteboard(name: NSPasteboard.Name("dev.localflow.tests.\(UUID().uuidString)"))

    func makePaster(posts: Box) -> Paster {
        Paster(pasteboard: pasteboard, restoreDelay: .zero) { posts.count += 1 }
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
}
