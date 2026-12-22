import AppKit

/// Sends the app icon from the onboarding window up to Octal's menu bar item,
/// then rings the item with a faint halo for a moment so it is easy to find.
@MainActor enum Landing {
    private static var overlay: NSWindow?

    /// Returns how long the icon takes to arrive, or nil when nothing was played.
    @discardableResult static func play(from source: NSWindow, to button: NSStatusBarButton) -> TimeInterval? {
        // An item with no place on a screen is hidden by macOS, so there is nowhere to land.
        guard overlay == nil, let target = button.window, let screen = target.screen,
              screen.frame.intersects(target.frame) else { return nil }
        let origin = screen.frame.origin
        let end = CGPoint(x: target.frame.midX - origin.x, y: target.frame.midY - origin.y)
        // The middle of the onboarding artwork, which fills the top 250 points of its window.
        let start = CGPoint(x: source.frame.midX - origin.x, y: source.frame.maxY - 125 - origin.y)
        let flies = source.screen == screen && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let scale = screen.backingScaleFactor
        let gold = NSColor(srgbRed: 1, green: 0.77, blue: 0.2, alpha: 1)

        let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        // The menu bar sits above ordinary windows. This level draws over it.
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.wantsLayer = true
        window.contentView = view
        guard let root = view.layer else { return nil }

        let flight = flies ? 0.6 : 0
        if flies {
            let side: CGFloat = 96
            let image = NSApp.applicationIconImage.copy() as? NSImage
            image?.size = NSSize(width: side, height: side)
            let icon = CALayer()
            icon.contents = image?.layerContents(forContentsScale: scale)
            icon.contentsScale = scale
            icon.bounds = CGRect(x: 0, y: 0, width: side, height: side)
            icon.position = end
            icon.opacity = 0
            root.addSublayer(icon)

            let move = CABasicAnimation(keyPath: "position")
            move.fromValue = NSValue(point: start)
            move.toValue = NSValue(point: end)
            let shrink = CABasicAnimation(keyPath: "transform.scale")
            shrink.fromValue = 1
            shrink.toValue = 0.2
            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [0, 1, 1, 0]
            fade.keyTimes = [0, 0.12, 0.8, 1]
            let group = CAAnimationGroup()
            group.animations = [move, shrink, fade]
            group.duration = flight
            group.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            icon.add(group, forKey: nil)
        }

        // A faint golden ring around the coil. Its middle is clear, so the coil itself is untouched.
        let halo = CAGradientLayer()
        halo.type = .radial
        halo.colors = [gold.withAlphaComponent(0).cgColor, gold.withAlphaComponent(0).cgColor,
                       gold.withAlphaComponent(0.42).cgColor, gold.withAlphaComponent(0).cgColor]
        halo.locations = [0, 0.38, 0.62, 1]
        halo.startPoint = CGPoint(x: 0.5, y: 0.5)
        halo.endPoint = CGPoint(x: 1, y: 1)
        halo.bounds = CGRect(x: 0, y: 0, width: 60, height: 60)
        halo.position = end
        halo.opacity = 0
        root.addSublayer(halo)
        let pulse = CAKeyframeAnimation(keyPath: "opacity")
        pulse.values = [0, 1, 1, 0]
        pulse.keyTimes = [0, 0.25, 0.5, 1]
        pulse.duration = 1.1
        pulse.beginTime = CACurrentMediaTime() + flight * 0.9
        halo.add(pulse, forKey: nil)

        overlay = window
        window.orderFrontRegardless()
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(flight + 1.3))
            window.orderOut(nil)
            overlay = nil
        }
        return flight
    }
}
