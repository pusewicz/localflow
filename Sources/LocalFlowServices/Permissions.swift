import AVFoundation
import AppKit
import ApplicationServices

public enum Permissions {
  public enum Pane: String, Sendable {
    case microphone = "Privacy_Microphone"
    case accessibility = "Privacy_Accessibility"
    case inputMonitoring = "Privacy_ListenEvent"
  }

  public static func requestMicrophone() async -> Bool {
    await AVAudioApplication.requestRecordPermission()
  }

  public static func requestAccessibility() -> Bool {
    // Prompts for Accessibility (needed for the event tap and to post Cmd+V) if not yet granted.
    AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
  }

  public static var isAccessibilityTrusted: Bool {
    AXIsProcessTrusted()
  }

  @MainActor
  public static func openSettings(_ pane: Pane) {
    guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane.rawValue)") else { return }
    NSWorkspace.shared.open(url)
  }
}
