import AppKit
import LocalFlowCore
import LocalFlowServices

public enum LocalFlowMain {
    public static func run() {
        let arguments = CommandLine.arguments.dropFirst()
        if arguments.first == "--transcribe" {
            let paths = Array(arguments.dropFirst())
            Task {
                exit(await FileTranscription.run(paths: paths))
            }
            dispatchMain()
        }
        if arguments.first == "--overlay-demo" {
            OverlayDemo.run(holdAt: arguments.dropFirst().first, appearance: arguments.dropFirst(2).first)
        }
        if arguments.first == "--mic-check" {
            let seconds = arguments.dropFirst().first.flatMap(Double.init) ?? 2
            Task {
                exit(await MicCheck.run(seconds: seconds, rounds: arguments.dropFirst(2).first.flatMap(Int.init) ?? 4))
            }
            dispatchMain()
        }

        let log = Log(category: "app")
        let lock: InstanceLock
        do {
            lock = try InstanceLock(path: InstanceLock.defaultPath)
        } catch {
            log.error("\(error)")
            exit(1)
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let controller = AppController(instanceLock: lock)
        app.delegate = controller
        withExtendedLifetime(controller) {
            app.run()
        }
    }
}

final class AppController: NSObject, NSApplicationDelegate {
    enum Phase: Equatable {
        case loading
        case ready
        case failed(String)
    }

    struct ActiveRecording {
        var id: Int
        var start: Task<Void, any Error>
    }

    static let maximumRecording = Duration.seconds(300)
    static let waveformInterval = 1.0 / 30

    private let log = Log(category: "app")
    private let instanceLock: InstanceLock
    private let statusItem = NSStatusBar.system.statusItem(withLength: Pill.width)
    private let statusLine = NSMenuItem(title: "Loading models…", action: nil, keyEquivalent: "")
    private let settingsItem = NSMenuItem(title: "Open Privacy Settings…", action: #selector(openSettings), keyEquivalent: "")
    private let recorder = AudioRecorder()
    private let recognizer = SpeechRecognizer()
    private let detector = SpeechDetector()
    private let paster = Paster()

    private var hotkey: HotkeyMonitor?
    private var phase = Phase.loading
    private var settingsPane = Permissions.Pane.microphone
    private var cleanupEnabled = false
    private var lastTaskId = 0
    private var activeRecording: ActiveRecording?
    private var pendingStop: Task<Recording?, Never>?
    private var pipelineTail: Task<Void, Never>?
    private var recordingLimit: Task<Void, Never>?
    private var previewTask: Task<Void, Never>?
    private lazy var overlay = PreviewOverlay { [weak self] in self?.statusItem.button?.window?.frame }
    private var waveformTimer: Timer?
    private var lastLevelGeneration = -1

    init(instanceLock: consuming InstanceLock) {
        self.instanceLock = instanceLock
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()
        showIdle(.loading)

        _ = Permissions.requestAccessibility()
        startHotkey()
        Task { await checkMicrophone() }
        startCleanup()
        Task { await loadDetector() }
        Task { await loadRecognizer() }
    }

    private func buildMenu() {
        let menu = NSMenu()
        statusLine.isEnabled = false
        menu.addItem(statusLine)
        settingsItem.target = self
        settingsItem.isHidden = true
        menu.addItem(settingsItem)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit LocalFlow", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu
    }

    private func startHotkey() {
        let monitor = HotkeyMonitor(keyCode: HotkeyMonitor.f20KeyCode) { [weak self] down in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.hotkeyChanged(down: down) }
            }
        }
        do {
            try monitor.start()
            hotkey = monitor
        } catch {
            fail(error.description, pane: .inputMonitoring)
        }
    }

    private func checkMicrophone() async {
        guard await Permissions.requestMicrophone() else {
            fail("Microphone access denied", pane: .microphone)
            return
        }
        log.info("microphone access: true")
        do {
            try await recorder.prepare()
        } catch {
            fail("Audio input unavailable: \(error)", pane: nil)
        }
    }

    private func startCleanup() {
        guard TextCleaner.isAvailable else {
            log.info("cleanup model unavailable (\(TextCleaner.availabilityDescription)); pasting raw transcripts")
            return
        }
        log.info("loading cleanup model")
        TextCleaner.prewarm()
        cleanupEnabled = true
    }

    private func loadDetector() async {
        let clock = ContinuousClock()
        let start = clock.now
        log.info("loading VAD model (downloads on first run)")
        do {
            try await detector.load()
            try await detector.warmUp()
            log.info("VAD ready in \(Self.seconds(clock.now - start))s")
        } catch {
            log.error("VAD load failed, speech check off: \(error)")
        }
    }

    private func loadRecognizer() async {
        let clock = ContinuousClock()
        let start = clock.now
        log.info("loading model (downloads on first run)")
        do {
            try await recognizer.load()
            let loaded = clock.now
            try await recognizer.warmUp()
            log.info("model ready in \(Self.seconds(loaded - start))s (warm-up \(Self.seconds(clock.now - loaded))s)")
            guard phase == .loading else { return }
            phase = .ready
            statusLine.title = "Ready: hold F20 to dictate"
            showIdle(.ready)
        } catch {
            fail("Model failed to load: \(error)", pane: nil)
        }
    }

    private func fail(_ reason: String, pane: Permissions.Pane?) {
        log.error(reason)
        phase = .failed(reason)
        statusLine.title = reason
        if let pane {
            settingsPane = pane
            settingsItem.isHidden = false
        }
        if activeRecording == nil { showIdle(.failed) }
    }

    @objc private func openSettings() {
        Permissions.openSettings(settingsPane)
    }

    private func hotkeyChanged(down: Bool) {
        if down { pressed() } else { released() }
    }

    private func pressed() {
        switch phase {
        case .loading:
            log.info("model still loading (menu bar pill shows faint dots until ready); ignoring key")
            return
        case .failed(let reason):
            log.info("not recording: \(reason)")
            return
        case .ready:
            break
        }
        guard activeRecording == nil else { return }

        lastTaskId += 1
        let id = lastTaskId
        let previousStop = pendingStop
        let pressedAt = ContinuousClock.now
        let start = Task { [weak self, recorder, log] in
            _ = await previousStop?.value
            do {
                try await recorder.start()
            } catch {
                log.error("#\(id) record start failed: \(error)")
                if let self, self.activeRecording?.id == id {
                    self.showIdle(.failed)
                    self.overlay.finish(id: id, text: nil)
                }
                throw error
            }
            let latency = Int(DictationPipeline.milliseconds(ContinuousClock.now - pressedAt))
            log.info("#\(id) recording (mic on after \(latency) ms)")
        }
        activeRecording = ActiveRecording(id: id, start: start)
        showRecording()
        overlay.begin(id: id)
        startPreview(id: id, after: start)

        recordingLimit = Task { [weak self] in
            try? await Task.sleep(for: Self.maximumRecording)
            guard !Task.isCancelled, let self, self.activeRecording?.id == id else { return }
            self.log.info("#\(id) reached the \(Self.maximumRecording) limit; stopping")
            self.released()
        }
    }

    private func released() {
        guard let active = activeRecording else { return }
        activeRecording = nil
        recordingLimit?.cancel()
        recordingLimit = nil
        previewTask?.cancel()
        previewTask = nil
        showIdle(phase == .ready ? .ready : .failed)
        overlay.transcribing(id: active.id)

        let clock = ContinuousClock()
        let releasedAt = clock.now
        let id = active.id
        let stop = Task { [recorder, log] () -> Recording? in
            guard (try? await active.start.value) != nil else { return nil }
            do {
                return try await recorder.stop()
            } catch {
                log.error("#\(id) record stop failed: \(error)")
                return nil
            }
        }
        pendingStop = stop

        let previous = pipelineTail
        let stages = makeStages()
        pipelineTail = Task { [paster, log, overlay] in
            guard let recording = await stop.value else {
                overlay.finish(id: id, text: nil)
                await previous?.value
                return
            }
            if recording.droppedSamples > 0 {
                log.error("#\(id) dropped \(recording.droppedSamples) samples (audio buffer overflow)")
            }
            if recording.engineStoppedEarly {
                log.error("#\(id) audio engine stopped during recording (input device changed?)")
            }
            let report = await DictationPipeline.run(recording.samples, stages: stages)
            await previous?.value
            if let text = report.textToInsert {
                paster.paste(text)
            }
            overlay.finish(id: id, text: report.textToInsert)
            let releaseToPaste = DictationPipeline.milliseconds(clock.now - releasedAt)
            for line in DictationSummary.lines(id: id, report: report, releaseToPasteMilliseconds: releaseToPaste) {
                if let privateText = line.privateText {
                    log.info(line.message, privateText: privateText)
                } else {
                    log.info(line.message)
                }
            }
        }
    }

    private func startPreview(id: Int, after start: Task<Void, any Error>) {
        let stages = makeStages(cleanup: false)
        previewTask = Task { [recorder, log, overlay] in
            guard (try? await start.value) != nil else { return }
            let end = await LivePreview.run(
                audio: { await recorder.previewAudio(maximumSamples: $0) },
                stages: stages,
                publish: { transcript in await overlay.update(id: id, transcript: transcript) }
            )
            if case .failed(let reason) = end {
                log.error("#\(id) live preview stopped: \(reason)")
            }
        }
    }

    private func makeStages(cleanup: Bool = true) -> DictationStages {
        let detector = detector
        let recognizer = recognizer
        let clean: (@Sendable (String) async throws -> String)? =
            cleanup && cleanupEnabled ? { @Sendable transcript in try await TextCleaner.clean(transcript) } : nil
        return DictationStages(
            detectSpeech: { try await detector.speechSeconds($0) },
            transcribe: { try await recognizer.transcribe($0) },
            clean: clean
        )
    }

    private func showIdle(_ state: IdleState) {
        waveformTimer?.invalidate()
        waveformTimer = nil
        statusItem.button?.title = ""
        statusItem.button?.image = PillRenderer.idle(state)
    }

    private func showRecording() {
        statusItem.button?.title = ""
        lastLevelGeneration = -1
        updateWaveform()
        let timer = Timer(timeInterval: Self.waveformInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateWaveform() }
        }
        RunLoop.main.add(timer, forMode: .common)
        waveformTimer = timer
    }

    private func updateWaveform() {
        let snapshot = recorder.levels()
        guard snapshot.generation != lastLevelGeneration else { return }
        lastLevelGeneration = snapshot.generation
        statusItem.button?.image = PillRenderer.recording(levels: snapshot.bars)
    }

    private static func seconds(_ duration: Duration) -> String {
        (DictationPipeline.milliseconds(duration) / 1000).formatted(.number.precision(.fractionLength(1)).locale(.init(identifier: "en_US_POSIX")))
    }
}
