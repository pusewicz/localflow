import AppKit
import LocalFlowCore

public enum IdleState: Sendable, Equatable {
    case loading
    case ready
    case failed
}

public enum Pill {
    public static let height: CGFloat = 20
    public static let barWidth: CGFloat = 2.5
    public static let barGap: CGFloat = 2
    public static let barsStart: CGFloat = 26
    public static let barCount = LevelBars(repeating: 0).count
    public static let width = barsStart + CGFloat(barCount) * barWidth + CGFloat(barCount - 1) * barGap + 10

    static let micCenterX: CGFloat = 14
    static let minimumBarHeight: CGFloat = 2.5
    static let maximumBarHeight: CGFloat = 12
    static let dotSize: CGFloat = 2.5
    static let symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
}

public enum PillRenderer {
    public static func recording(levels: LevelBars) -> NSImage {
        let image = NSImage(size: NSSize(width: Pill.width, height: Pill.height), flipped: false) { rect in
            NSColor(white: 0.13, alpha: 1).setFill()
            NSBezierPath(roundedRect: rect, xRadius: Pill.height / 2, yRadius: Pill.height / 2).fill()

            let whiteSymbols = Pill.symbolConfiguration.applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
            drawMicrophone(configuration: whiteSymbols, fraction: 1)

            NSColor.systemGreen.setFill()
            for index in 0..<levels.count {
                let barHeight = Pill.minimumBarHeight + CGFloat(levels[index]) * (Pill.maximumBarHeight - Pill.minimumBarHeight)
                let bar = NSRect(x: barX(index), y: (Pill.height - barHeight) / 2, width: Pill.barWidth, height: barHeight)
                NSBezierPath(roundedRect: bar, xRadius: Pill.barWidth / 2, yRadius: Pill.barWidth / 2).fill()
            }
            return true
        }
        image.isTemplate = false
        image.accessibilityDescription = "LocalFlow recording"
        return image
    }

    public static func idle(_ state: IdleState) -> NSImage {
        let image = NSImage(size: NSSize(width: Pill.width, height: Pill.height), flipped: false) { _ in
            drawMicrophone(configuration: Pill.symbolConfiguration, fraction: 0.9)

            if state == .failed {
                drawWarning()
                return true
            }

            NSColor.black.withAlphaComponent(state == .loading ? 0.35 : 0.7).setFill()
            for index in 0..<Pill.barCount {
                let dot = NSRect(x: barX(index), y: (Pill.height - Pill.dotSize) / 2, width: Pill.dotSize, height: Pill.dotSize)
                NSBezierPath(ovalIn: dot).fill()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription =
            switch state {
            case .loading: "LocalFlow loading model"
            case .ready: "LocalFlow ready"
            case .failed: "LocalFlow needs attention"
            }
        return image
    }

    static func barX(_ index: Int) -> CGFloat {
        Pill.barsStart + CGFloat(index) * (Pill.barWidth + Pill.barGap)
    }

    private static func drawMicrophone(configuration: NSImage.SymbolConfiguration, fraction: CGFloat) {
        guard let mic = NSImage(systemSymbolName: "mic.fill", accessibilityDescription: nil)?.withSymbolConfiguration(configuration) else { return }
        let size = mic.size
        let rect = NSRect(x: Pill.micCenterX - size.width / 2, y: (Pill.height - size.height) / 2, width: size.width, height: size.height)
        mic.draw(in: rect, from: .zero, operation: .sourceOver, fraction: fraction)
    }

    private static func drawWarning() {
        guard
            let mark = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: nil)?
                .withSymbolConfiguration(Pill.symbolConfiguration)
        else { return }
        let size = mark.size
        let barsWidth = Pill.width - 10 - Pill.barsStart
        let rect = NSRect(x: Pill.barsStart + (barsWidth - size.width) / 2, y: (Pill.height - size.height) / 2, width: size.width, height: size.height)
        mark.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 0.9)
    }
}
