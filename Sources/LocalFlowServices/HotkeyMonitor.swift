import CoreGraphics
import Foundation
import LocalFlowCore
import Synchronization

public enum HotkeyError: Error, Equatable, CustomStringConvertible {
    case eventTapUnavailable

    public var description: String {
        switch self {
        case .eventTapUnavailable:
            "could not create event tap: grant Accessibility and Input Monitoring to the host app (Terminal/iTerm) and relaunch"
        }
    }
}

public final class HotkeyMonitor: Sendable {
    /// F20 (keycode 90) is the push-to-talk key. Hold to record, release to transcribe + paste.
    public static let f20KeyCode: Int64 = 90

    private let context: HotkeyContext

    public init(keyCode: Int64, onChange: @escaping @Sendable (Bool) -> Void) {
        context = HotkeyContext(keyCode: keyCode, onChange: onChange)
    }

    public func start() throws(HotkeyError) {
        let mask: CGEventMask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
        guard
            let tap = CGEvent.tapCreate(
                tap: .cgSessionEventTap,
                place: .headInsertEventTap,
                options: .defaultTap,
                eventsOfInterest: mask,
                callback: hotkeyCallback,
                userInfo: Unmanaged.passUnretained(context).toOpaque()
            ),
            let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        else { throw .eventTapUnavailable }
        context.install(tap: tap, source: source)

        let thread = Thread { [context] in
            context.run()
        }
        thread.name = "dev.localflow.hotkey"
        thread.qualityOfService = .userInteractive
        thread.start()
    }
}

final class HotkeyContext: @unchecked Sendable {
    let keyCode: Int64
    let onChange: @Sendable (Bool) -> Void
    private let log = Log(category: "hotkey")
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var isDown = false

    init(keyCode: Int64, onChange: @escaping @Sendable (Bool) -> Void) {
        self.keyCode = keyCode
        self.onChange = onChange
    }

    func install(tap: CFMachPort, source: CFRunLoopSource) {
        self.tap = tap
        self.source = source
    }

    func run() {
        guard let tap, let source else { return }
        CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        CFRunLoopRun()
    }

    func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            log.info("event tap was disabled (\(type == .tapDisabledByTimeout ? "timeout" : "user input")); re-enabled")
            releaseIfKeyWasLost()
            return Unmanaged.passUnretained(event)
        }
        guard type == .keyDown || type == .keyUp,
            event.getIntegerValueField(.keyboardEventKeycode) == keyCode
        else { return Unmanaged.passUnretained(event) }
        update(down: type == .keyDown)
        return nil
    }

    private func releaseIfKeyWasLost() {
        guard isDown, !CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(keyCode)) else { return }
        log.info("push-to-talk key-up was lost while the tap was disabled; releasing")
        update(down: false)
    }

    private func update(down: Bool) {
        guard down != isDown else { return }
        isDown = down
        onChange(down)
    }
}

private func hotkeyCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let context = Unmanaged<HotkeyContext>.fromOpaque(userInfo).takeUnretainedValue()
    return context.handle(type: type, event: event)
}
