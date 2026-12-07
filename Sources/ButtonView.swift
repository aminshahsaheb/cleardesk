import Cocoa

/// The floating glass orb.
///
/// Drawn entirely with Core Graphics: tinted translucent glass, a bright rim, a soft specular highlight
/// and a caustic glow on the far edge. It behaves like a drop of liquid:
///   * hover and press use a springy "jelly" scale with overshoot,
///   * dragging stretches the orb along the motion and lets it wobble back,
///   * a click sends out a ripple,
///   * toggling makes the eye blink while the glass tint morphs,
///   * while Finder restarts a small light orbits the rim.
final class ButtonView: NSView {

    /// Size of the (transparent) window that hosts the orb; leaves room for glow, ripple and stretch.
    static let side: CGFloat = 96

    private let diameter: CGFloat = 56

    private enum Palette {
        // Glass tint while the icons are visible (click hides them): sky blue -> violet
        static let shownTop = NSColor(calibratedRed: 0.40, green: 0.70, blue: 1.00, alpha: 1)
        static let shownBottom = NSColor(calibratedRed: 0.52, green: 0.32, blue: 0.97, alpha: 1)
        // Glass tint while the icons are hidden (click shows them): amber -> pink
        static let hiddenTop = NSColor(calibratedRed: 1.00, green: 0.66, blue: 0.30, alpha: 1)
        static let hiddenBottom = NSColor(calibratedRed: 0.97, green: 0.26, blue: 0.52, alpha: 1)
        static let white = NSColor(calibratedRed: 1, green: 1, blue: 1, alpha: 1)
    }

    // MARK: State

    private(set) var desktopHidden = false

    var isBusy = false {
        didSet {
            startAnimating()
            needsDisplay = true
        }
    }

    var onClick: (() -> Void)?
    var onMoved: (() -> Void)?
    var menuBuilder: (() -> NSMenu)?

    // MARK: Animation state

    private var hovering = false { didSet { startAnimating() } }
    private var pressed = false { didSet { startAnimating() } }

    private var scale: CGFloat = 1.0
    private var scaleVelocity: CGFloat = 0.0
    private var hoverAmount: CGFloat = 0.0
    private var blend: CGFloat = 0.0               // 0 = "icons shown" tint, 1 = "icons hidden" tint
    private var blendTarget: CGFloat = 0.0
    private var blinkPhase: CGFloat = 1.0          // 1 = eye open and idle
    private var iconShowsHidden = false
    private var rippleProgress: CGFloat = 1.0      // 1 = no ripple running
    private var stretch = CGPoint.zero
    private var stretchVelocity = CGPoint.zero
    private var spinAngle: CGFloat = 90.0
    private var animationTimer: Timer?

    private var targetScale: CGFloat {
        return pressed ? 0.90 : (hovering ? 1.07 : 1.0)
    }

    // MARK: Dragging

    private var moved = false
    private var dragStart = NSPoint.zero
    private var lastMouse = NSPoint.zero
    private var windowStart = NSPoint.zero

    // MARK: Icons

    private lazy var iconWhenShown: NSImage? = makeIcon("eye.slash.fill")
    private lazy var iconWhenHidden: NSImage? = makeIcon("eye.fill")

    override var mouseDownCanMoveWindow: Bool { return false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { return true }

    // MARK: Public

    /// Switches the look between "icons shown" and "icons hidden".
    func setDesktopHidden(_ hidden: Bool, animated: Bool) {
        desktopHidden = hidden
        blendTarget = hidden ? 1.0 : 0.0
        toolTip = hidden ? "Show desktop icons" : "Hide desktop icons"
        if animated {
            blinkPhase = 0.0
            startAnimating()
        } else {
            blend = blendTarget
            blinkPhase = 1.0
            iconShowsHidden = hidden
            needsDisplay = true
        }
    }

    // MARK: Mouse

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            showMenu(for: event)
            return
        }
        dragStart = NSEvent.mouseLocation
        lastMouse = dragStart
        windowStart = window?.frame.origin ?? .zero
        moved = false
        pressed = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard pressed else { return }
        let current = NSEvent.mouseLocation
        let dx = current.x - dragStart.x
        let dy = current.y - dragStart.y
        if abs(dx) > 3 || abs(dy) > 3 { moved = true }
        guard moved else { return }

        window?.setFrameOrigin(NSPoint(x: windowStart.x + dx, y: windowStart.y + dy))

        // Stretch the orb along the direction of motion; the spring pulls it back.
        var sx = stretch.x * 0.4 + (current.x - lastMouse.x) * 0.9
        var sy = stretch.y * 0.4 + (current.y - lastMouse.y) * 0.9
        let length = hypot(sx, sy)
        if length > 18 {
            sx *= 18 / length
            sy *= 18 / length
        }
        stretch = CGPoint(x: sx, y: sy)
        lastMouse = current
        startAnimating()
    }

    override func mouseUp(with event: NSEvent) {
        guard pressed else { return }
        pressed = false
        if moved {
            onMoved?()
        } else {
            rippleProgress = 0.0
            startAnimating()
            onClick?()
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        showMenu(for: event)
    }

    private func showMenu(for event: NSEvent) {
        guard let menu = menuBuilder?() else { return }
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    // MARK: Animation loop

    private func startAnimating() {
        guard animationTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] t in
            self?.tick(t)
        }
        RunLoop.main.add(timer, forMode: .common)
        animationTimer = timer
    }

    private func tick(_ timer: Timer) {
        var active = false

        // Jelly scale: a damped spring, so it overshoots a little and settles.
        let scaleError = targetScale - scale
        scaleVelocity = scaleVelocity * 0.74 + scaleError * 0.20
        scale += scaleVelocity
        if abs(scaleError) > 0.001 || abs(scaleVelocity) > 0.001 {
            active = true
        } else {
            scale = targetScale
            scaleVelocity = 0
        }

        // Hover glow.
        let hoverTarget: CGFloat = hovering ? 1.0 : 0.0
        hoverAmount += (hoverTarget - hoverAmount) * 0.20
        if abs(hoverTarget - hoverAmount) > 0.005 {
            active = true
        } else {
            hoverAmount = hoverTarget
        }

        // Tint morph between the two states.
        blend += (blendTarget - blend) * 0.14
        if abs(blendTarget - blend) > 0.004 {
            active = true
        } else {
            blend = blendTarget
        }

        // Blink: the icon swaps while the eye is closed.
        if blinkPhase < 1.0 {
            blinkPhase = min(1.0, blinkPhase + 0.07)
            if blinkPhase >= 0.5 { iconShowsHidden = desktopHidden }
            active = true
        }

        // Click ripple.
        if rippleProgress < 1.0 {
            rippleProgress = min(1.0, rippleProgress + 0.05)
            active = true
        }

        // Drag stretch springs back to a perfect circle.
        stretchVelocity.x = stretchVelocity.x * 0.70 - stretch.x * 0.22
        stretchVelocity.y = stretchVelocity.y * 0.70 - stretch.y * 0.22
        stretch.x += stretchVelocity.x
        stretch.y += stretchVelocity.y
        if hypot(stretch.x, stretch.y) > 0.05 || hypot(stretchVelocity.x, stretchVelocity.y) > 0.05 {
            active = true
        } else {
            stretch = .zero
            stretchVelocity = .zero
        }

        // Busy light orbiting the rim while Finder restarts.
        if isBusy {
            spinAngle -= 7
            active = true
        }

        if !active {
            timer.invalidate()
            animationTimer = nil
        }
        needsDisplay = true
    }

    // MARK: Drawing helpers

    private func mixed(_ a: NSColor, _ b: NSColor, _ fraction: CGFloat) -> NSColor {
        return a.blended(withFraction: fraction, of: b) ?? a
    }

    private func makeIcon(_ symbolName: String) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 24, weight: .semibold)
        guard let base = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) else { return nil }
        return NSImage(size: base.size, flipped: false) { rect in
            base.draw(in: rect)
            NSColor.white.set()
            rect.fill(using: .sourceAtop)
            return true
        }
    }

    private func drawIcon(_ image: NSImage?, in circle: NSRect) {
        guard let image = image else { return }
        let s = image.size
        let target = NSRect(x: circle.midX - s.width / 2,
                            y: circle.midY - s.height / 2,
                            width: s.width,
                            height: s.height)
        image.draw(in: target, from: .zero, operation: .sourceOver, fraction: 1.0)
    }

    /// A soft white oval that fades to nothing at its edge: used for the specular highlight and the glint.
    private func drawSheen(_ context: CGContext, center: NSPoint, size: NSSize, angle: CGFloat, alpha: CGFloat) {
        context.saveGState()
        context.translateBy(x: center.x, y: center.y)
        context.rotate(by: angle)
        let rect = NSRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height)
        let path = NSBezierPath(ovalIn: rect)
        NSGradient(colors: [NSColor.white.withAlphaComponent(alpha),
                            NSColor.white.withAlphaComponent(0.0)])?
            .draw(in: path, relativeCenterPosition: NSPoint.zero)
        context.restoreGState()
    }

    private func strokeArc(center: NSPoint, radius: CGFloat, from start: CGFloat, to end: CGFloat,
                           width: CGFloat, color: NSColor) {
        let arc = NSBezierPath()
        arc.appendArc(withCenter: center, radius: radius, startAngle: start, endAngle: end, clockwise: false)
        arc.lineWidth = width
        arc.lineCapStyle = .round
        color.setStroke()
        arc.stroke()
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }

        let d = diameter
        let r = NSRect(x: (bounds.width - d) / 2,
                       y: (bounds.height - d) / 2,
                       width: d,
                       height: d)
        let center = NSPoint(x: r.midX, y: r.midY)

        let top = mixed(Palette.shownTop, Palette.hiddenTop, blend)
        let bottom = mixed(Palette.shownBottom, Palette.hiddenBottom, blend)
        let middle = mixed(top, bottom, 0.5)
        let light = mixed(top, Palette.white, 0.35)

        context.saveGState()
        context.setAlpha(isBusy ? 0.88 : 1.0)

        // Squash / stretch / jelly scale around the center of the orb.
        context.translateBy(x: center.x, y: center.y)
        let stretchLength = hypot(stretch.x, stretch.y)
        if stretchLength > 0.05 {
            let angle = atan2(stretch.y, stretch.x)
            let amount = min(0.24, stretchLength * 0.014)
            context.rotate(by: angle)
            context.scaleBy(x: scale * (1.0 + amount), y: scale * (1.0 - amount * 0.7))
            context.rotate(by: -angle)
        } else {
            context.scaleBy(x: scale, y: scale)
        }
        context.translateBy(x: -center.x, y: -center.y)

        let circle = NSBezierPath(ovalIn: r)

        // 1. Soft colored glow underneath (the orb "lights" the surface below it).
        NSGraphicsContext.saveGraphicsState()
        let glow = NSShadow()
        glow.shadowColor = bottom.withAlphaComponent(0.42 + 0.18 * hoverAmount)
        glow.shadowBlurRadius = 13 + 4 * hoverAmount
        glow.shadowOffset = NSSize(width: 0, height: -5)
        glow.set()
        bottom.withAlphaComponent(0.55).setFill()
        circle.fill()
        NSGraphicsContext.restoreGraphicsState()

        // 2. Tinted glass body: lighter and more transparent at the lit side, deeper at the edge.
        let bodyColors: [NSColor] = [light.withAlphaComponent(0.70),
                                     middle.withAlphaComponent(0.84),
                                     bottom.withAlphaComponent(0.96)]
        let bodyLocations: [CGFloat] = [0.0, 0.55, 1.0]
        NSGradient(colors: bodyColors, atLocations: bodyLocations, colorSpace: NSColorSpace.deviceRGB)?
            .draw(in: circle, relativeCenterPosition: NSPoint(x: -0.28, y: 0.32))

        // 3. Caustic: light gathered along the far inner edge, like light bent through a thick lens.
        let clear = NSColor.white.withAlphaComponent(0.0)
        let causticColors: [NSColor] = [clear, clear, NSColor.white.withAlphaComponent(0.34)]
        let causticLocations: [CGFloat] = [0.0, 0.62, 1.0]
        NSGradient(colors: causticColors, atLocations: causticLocations, colorSpace: NSColorSpace.deviceRGB)?
            .draw(in: circle, relativeCenterPosition: NSPoint(x: -0.30, y: 0.34))

        // 4. Gentle sheen over the upper half.
        NSGraphicsContext.saveGraphicsState()
        circle.addClip()
        let sheenRect = NSRect(x: r.minX, y: r.midY - 2, width: r.width, height: r.height / 2 + 2)
        NSGradient(colors: [NSColor.white.withAlphaComponent(0.0),
                            NSColor.white.withAlphaComponent(0.14)])?.draw(in: sheenRect, angle: 90)
        NSGraphicsContext.restoreGraphicsState()

        // 5. Specular highlight (top-left) and the small glint it casts (bottom-right).
        drawSheen(context,
                  center: NSPoint(x: r.minX + d * 0.33, y: r.maxY - d * 0.29),
                  size: NSSize(width: d * 0.46, height: d * 0.22),
                  angle: 0.70,
                  alpha: 0.80 + 0.15 * hoverAmount)
        drawSheen(context,
                  center: NSPoint(x: r.maxX - d * 0.27, y: r.minY + d * 0.27),
                  size: NSSize(width: d * 0.18, height: d * 0.07),
                  angle: 0.70,
                  alpha: 0.45)

        // 6. Rim light: a faint full ring, brighter where the light enters and leaves the glass.
        let rim = r.insetBy(dx: 0.8, dy: 0.8)
        let rimRing = NSBezierPath(ovalIn: rim)
        rimRing.lineWidth = 1.0
        NSColor.white.withAlphaComponent(0.20).setStroke()
        rimRing.stroke()
        let rimRadius = rim.width / 2
        strokeArc(center: center, radius: rimRadius, from: 100, to: 180, width: 1.7,
                  color: NSColor.white.withAlphaComponent(0.78 + 0.20 * hoverAmount))
        strokeArc(center: center, radius: rimRadius, from: 280, to: 350, width: 1.4,
                  color: NSColor.white.withAlphaComponent(0.50 + 0.20 * hoverAmount))

        // 7. Click ripple.
        if rippleProgress < 1.0 {
            let eased = 1.0 - pow(1.0 - rippleProgress, 2.0)
            let radius = (d / 2) * (1.0 + 0.42 * eased)
            let ripple = NSBezierPath(ovalIn: NSRect(x: center.x - radius,
                                                     y: center.y - radius,
                                                     width: radius * 2,
                                                     height: radius * 2))
            ripple.lineWidth = 2.0 - eased
            NSColor.white.withAlphaComponent(0.55 * (1.0 - rippleProgress)).setStroke()
            ripple.stroke()
        }

        // 8. Busy light orbiting the rim while Finder restarts.
        if isBusy {
            strokeArc(center: center, radius: d / 2 + 4, from: spinAngle, to: spinAngle + 70, width: 2.4,
                      color: light.withAlphaComponent(0.95))
        }

        // 9. Icon, with a soft shadow; squashed flat while the eye blinks.
        let eyeScale = max(0.04, 1.0 - 0.93 * sin(CGFloat.pi * blinkPhase))
        context.saveGState()
        context.translateBy(x: center.x, y: center.y)
        context.scaleBy(x: 1.0, y: eyeScale)
        context.translateBy(x: -center.x, y: -center.y)
        NSGraphicsContext.saveGraphicsState()
        let iconShadow = NSShadow()
        iconShadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
        iconShadow.shadowBlurRadius = 3
        iconShadow.shadowOffset = NSSize(width: 0, height: -1.5)
        iconShadow.set()
        drawIcon(iconShowsHidden ? iconWhenHidden : iconWhenShown, in: r)
        NSGraphicsContext.restoreGraphicsState()
        context.restoreGState()

        context.restoreGState()
    }
}
