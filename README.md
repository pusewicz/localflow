# LocalFlow

Local push-to-talk dictation for macOS. Hold F20, speak, release: text is pasted into the focused app.
ASR: Parakeet TDT 0.6B v2 (English) via FluidAudio on CoreML / Apple Neural Engine. Nothing leaves the machine
(after the one-time model download from Hugging Face).
Cleanup: the Apple on-device model (FoundationModels) removes filler words and applies self-corrections. If it is
unavailable, fails or times out, the raw transcript is pasted. Requires macOS 27+ with Apple Intelligence on.

    swift run -c release

Grant the host app (Terminal/iTerm/Ghostty) Microphone, Accessibility and Input Monitoring, then relaunch it.
Watch stderr: each dictation logs audio length, ASR time, cleanup time and release-to-paste latency.
