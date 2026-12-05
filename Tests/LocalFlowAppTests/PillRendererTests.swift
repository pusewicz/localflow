import AppKit
import LocalFlowCore
import Testing

@testable import LocalFlowApp

struct PillRendererTests {
    @Test func barsFitInsidePill() {
        let lastBarEnd = PillRenderer.barX(Pill.barCount - 1) + Pill.barWidth
        #expect(lastBarEnd < Pill.width)
        #expect(Pill.barCount == LevelBars(repeating: 0).count)
    }

    @Test(arguments: [IdleState.loading, .ready, .failed])
    func idleImagesAreTemplatesWithFixedSize(_ state: IdleState) {
        let image = PillRenderer.idle(state)
        #expect(image.isTemplate)
        #expect(image.size == NSSize(width: Pill.width, height: Pill.height))
        #expect(image.accessibilityDescription?.isEmpty == false)
    }

    @Test func recordingImageIsColoredWithSameSize() {
        var levels = LevelBars(repeating: 0)
        levels[levels.count - 1] = 1
        let image = PillRenderer.recording(levels: levels)
        #expect(!image.isTemplate)
        #expect(image.size == NSSize(width: Pill.width, height: Pill.height))
    }

    @Test func recordingImageRendersGreenBars() throws {
        var levels = LevelBars(repeating: 1)
        levels[0] = 1
        let image = PillRenderer.recording(levels: levels)
        let rep = try #require(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(Pill.width * 2), pixelsHigh: Int(Pill.height * 2),
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
            ))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: Pill.width * 2, height: Pill.height * 2))
        NSGraphicsContext.restoreGraphicsState()

        let x = Int((PillRenderer.barX(0) + Pill.barWidth / 2) * 2)
        let color = try #require(rep.colorAt(x: x, y: Int(Pill.height)))
        #expect(color.greenComponent > 0.6)
        #expect(color.redComponent < 0.4)
    }
}
