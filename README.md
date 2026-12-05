# LocalFlow

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/overlay-dark.png">
  <img src="docs/overlay-light.png" alt="LocalFlow live preview: a glass card under the menu bar shows the words as they are spoken">
</picture>

Local push-to-talk dictation for macOS. Hold F20, speak, release: text is pasted into the focused app.
ASR: Parakeet TDT 0.6B v2 (English) via FluidAudio on CoreML / Apple Neural Engine. Nothing leaves the machine
(after the one-time model download from Hugging Face).
Live preview: while the key is held, a glass card under the menu bar pill shows the words as they are recognised
(the newest 14 s of audio is re-transcribed about three times a second); after release it shows the pasted text.
Speech check: Silero VAD drops recordings without speech (keystrokes, silence) before ASR.
Cleanup: the Apple on-device model (FoundationModels) removes filler words and applies self-corrections. It runs only
when the transcript has fillers, corrections or repeats. If it is unavailable, fails or times out, the raw transcript
is pasted. Requires macOS 27+ with Apple Intelligence on.

    swift run -c release

Grant the host app (Terminal/iTerm/Ghostty) Microphone, Accessibility and Input Monitoring, then relaunch it.
The menu bar item shows what is missing and opens the right Privacy pane.

## Logs

Each dictation logs audio length, speech length, VAD, ASR and cleanup time and release-to-paste latency to stderr.
The same lines go to the unified log (subsystem `dev.localflow`); transcripts are private there:

    log stream --level info --predicate 'subsystem == "dev.localflow"'

## Offline transcription

Run audio files through the same pipeline without the menu bar app:

    swift run -c release LocalFlow --transcribe recording.wav

## Development

    script/build
    script/test
    swift format lint -r Sources Tests Package.swift
    swift run -c release LocalFlow --mic-check 2
    swift run LocalFlow --overlay-demo [listening-empty|listening|transcribing|done|FILE.wav] [light|dark] [--backdrop]
    script/screenshot

`script/build` and `script/test` print only diagnostics and the test summary; the full output is in
`.build/build.log` and `.build/test.log`. `--mic-check SECONDS [ROUNDS]` records rounds and reports capture timing, levels and release-to-transcript latency
with the live preview on (even rounds) and off. `--overlay-demo` plays a scripted dictation through the overlay,
optionally holding at one phase for screenshots or replaying an audio file through the real preview, and fails if LocalFlow ever took focus; `--backdrop` draws a staged desktop behind it.
`script/screenshot` uses that to regenerate `docs/overlay-light.png` and `docs/overlay-dark.png`.

| Target | Contents |
|---|---|
| `LocalFlowCore` | Pure logic: dictation pipeline, cleanup gate and validation, audio levels, lock-free sample ring, timeout, instance lock, logging |
| `LocalFlowServices` | System and model code: audio capture, resampling, Parakeet ASR, Silero VAD, FoundationModels cleanup, hotkey, paste, permissions |
| `LocalFlowApp` | Menu bar UI and app controller |
| `LocalFlow` | Executable entry point |
