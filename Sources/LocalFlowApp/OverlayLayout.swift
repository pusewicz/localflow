import AppKit

enum OverlayLayout {
    static let cardWidth: CGFloat = 400
    static let minimumCardWidth: CGFloat = 150
    static let cardCornerRadius: CGFloat = 20
    static let shadowMargin: CGFloat = 18
    static let anchorGap: CGFloat = 6
    static let screenInset: CGFloat = 8
    static let maximumWords = 30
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
