import AppKit
import Testing

@testable import LocalFlowApp

struct OverlayLayoutTests {
    let screen = OverlayLayout.Screen(
        frame: NSRect(x: 0, y: 0, width: 1_920, height: 1_080),
        visibleFrame: NSRect(x: 0, y: 0, width: 1_920, height: 1_050)
    )
    let size = OverlayLayout.panelSize

    func cardTop(_ frame: NSRect) -> CGFloat { frame.maxY - OverlayLayout.shadowMargin }

    @Test func centersBelowTheStatusItem() throws {
        let anchor = NSRect(x: 1_200, y: 1_050, width: 60, height: 30)
        let frame = try #require(OverlayLayout.panelFrame(anchor: anchor, screens: [screen]))
        #expect(frame.midX == anchor.midX)
        #expect(cardTop(frame) == anchor.minY - OverlayLayout.anchorGap)
        #expect(frame.size == size)
    }

    @Test func staysOnScreenNearTheRightEdge() throws {
        let anchor = NSRect(x: 1_880, y: 1_050, width: 40, height: 30)
        let frame = try #require(OverlayLayout.panelFrame(anchor: anchor, screens: [screen]))
        #expect(frame.maxX - OverlayLayout.shadowMargin == screen.visibleFrame.maxX - OverlayLayout.screenInset)
    }

    @Test func usesTheScreenThatHoldsTheAnchor() throws {
        let second = OverlayLayout.Screen(
            frame: NSRect(x: 1_920, y: 0, width: 2_560, height: 1_440),
            visibleFrame: NSRect(x: 1_920, y: 0, width: 2_560, height: 1_410)
        )
        let anchor = NSRect(x: 3_000, y: 1_410, width: 60, height: 30)
        let frame = try #require(OverlayLayout.panelFrame(anchor: anchor, screens: [screen, second]))
        #expect(frame.midX == anchor.midX)
        #expect(cardTop(frame) == 1_410 - OverlayLayout.anchorGap)
    }

    @Test(arguments: [nil, NSRect.zero, NSRect(x: -5_000, y: -5_000, width: 60, height: 30)])
    func fallsBackToTopCenterOfFirstScreen(_ anchor: NSRect?) throws {
        let frame = try #require(OverlayLayout.panelFrame(anchor: anchor, screens: [screen]))
        #expect(frame.midX == screen.visibleFrame.midX)
        #expect(cardTop(frame) == screen.visibleFrame.maxY - OverlayLayout.anchorGap)
    }

    @Test func hasNoFrameWithoutScreens() {
        #expect(OverlayLayout.panelFrame(anchor: nil, screens: []) == nil)
    }

    @Test func panelNeverTakesFocusOrMouse() {
        let panel = OverlayPanel(size: size)
        #expect(!panel.canBecomeKey)
        #expect(!panel.canBecomeMain)
        #expect(panel.ignoresMouseEvents)
        #expect(panel.styleMask.contains(.nonactivatingPanel))
    }
}
