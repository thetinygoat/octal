import AppKit
import ServiceManagement
import SwiftUI

@main @MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private let model = Model()
    private var item: NSStatusItem!
    private var welcome: NSWindow?
    private var settings: NSWindow?
    private var custom: NSWindow?
    private var landing = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        let shortcuts = NSMenu()
        let commands = NSMenu()
        commands.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",").target = self
        commands.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        commands.addItem(withTitle: "Quit Octal", action: #selector(quit), keyEquivalent: "q").target = self
        shortcuts.addItem(NSMenuItem())
        shortcuts.items[0].submenu = commands
        NSApp.mainMenu = shortcuts
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        // Keep the user's menu bar placement independent of AppKit's numbered slots.
        item.autosaveName = "Octal"
        // Octal joins the menu bar only once it is set up.
        item.isVisible = false
        let menu = NSMenu(title: "Octal")
        menu.autoenablesItems = false
        menu.delegate = self
        item.menu = menu
        model.onChange = { [weak self] in self?.refresh() }
        model.onSetup = { [weak self] in self?.showSetup() }
        updateIcon()
        model.launch()
    }

    /// Keeps the menu bar item in step with setup. Without the helper there is nothing the
    /// menu could do, so Octal stays out of the menu bar and offers setup instead.
    private func refresh() {
        updateIcon()
        guard model.loaded, !landing else { return }
        if model.availability == .ready {
            // While onboarding is open, the item arrives as it finishes.
            if welcome == nil { item.isVisible = true }
        } else if model.availability != .unavailable || !item.isVisible {
            // A helper that stops answering may come back, so an item already showing stays.
            item.isVisible = false
            if welcome == nil && settings == nil { showSetup() }
        }
    }

    /// Ends onboarding by putting Octal in the menu bar: the app icon flies up to the new item.
    private func land(from window: NSWindow) {
        guard !landing else { return }
        guard let button = item.button else { return window.close() }
        landing = true
        let fresh = !item.isVisible
        item.isVisible = true
        updateIcon()
        if fresh { button.alphaValue = 0 }
        Task { @MainActor in
            // A new item gets its place in the menu bar a moment after it becomes visible.
            if fresh { try? await Task.sleep(for: .milliseconds(150)) }
            let flight = Landing.play(from: window, to: button)
            window.close()
            if fresh {
                try? await Task.sleep(for: .seconds((flight ?? 0) * 0.9))
                await NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.25
                    button.animator().alphaValue = 1
                }
            }
            landing = false
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { model.ready ? showSettings() : showSetup() }
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        model.quit()
        return .terminateLater
    }

    private func updateIcon() {
        let description = "Octal · " + model.title
        // The warning is for sleep that may be stuck or a helper that has gone, not for a refused
        // start or a session that ended. Those keep the coil and are explained in the menu.
        if model.recovering || model.problem != nil && model.availability != .ready {
            item.button?.image = NSImage(systemSymbolName: "exclamationmark.octagon", accessibilityDescription: description)
        } else {
            // Copy so the description never lands on AppKit's shared named image.
            let glyph = NSImage(named: model.active ? "MenuBarFilled" : "MenuBarOutline")?.copy() as? NSImage
            glyph?.isTemplate = true
            glyph?.accessibilityDescription = description
            item.button?.image = glyph
        }
        item.button?.toolTip = description
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func row(_ name: String, _ action: Selector? = nil, key: String = "", icon: String? = nil) -> NSMenuItem {
            let entry = menu.addItem(withTitle: name, action: action, keyEquivalent: key)
            entry.target = self
            entry.isEnabled = action != nil
            if let icon { entry.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil) }
            return entry
        }
        _ = row(model.title)
        if model.active {
            let reading = SystemReadings().reading
            let charge = reading.percent.map { "Battery \($0)%" } ?? "Battery unavailable"
            _ = row("\(charge) · Heat \(reading.heat.lowercased())")
        }
        if let problem = model.problem {
            _ = row(String(problem.prefix(60)), #selector(showSettings), icon: "exclamationmark.circle")
        }
        menu.addItem(.separator())
        if model.ownsSession {
            row("Stop", #selector(stop), icon: "stop.circle").isEnabled = !model.busy
        } else if model.recovering {
            _ = row("Recovery Instructions…", #selector(showSettings))
        } else if model.ready && !model.active {
            row("Stay Awake", #selector(start(_:)), icon: "power").isEnabled = !model.busy
            let timed = row("Stay Awake For", icon: "timer")
            timed.isEnabled = !model.busy
            let durations = NSMenu()
            for (label, minutes) in [("30 Minutes", 30), ("1 Hour", 60), ("2 Hours", 120), ("4 Hours", 240)] {
                let entry = durations.addItem(withTitle: label, action: #selector(start(_:)), keyEquivalent: "")
                entry.tag = minutes
                entry.target = self
            }
            durations.addItem(.separator())
            durations.addItem(withTitle: "Custom…", action: #selector(showCustom), keyEquivalent: "").target = self
            timed.submenu = durations
        }
        if menu.items.last?.isSeparatorItem == false { menu.addItem(.separator()) }
        let protect = row("Stop at Low Battery or When Hot", #selector(toggleProtections))
        protect.state = model.protections ? .on : .off
        protect.isEnabled = !model.busy && (!model.active || model.ownsSession)
        menu.addItem(.separator())
        _ = row("Settings…", #selector(showSettings), key: ",")
        _ = row("Quit Octal", #selector(quit), key: "q")
    }

    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func start(_ sender: NSMenuItem) { model.start(minutes: sender.tag) }
    @objc private func stop() { model.perform(.stop) }
    @objc private func toggleProtections() {
        model.configure(protect: !model.protections, level: model.reserve)
    }

    private func window<V: View>(_ title: String, _ content: V, immersive: Bool = false) -> NSWindow {
        let host = NSHostingController(rootView: content)
        let window = NSWindow(contentViewController: host)
        window.title = title
        window.isReleasedWhenClosed = false
        window.styleMask = [.titled, .closable]
        if immersive {
            host.sizingOptions = []
            window.styleMask.insert(.fullSizeContentView)
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.isMovableByWindowBackground = true
            window.setContentSize(Onboarding.size)
        }
        window.delegate = self
        window.center()
        return window
    }

    private func present(_ window: NSWindow?) {
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    @objc private func showSetup() {
        if welcome == nil {
            model.onboardingVisible = true
            welcome = window("Welcome to Octal", Onboarding(model: model) { [weak self] finished in
                guard let self, let window = self.welcome else { return }
                if finished && self.model.availability == .ready { self.land(from: window) } else { window.close() }
            }, immersive: true)
        }
        present(welcome)
    }

    @objc private func showSettings() {
        if settings == nil {
            settings = window("Octal Settings", PreferencesView(model: model))
        }
        present(settings)
    }

    @objc private func showCustom() {
        if custom == nil {
            custom = window("Stay Awake For", DurationView(model: model) { [weak self] in self?.custom?.close() })
        }
        present(custom)
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if window === welcome {
            model.onboardingVisible = false
            welcome = nil
            if model.availability == .ready { item.isVisible = true }
        }
        if window === settings { settings = nil }
        if window === custom { custom = nil }
        // Not set up and nothing left on screen: there is no way back in, so quit.
        if !item.isVisible && !landing && welcome == nil && settings == nil && custom == nil {
            NSApp.terminate(nil)
        }
    }

    static func main() {
        // Lets an uninstaller remove the helper the way macOS expects, without opening the app.
        if CommandLine.arguments.contains("--unregister-helper") {
            do { try SMAppService.daemon(plistName: Octal.plist).unregister() }
            catch {
                FileHandle.standardError.write(Data("Octal: \(error.localizedDescription)\n".utf8))
                exit(1)
            }
            exit(0)
        }
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { application.run() }
    }
}
