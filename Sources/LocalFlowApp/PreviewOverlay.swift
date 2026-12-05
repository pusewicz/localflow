import AppKit
import LocalFlowCore
import Observation
import SwiftUI

@Observable
final class OverlayModel {
  enum Phase: Equatable {
    case listening
    case transcribing
    case done(String)
  }

  var phase = Phase.listening
  var transcript = LiveTranscript()
  var isVisible = false
  var textWidth = OverlayLayout.minimumTextWidth
  var contentHeight = OverlayLayout.lineHeight
}

final class OverlayPanel: NSPanel {
  init(size: NSSize) {
    super.init(
      contentRect: NSRect(origin: .zero, size: size),
      styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered,
      defer: true
    )
    isFloatingPanel = true
    level = .statusBar
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    ignoresMouseEvents = true
    hidesOnDeactivate = false
    isOpaque = false
    backgroundColor = .clear
    hasShadow = false
    animationBehavior = .none
  }

  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
}

final class PreviewOverlay {
  static let doneDuration = Duration.milliseconds(1_300)
  static let fadeDuration = Duration.milliseconds(320)

  private let model = OverlayModel()
  private let anchor: () -> NSRect?
  private var panel: OverlayPanel?
  private var currentId: Int?
  private var hideTask: Task<Void, Never>?

  init(anchor: @escaping () -> NSRect?) {
    self.anchor = anchor
  }

  func begin(id: Int) {
    hideTask?.cancel()
    hideTask = nil
    currentId = id
    model.transcript = LiveTranscript()
    model.phase = .listening
    model.textWidth = OverlayLayout.minimumTextWidth
    model.contentHeight = OverlayLayout.lineHeight
    let panel = panel ?? makePanel()
    self.panel = panel
    let screens = NSScreen.screens.map { OverlayLayout.Screen(frame: $0.frame, visibleFrame: $0.visibleFrame) }
    if let frame = OverlayLayout.panelFrame(anchor: anchor(), screens: screens) {
      panel.setFrame(frame, display: false)
    }
    panel.orderFrontRegardless()
    model.isVisible = true
  }

  func update(id: Int, transcript: LiveTranscript) {
    guard id == currentId else { return }
    switch model.phase {
    case .listening, .transcribing: model.transcript = transcript
    case .done: break
    }
  }

  func transcribing(id: Int) {
    guard id == currentId else { return }
    model.phase = .transcribing
  }

  func finish(id: Int, text: String?) {
    guard id == currentId else { return }
    if let text {
      model.phase = .done(text)
      hide(after: Self.doneDuration)
    } else {
      hide(after: .zero)
    }
  }

  private func hide(after delay: Duration) {
    hideTask?.cancel()
    hideTask = Task { [weak self] in
      try? await Task.sleep(for: delay)
      guard !Task.isCancelled, let self else { return }
      self.model.isVisible = false
      try? await Task.sleep(for: Self.fadeDuration)
      guard !Task.isCancelled else { return }
      self.panel?.orderOut(nil)
      self.currentId = nil
    }
  }

  private func makePanel() -> OverlayPanel {
    let panel = OverlayPanel(size: OverlayLayout.panelSize)
    let host = NSHostingView(rootView: OverlayView(model: model))
    host.frame = NSRect(origin: .zero, size: OverlayLayout.panelSize)
    host.autoresizingMask = [.width, .height]
    panel.contentView = host
    return panel
  }
}

struct OverlayView: View {
  let model: OverlayModel
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    card
      .opacity(model.isVisible ? 1 : 0)
      .scaleEffect(model.isVisible || reduceMotion ? 1 : 0.94, anchor: .top)
      .offset(y: model.isVisible || reduceMotion ? 0 : -8)
      .padding(OverlayLayout.shadowMargin)
      .frame(width: OverlayLayout.panelSize.width, height: OverlayLayout.panelSize.height, alignment: .top)
      .animation(reduceMotion ? .linear(duration: 0.15) : .spring(duration: 0.32, bounce: 0.18), value: model.isVisible)
  }

  private var card: some View {
    HStack(alignment: .top, spacing: OverlayLayout.indicatorSpacing) {
      indicator
        .frame(width: OverlayLayout.indicatorWidth, height: 18)
      caption
    }
    .padding(.horizontal, OverlayLayout.horizontalPadding)
    .padding(.vertical, 12)
    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: OverlayLayout.cardCornerRadius, style: .continuous))
    .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
    .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: model.phase)
  }

  private var visibleHeight: CGFloat { min(model.contentHeight, OverlayLayout.maximumTextHeight) }
  private var scrollOffset: CGFloat { max(model.contentHeight - OverlayLayout.maximumTextHeight, 0) }

  private var caption: some View {
    captionText
      .font(.system(size: OverlayLayout.fontSize))
      .lineSpacing(OverlayLayout.lineSpacing)
      .multilineTextAlignment(.leading)
      .fixedSize(horizontal: false, vertical: true)
      .contentTransition(.identity)
      .onGeometryChange(for: CGSize.self) {
        $0.size
      } action: {
        measured($0)
      }
      .frame(width: OverlayLayout.maximumTextWidth, alignment: .topLeading)
      .offset(y: -scrollOffset)
      .frame(width: model.textWidth, height: visibleHeight, alignment: .topLeading)
      .clipped()
      .mask {
        VStack(spacing: 0) {
          LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
            .frame(height: scrollOffset > 0 ? OverlayLayout.fadeHeight : 0)
          Rectangle()
        }
      }
  }

  private func measured(_ size: CGSize) {
    let wraps = size.height > OverlayLayout.lineHeight + 0.5
    let width = wraps ? OverlayLayout.maximumTextWidth : min(max(model.textWidth, size.width.rounded(.up)), OverlayLayout.maximumTextWidth)
    let height: CGFloat
    switch model.phase {
    case .listening, .transcribing: height = max(model.contentHeight, size.height)
    case .done: height = size.height
    }
    guard width != model.textWidth || height != model.contentHeight else { return }
    withAnimation(reduceMotion ? nil : .smooth(duration: 0.4)) {
      model.textWidth = width
      model.contentHeight = height
    }
  }

  @ViewBuilder
  private var indicator: some View {
    switch model.phase {
    case .listening:
      Image(systemName: "waveform")
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(.green)
        .symbolEffect(.variableColor.iterative, options: .repeating, isActive: !reduceMotion)
        .transition(.opacity)
    case .transcribing:
      ProgressView()
        .controlSize(.small)
        .scaleEffect(0.75)
        .transition(.opacity)
    case .done:
      Image(systemName: "checkmark.circle.fill")
        .font(.system(size: 14, weight: .semibold))
        .foregroundStyle(.green)
        .transition(.scale(scale: 0.6).combined(with: .opacity))
    }
  }

  private var captionText: Text {
    switch model.phase {
    case .listening:
      model.transcript.isEmpty ? Text("Listening…").foregroundStyle(.secondary) : transcriptText
    case .transcribing:
      model.transcript.isEmpty ? Text("Transcribing…").foregroundStyle(.secondary) : transcriptText
    case .done(let text):
      Text(text).foregroundStyle(.primary)
    }
  }

  private var transcriptText: Text {
    let transcript = model.transcript
    let stable = Text(transcript.stable.joined(separator: " ")).foregroundStyle(.primary)
    let separator = transcript.stable.isEmpty || transcript.tentative.isEmpty ? "" : " "
    let tentative = Text(separator + transcript.tentative.joined(separator: " ")).foregroundStyle(.secondary)
    return Text("\(stable)\(tentative)")
  }
}
