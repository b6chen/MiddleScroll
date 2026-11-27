import Cocoa
import CoreGraphics

private final class AnchorIndicatorView: NSView {
    var horizontalEnabled: Bool = true {
        didSet { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        let circleRect = bounds.insetBy(dx: 2.0, dy: 2.0)
        let circlePath = NSBezierPath(ovalIn: circleRect)

        NSColor(calibratedWhite: 0.1, alpha: 0.78).setFill()
        circlePath.fill()

        NSColor(calibratedWhite: 1.0, alpha: 0.45).setStroke()
        circlePath.lineWidth = 1.5
        circlePath.stroke()

        // Center dot
        let center = NSPoint(x: bounds.midX, y: bounds.midY)
        let dotRect = NSRect(x: center.x - 2.5, y: center.y - 2.5, width: 5.0, height: 5.0)
        NSColor(calibratedWhite: 1.0, alpha: 0.92).setFill()
        NSBezierPath(ovalIn: dotRect).fill()

        // Directional chevrons
        NSColor(calibratedWhite: 1.0, alpha: 0.85).setStroke()
        let chevronOffset: CGFloat = 10.0
        let arm: CGFloat = 3.0

        drawChevron(at: NSPoint(x: center.x, y: center.y + chevronOffset), dx: arm, dy: -arm) // Up
        drawChevron(at: NSPoint(x: center.x, y: center.y - chevronOffset), dx: arm, dy: arm)  // Down

        if horizontalEnabled {
            drawHorizontalChevron(at: NSPoint(x: center.x - chevronOffset, y: center.y), dx: arm, dy: arm) // Left
            drawHorizontalChevron(at: NSPoint(x: center.x + chevronOffset, y: center.y), dx: -arm, dy: arm) // Right
        }
    }

    private func drawChevron(at tip: NSPoint, dx: CGFloat, dy: CGFloat) {
        let path = NSBezierPath()
        path.move(to: NSPoint(x: tip.x - dx, y: tip.y + dy))
        path.line(to: tip)
        path.line(to: NSPoint(x: tip.x + dx, y: tip.y + dy))
        path.lineWidth = 1.5
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.stroke()
    }

    private func drawHorizontalChevron(at tip: NSPoint, dx: CGFloat, dy: CGFloat) {
        let path = NSBezierPath()
        path.move(to: NSPoint(x: tip.x + dx, y: tip.y - dy))
        path.line(to: tip)
        path.line(to: NSPoint(x: tip.x + dx, y: tip.y + dy))
        path.lineWidth = 1.5
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.stroke()
    }
}

@MainActor
final class AnchorOverlayWindow {
    private let panelSize: CGFloat = 36.0
    private let panel: NSPanel
    private let indicatorView: AnchorIndicatorView

    init() {
        let frame = NSRect(x: 0, y: 0, width: panelSize, height: panelSize)
        panel = NSPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]

        indicatorView = AnchorIndicatorView(frame: frame)
        panel.contentView = indicatorView
    }

    func show(atCGPoint cgPoint: CGPoint, horizontalEnabled: Bool) {
        indicatorView.horizontalEnabled = horizontalEnabled

        // CGEvent coordinates have top-left origin on the main display;
        // Cocoa screen coordinates have bottom-left origin on the main display.
        let mainDisplayHeight = CGDisplayBounds(CGMainDisplayID()).height
        let cocoaX = cgPoint.x - panelSize / 2.0
        let cocoaY = (mainDisplayHeight - cgPoint.y) - panelSize / 2.0

        panel.setFrameOrigin(NSPoint(x: cocoaX, y: cocoaY))
        panel.orderFrontRegardless()
    }

    func hide() {
        panel.orderOut(nil)
    }
}
