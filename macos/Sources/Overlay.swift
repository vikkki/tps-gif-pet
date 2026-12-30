import AppKit

/// These panels never become key. Clicking the pet leaves typing focus in Codex.
final class FloatingPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
        animationBehavior = .none
        isExcludedFromWindowsMenu = true
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class PetView: NSView {
    private var picture: CGImage?
    private var flippedHorizontally = false
    private var angle = 0.0
    private var rotationDiameterRatio: CGFloat?
    private var badge = ""
    private var active = false
    var requestMenu: (() -> NSMenu)?
    var onClick: (() -> Void)?
    var didDrag: ((CGRect) -> Void)?
    private var start: CGPoint?
    private var origin = CGPoint.zero
    private(set) var dragging = false
    var pressed: Bool { start != nil }
    static let badgeHeight: CGFloat = 20

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func rightMouseDown(with event: NSEvent) {
        if let menu = requestMenu?() { NSMenu.popUpContextMenu(menu, with: event, for: self) }
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { rightMouseDown(with: event); return }
        start = NSEvent.mouseLocation
        origin = window?.frame.origin ?? .zero
        dragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start, let window else { return }
        let p = NSEvent.mouseLocation
        let dx = p.x - start.x, dy = p.y - start.y
        guard dragging || hypot(dx, dy) >= 3 else { return }
        dragging = true
        NSCursor.closedHand.set()
        window.setFrameOrigin(CGPoint(x: origin.x + dx, y: origin.y + dy))
    }

    override func mouseUp(with event: NSEvent) {
        guard start != nil else { return }
        start = nil
        if dragging, let window {
            dragging = false
            NSCursor.openHand.set()
            didDrag?(window.frame)
        } else { onClick?() }
    }

    func display(_ image: CGImage, mirror: Bool, angle rotation: Double, label: String, working: Bool,
                 rotationDiameterRatio: CGFloat? = nil) {
        if picture === image, flippedHorizontally == mirror, angle == rotation,
           badge == label, active == working, self.rotationDiameterRatio == rotationDiameterRatio { return }
        picture = image
        flippedHorizontally = mirror
        angle = rotation
        self.rotationDiameterRatio = rotationDiameterRatio
        badge = label
        active = working
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext, let picture else { return }
        ctx.clear(dirtyRect)
        let baseline: CGFloat = badge.isEmpty ? 0 : Self.badgeHeight
        let area = CGRect(x: 0, y: baseline, width: bounds.width, height: bounds.height - baseline)
        var fit = min(area.width / CGFloat(picture.width), area.height / CGFloat(picture.height))
        // Use one scale for the entire rotating loop, independent of angle and frame.
        if let ratio = rotationDiameterRatio {
            let diameter = ratio * CGFloat(max(picture.width, picture.height))
            fit = min(fit, min(area.width, area.height) / diameter)
        }
        let rect = CGRect(x: -CGFloat(picture.width) * fit / 2, y: -CGFloat(picture.height) * fit / 2,
                          width: CGFloat(picture.width) * fit, height: CGFloat(picture.height) * fit)
        ctx.saveGState()
        ctx.translateBy(x: area.midX, y: area.midY)
        ctx.rotate(by: -angle)
        if flippedHorizontally { ctx.scaleBy(x: -1, y: 1) }
        ctx.interpolationQuality = .high
        ctx.draw(picture, in: rect)
        ctx.restoreGState()
        if !badge.isEmpty { drawBadge() }
    }

    private func drawBadge() {
        var font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .medium)
        let text = badge as NSString
        let maxTextWidth = max(20, bounds.width - 22)
        let measure = text.size(withAttributes: [.font: font])
        if measure.width > maxTextWidth {
            font = NSFont.monospacedDigitSystemFont(ofSize: 10.5 * maxTextWidth / measure.width, weight: .medium)
        }
        let size = text.size(withAttributes: [.font: font])
        let w = ceil(size.width) + 22
        let r = NSRect(x: floor((bounds.width - w) * 0.5), y: 0.5, width: w, height: Self.badgeHeight - 1)
        let pill = NSBezierPath(roundedRect: r, xRadius: 10, yRadius: 10)
        NSColor(calibratedRed: 0.10, green: 0.10, blue: 0.15, alpha: 0.90).setFill()
        pill.fill()
        NSColor.white.withAlphaComponent(0.23).setStroke()
        pill.lineWidth = 0.75
        pill.stroke()
        let dot = active ? NSColor(calibratedRed: 0.37, green: 0.95, blue: 0.78, alpha: 1)
                         : NSColor(calibratedRed: 0.76, green: 0.73, blue: 1, alpha: 1)
        dot.setFill()
        NSBezierPath(ovalIn: NSRect(x: r.minX + 7, y: r.midY - 2.5, width: 5, height: 5)).fill()
        text.draw(at: NSPoint(x: r.minX + 15, y: floor(r.midY - size.height / 2)),
                  withAttributes: [.font: font, .foregroundColor: NSColor.white])
    }
}

final class SpeechBubble {
    let panel = FloatingPanel()
    private let label = NSTextField(wrappingLabelWithString: "")
    private var until = 0.0

    init() {
        panel.ignoresMouseEvents = true
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.textColor = NSColor(calibratedRed: 0.17, green: 0.15, blue: 0.27, alpha: 1)
        label.alignment = .center
        label.lineBreakMode = .byCharWrapping
        label.maximumNumberOfLines = 5
        let v = NSView()
        v.wantsLayer = true
        v.layer?.backgroundColor = NSColor(calibratedRed: 0.97, green: 0.96, blue: 1, alpha: 0.99).cgColor
        v.layer?.cornerRadius = 13
        v.layer?.borderWidth = 1
        v.layer?.borderColor = NSColor(calibratedRed: 0.76, green: 0.70, blue: 0.94, alpha: 1).cgColor
        v.addSubview(label)
        panel.contentView = v
    }

    func show(_ text: String, at now: Double, above frame: NSRect, screen: NSRect) {
        label.stringValue = text
        let width = min(210, max(52, ceil(label.intrinsicContentSize.width) + 26))
        let h = ceil(label.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: width - 22, height: 150)).height ?? 18)
        let height = min(116, max(32, h + 15))
        let y = frame.maxY + height < screen.maxY ? frame.maxY : frame.minY - height - 2
        let target = NSRect(x: frame.midX - width / 2, y: y, width: width, height: height)
        panel.setFrame(PetPosition.clamped(target, on: screen), display: true)
        label.frame = NSRect(x: 11, y: 7, width: width - 22, height: height - 14)
        panel.orderFrontRegardless()
        until = now + 1.75
    }

    func hideIfNeeded(at now: Double, force: Bool) {
        if panel.isVisible && (force || now >= until) { panel.orderOut(nil) }
    }
}
