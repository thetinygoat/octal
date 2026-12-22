import AppKit
import SwiftUI

@main @MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private let model = Model()
    private var item: NSStatusItem!
    private var welcome: NSWindow?
    private var settings: NSWindow?
    private var custom: NSWindow?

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
        let menu = NSMenu(title: "Octal")
        menu.autoenablesItems = false
        menu.delegate = self
        item.menu = menu
        model.onChange = { [weak self] in self?.updateIcon() }
        model.onSetup = { [weak self] in self?.showSetup() }
        updateIcon()
        model.launch()
        if !model.prefs.introduced { showSetup() }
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
        if model.recovering || model.problem != nil {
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
        } else if !model.ready {
            _ = row("Set Up Octal…", #selector(showSetup), icon: "arrow.right.circle")
        } else if !model.active {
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
        menu.addItem(.separator())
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
                if finished, let button = self.item.button { Landing.play(from: window, to: button) }
                window.close()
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
            model.prefs.introduced = true
            model.onboardingVisible = false
            welcome = nil
        }
        if window === settings { settings = nil }
        if window === custom { custom = nil }
    }

    static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { application.run() }
    }
}
