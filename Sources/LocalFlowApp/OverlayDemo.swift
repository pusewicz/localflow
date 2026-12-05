import AppKit
import LocalFlowCore

enum OverlayDemo {
    static let hypotheses = [
        "Hey",
        "Hey can you",
        "Hey, can you send the",
        "Hey, can you send the report to",
        "Hey, can you send the report to Anna by for",
        "Hey, can you send the report to Anna by four today",
        "Hey, can you send the report to Anna by four today and copy the design team",
    ]
    static let finalText = "Hey, can you send the report to Anna by four today and copy the design team?"

    static func run(holdAt hold: String?, appearance: String?) {
        let app = NSApplication.shared
        if appearance == "dark" { app.appearance = NSAppearance(named: .darkAqua) }
        if appearance == "light" { app.appearance = NSAppearance(named: .aqua) }
        app.setActivationPolicy(.accessory)
        let statusItem = NSStatusBar.system.statusItem(withLength: Pill.width)
        statusItem.button?.image = PillRenderer.idle(.ready)
        let overlay = PreviewOverlay(anchor: { statusItem.button?.window?.frame })

        let focusTimer = Timer(timeInterval: 0.02, repeats: true) { _ in
            MainActor.assumeIsolated { sampleFocus() }
        }
        RunLoop.main.add(focusTimer, forMode: .common)

        Task {
            let frontmostBefore = frontmost()
            print("frontmost before: \(frontmostBefore)")
            try? await Task.sleep(for: .milliseconds(600))

            var levels = LevelBars(repeating: 0.2)
            levels[3] = 0.7
            levels[4] = 0.9
            levels[5] = 0.5
            statusItem.button?.image = PillRenderer.recording(levels: levels)
            overlay.begin(id: 1)
            if let anchor = statusItem.button?.window?.frame, let screen = NSScreen.screens.first {
                print(
                    "anchor top-left: \(Int(anchor.midX)),\(Int(screen.frame.maxY - anchor.maxY)) screen \(Int(screen.frame.width))x\(Int(screen.frame.height))"
                )
            }
            if await holding("listening-empty", hold) { return finish(frontmostBefore) }

            var transcript = LiveTranscript()
            for hypothesis in hypotheses {
                try? await Task.sleep(for: .milliseconds(450))
                transcript.update(hypothesis, isCropped: false)
                overlay.update(id: 1, transcript: transcript)
            }
            if await holding("listening", hold) { return finish(frontmostBefore) }

            statusItem.button?.image = PillRenderer.idle(.ready)
            overlay.transcribing(id: 1)
            try? await Task.sleep(for: .milliseconds(500))
            if await holding("transcribing", hold) { return finish(frontmostBefore) }

            overlay.finish(id: 1, text: finalText)
            if await holding("done", hold) { return finish(frontmostBefore) }
            try? await Task.sleep(for: .seconds(2))
            finish(frontmostBefore)
        }
        withExtendedLifetime((statusItem, overlay)) {
            app.run()
        }
    }

    private static func holding(_ phase: String, _ hold: String?) async -> Bool {
        guard phase == hold else { return false }
        print("holding at \(phase)")
        try? await Task.sleep(for: .seconds(6))
        return true
    }

    private static var samples = 0
    private static var samplesWithFocus = 0

    private static func sampleFocus() {
        samples += 1
        let ownPid = ProcessInfo.processInfo.processIdentifier
        if NSApp.isActive || NSApp.keyWindow != nil || NSWorkspace.shared.frontmostApplication?.processIdentifier == ownPid {
            samplesWithFocus += 1
        }
    }

    private static func finish(_ frontmostBefore: String) {
        print("frontmost after: \(frontmost())")
        print("LocalFlow active or key in \(samplesWithFocus) of \(samples) samples")
        exit(samplesWithFocus == 0 ? 0 : 1)
    }

    private static func frontmost() -> String {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "none"
    }
}
