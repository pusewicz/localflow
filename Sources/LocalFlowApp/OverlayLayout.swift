import AppKit

enum OverlayLayout {
  static let cardWidth: CGFloat = 400
  static let minimumCardWidth: CGFloat = 150
  static let cardCornerRadius: CGFloat = 20
  static let shadowMargin: CGFloat = 18
  static let anchorGap: CGFloat = 6
  static let screenInset: CGFloat = 8
  static let fontSize: CGFloat = 14
  static let lineSpacing: CGFloat = 2
  static let maximumLines = 3
  static let fadeHeight: CGFloat = 12
  static let horizontalPadding: CGFloat = 16
  static let indicatorWidth: CGFloat = 16
  static let indicatorSpacing: CGFloat = 10
  static let maximumTextWidth = cardWidth - horizontalPadding * 2 - indicatorWidth - indicatorSpacing
  static let minimumTextWidth = minimumCardWidth - horizontalPadding * 2 - indicatorWidth - indicatorSpacing
  static let lineHeight: CGFloat = {
    let font = NSFont.systemFont(ofSize: fontSize)
    return (font.ascender - font.descender + font.leading).rounded(.up)
  }()
  static let maximumTextHeight = lineHeight * CGFloat(maximumLines) + lineSpacing * CGFloat(maximumLines - 1)
  static let panelSize = NSSize(width: cardWidth + shadowMargin * 2, height: 150)

  struct Screen: Equatable {
    var frame: NSRect
    var visibleFrame: NSRect
  }

  static func panelFrame(anchor: NSRect?, screens: [Screen]) -> NSRect? {
    guard let fallback = screens.first else { return nil }
    let size = panelSize
    if let anchor, !anchor.isEmpty,
      let screen = screens.first(where: { $0.frame.contains(NSPoint(x: anchor.midX, y: anchor.midY)) })
    {
      let minimumX = screen.visibleFrame.minX + screenInset - shadowMargin
      let maximumX = screen.visibleFrame.maxX - screenInset + shadowMargin - size.width
      let x = min(max(anchor.midX - size.width / 2, minimumX), maximumX)
      let top = min(anchor.minY, screen.visibleFrame.maxY) - anchorGap + shadowMargin
      return NSRect(x: x, y: top - size.height, width: size.width, height: size.height)
    }
    let visible = fallback.visibleFrame
    let top = visible.maxY - anchorGap + shadowMargin
    return NSRect(x: visible.midX - size.width / 2, y: top - size.height, width: size.width, height: size.height)
  }
}
