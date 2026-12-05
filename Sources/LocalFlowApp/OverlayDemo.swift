import AppKit
import LocalFlowCore
import LocalFlowServices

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
        setvbuf(stdout, nil, _IOLBF, 0)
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

        if let hold, hold.hasSuffix(".wav") || hold.hasSuffix(".m4a") || hold.hasSuffix(".aiff") {
            Task {
                let frontmostBefore = frontmost()
                try? await Task.sleep(for: .milliseconds(600))
                await replay(path: hold, overlay: overlay, statusItem: statusItem)
                finish(frontmostBefore)
            }
            withExtendedLifetime((statusItem, overlay)) {
                app.run()
            }
            return
        }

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
            printAnchor(statusItem)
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

    private static func replay(path: String, overlay: PreviewOverlay, statusItem: NSStatusItem) async {
        let detector = SpeechDetector()
        let recognizer = SpeechRecognizer()
        let samples: [Float]
        do {
            try await detector.load()
            try await recognizer.load()
            try await detector.warmUp()
            try await recognizer.warmUp()
            samples = try await AudioFile.readMono(url: URL(filePath: path), sampleRate: Double(DictationPipeline.sampleRate))
        } catch {
            print("replay setup failed: \(error)")
            return
        }
        let clean: (@Sendable (String) async throws -> String)? =
            TextCleaner.isAvailable ? { @Sendable transcript in try await TextCleaner.clean(transcript) } : nil
        let stages = DictationStages(
            detectSpeech: { try await detector.speechSeconds($0) },
            transcribe: { try await recognizer.transcribe($0) },
            clean: nil
        )

        statusItem.button?.image = PillRenderer.recording(levels: LevelBars(repeating: 0.5))
        overlay.begin(id: 1)
        printAnchor(statusItem)
        let started = ContinuousClock.now
        let maximumWords = OverlayLayout.maximumWords
        let end = await LivePreview.run(
            audio: { maximumSamples in
                let elapsed = DictationPipeline.milliseconds(ContinuousClock.now - started) / 1000
                let available = Int(elapsed * Double(DictationPipeline.sampleRate))
                guard available < samples.count else { return nil }
                let start = max(available - maximumSamples, 0)
                return PreviewAudio(samples: Array(samples[start..<available]), isCropped: start > 0, totalSamples: available)
            },
            stages: stages,
            publish: { transcript in
                let elapsed = DictationPipeline.milliseconds(ContinuousClock.now - started) / 1000
                let tail = transcript.tail(maximumWords: maximumWords)
                print(
                    "t=\(elapsed.formatted(.number.precision(.fractionLength(1)))) \(tail.isTruncated ? "… " : "")\(tail.stable.joined(separator: " ")) [\(tail.tentative.joined(separator: " "))]"
                )
                await overlay.update(id: 1, transcript: transcript)
            }
        )
        print("preview ended: \(end)")

        statusItem.button?.image = PillRenderer.idle(.ready)
        overlay.transcribing(id: 1)
        let finalStages = DictationStages(detectSpeech: stages.detectSpeech, transcribe: stages.transcribe, clean: clean)
        let report = await DictationPipeline.run(samples, stages: finalStages)
        print("final: \(report.textToInsert ?? "none")")
        overlay.finish(id: 1, text: report.textToInsert)
        try? await Task.sleep(for: .seconds(2))
    }

    private static func printAnchor(_ statusItem: NSStatusItem) {
        guard let anchor = statusItem.button?.window?.frame, let screen = NSScreen.screens.first else { return }
        print("anchor top-left: \(Int(anchor.midX)),\(Int(screen.frame.maxY - anchor.maxY))")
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
