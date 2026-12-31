import AppKit

/// Three mixer faders. The matching SF Symbol is too thin to read well in the menu bar.
enum MenuBarIcon {
    static let image: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            draw()
            return true
        }
        // Lets macOS pick the color that fits the menu bar.
        image.isTemplate = true
        image.accessibilityDescription = "Mixer"
        return image
    }()

    nonisolated private static func draw() {
        let track = NSSize(width: 2.5, height: 15)
        let knob = NSSize(width: 5.5, height: 3.5)
        let gap: CGFloat = 1
        let knobCenters = [NSPoint(x: 3, y: 6), NSPoint(x: 9, y: 12), NSPoint(x: 15, y: 7.5)]

        NSColor.black.setFill()
        for center in knobCenters {
            let trackRect = NSRect(x: center.x - track.width / 2, y: 1.5, width: track.width, height: track.height)
            let knobRect = NSRect(x: center.x - knob.width / 2, y: center.y - knob.height / 2, width: knob.width, height: knob.height)

            fillCapsule(trackRect)
            NSGraphicsContext.current?.compositingOperation = .clear
            fillCapsule(knobRect.insetBy(dx: -gap, dy: -gap))
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            fillCapsule(knobRect)
        }
    }

    nonisolated private static func fillCapsule(_ rect: NSRect) {
        let radius = min(rect.width, rect.height) / 2
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
    }
}
