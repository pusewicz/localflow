import AppKit
import SwiftUI

struct DemoBackdrop: View {
  static let regionSize = CGSize(width: 960, height: 270)

  let pill: NSImage
  let pillOrigin: CGPoint
  let menuBarHeight: CGFloat

  private var centerX: CGFloat { pillOrigin.x + pill.size.width / 2 }
  private var regionMinX: CGFloat { centerX - Self.regionSize.width / 2 }

  @Environment(\.colorScheme) private var colorScheme

  var body: some View {
    ZStack(alignment: .topLeading) {
      wallpaper
      editorWindow
        .frame(width: 720, height: 360)
        .offset(x: centerX - 360, y: menuBarHeight + 62)
      menuBar
    }
    .ignoresSafeArea()
  }

  private var wallpaper: some View {
    let colors: [Color] =
      colorScheme == .dark
      ? [
        Color(red: 0.06, green: 0.07, blue: 0.16), Color(red: 0.13, green: 0.10, blue: 0.30), Color(red: 0.05, green: 0.16, blue: 0.24),
        Color(red: 0.20, green: 0.12, blue: 0.34), Color(red: 0.08, green: 0.28, blue: 0.36), Color(red: 0.30, green: 0.14, blue: 0.30),
        Color(red: 0.04, green: 0.10, blue: 0.20), Color(red: 0.12, green: 0.20, blue: 0.32), Color(red: 0.18, green: 0.08, blue: 0.22),
      ]
      : [
        Color(red: 0.80, green: 0.88, blue: 1.00), Color(red: 0.93, green: 0.84, blue: 0.98), Color(red: 1.00, green: 0.86, blue: 0.80),
        Color(red: 0.72, green: 0.86, blue: 0.98), Color(red: 0.98, green: 0.90, blue: 0.94), Color(red: 1.00, green: 0.80, blue: 0.70),
        Color(red: 0.66, green: 0.80, blue: 0.96), Color(red: 0.84, green: 0.80, blue: 0.98), Color(red: 0.98, green: 0.76, blue: 0.78),
      ]
    return MeshGradient(
      width: 3,
      height: 3,
      points: [[0, 0], [0.5, 0], [1, 0], [0, 0.5], [0.45, 0.55], [1, 0.5], [0, 1], [0.5, 1], [1, 1]],
      colors: colors
    )
  }

  private var menuBar: some View {
    ZStack(alignment: .topLeading) {
      Rectangle()
        .fill(colorScheme == .dark ? Color.black.opacity(0.35) : Color.white.opacity(0.45))
        .frame(height: menuBarHeight)
      HStack(spacing: 18) {
        Image(systemName: "apple.logo").font(.system(size: 14, weight: .medium))
        Text("Editor").fontWeight(.bold)
        Text("File")
        Text("Edit")
        Text("Format")
        Text("View")
        Text("Window")
      }
      .font(.system(size: 13))
      .frame(height: menuBarHeight)
      .offset(x: regionMinX + 20)
      Image(nsImage: pill)
        .frame(width: pill.size.width, height: menuBarHeight)
        .offset(x: pillOrigin.x)
      HStack(spacing: 16) {
        Image(systemName: "wifi")
        Image(systemName: "battery.75percent")
        Image(systemName: "magnifyingglass")
        Text("Sat 5 Dec  9:41")
      }
      .font(.system(size: 13, weight: .medium))
      .frame(height: menuBarHeight)
      .offset(x: pillOrigin.x + pill.size.width + 18)
    }
    .foregroundStyle(.primary)
  }

  private var editorWindow: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 8) {
        Circle().fill(Color(red: 1.00, green: 0.37, blue: 0.34)).frame(width: 12, height: 12)
        Circle().fill(Color(red: 1.00, green: 0.74, blue: 0.18)).frame(width: 12, height: 12)
        Circle().fill(Color(red: 0.16, green: 0.79, blue: 0.25)).frame(width: 12, height: 12)
        Spacer()
      }
      .padding(.horizontal, 14)
      .frame(height: 40)
      Divider()
      VStack(alignment: .leading, spacing: 12) {
        Text("Thursday sync").font(.system(size: 20, weight: .bold))
        Text("The beta build is ready and the release notes are in review. Marketing has the final screenshots.")
        Text("Open questions: pricing page copy, and who owns the support macros after launch.")
        HStack(spacing: 0) {
          Text("Next steps: ")
          Rectangle().fill(Color.accentColor).frame(width: 2, height: 18)
        }
      }
      .font(.system(size: 14))
      .lineSpacing(3)
      .padding(22)
      Spacer()
    }
    .background(colorScheme == .dark ? Color(white: 0.14) : Color.white)
    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.primary.opacity(0.1)))
    .shadow(color: .black.opacity(colorScheme == .dark ? 0.5 : 0.18), radius: 30, y: 16)
  }
}

enum DemoBackdropWindow {
  static func show(pill: NSImage, anchor: NSRect, on screen: NSScreen) -> (panel: OverlayPanel, region: CGRect) {
    let menuBarHeight = NSStatusBar.system.thickness
    let pillOrigin = CGPoint(x: anchor.minX - screen.frame.minX + (anchor.width - pill.size.width) / 2, y: 0)
    let panel = OverlayPanel(size: screen.frame.size)
    panel.setFrame(screen.frame, display: false)
    panel.contentView = NSHostingView(rootView: DemoBackdrop(pill: pill, pillOrigin: pillOrigin, menuBarHeight: menuBarHeight))
    panel.orderFrontRegardless()
    let size = DemoBackdrop.regionSize
    let region = CGRect(x: anchor.midX - size.width / 2, y: 0, width: size.width, height: size.height)
    return (panel, region)
  }
}
