import AppKit
import ServiceManagement
import SwiftUI

enum Availability: String {
    case move = "Move Octal to Applications"
    case install = "Helper not installed"
    case approve = "Waiting for approval"
    case ready = "Helper is running"
    case unavailable = "Helper unavailable"
}

enum Action {
    case refresh, register, remove, start(Int, Bool, Int), update(Bool, Int), renew, stop
}

struct Reply {
    var availability: Availability
    var snapshot: Snapshot?
    var problem: String?
    var ownsSession = false
}

// Keep the same XPC connection for the whole session. Serializing requests also
// keeps registration and the blocking XPC adapter off the main thread.
actor HelperLink {
    private let daemon = SMAppService.daemon(plistName: Octal.plist)
    private var client: Client?
    private var ownsSession = false
    private var reloaded = false

    private func disconnect() {
        client?.close()
        client = nil
        ownsSession = false
    }

    func send(_ action: Action) -> Reply {
        let installed = Bundle.main.bundleURL.deletingLastPathComponent().path == "/Applications"
        guard installed else { return Reply(availability: .move) }
        do {
            if case .register = action, daemon.status == .notRegistered || daemon.status == .notFound {
                do { try daemon.register() }
                catch { if daemon.status != .requiresApproval { throw error } }
            }
            guard daemon.status == .enabled else {
                let wasActive = ownsSession
                disconnect()
                return Reply(availability: daemon.status == .requiresApproval ? .approve : .install,
                             problem: wasActive ? "Helper stopped. Verify that sleep is enabled." : nil)
            }
            let link = client ?? Client()
            client = link
            let state: Snapshot
            switch action {
            case .start(let seconds, let protect, let reserve):
                state = try link.call { $0.start(seconds: seconds, protections: protect, reserve: reserve, reply: $1) }
                ownsSession = state.state == .active && state.error == nil
            case .renew where ownsSession:
                state = try link.call { $0.renew(reply: $1) }
            case .stop where ownsSession:
                state = try link.call { $0.stop(reply: $1) }
            case .update(let protect, let reserve) where ownsSession:
                state = try link.call { $0.update(protections: protect, reserve: reserve, reply: $1) }
            case .remove:
                state = try link.call { $0.status(reply: $1) }
                if state.state == .off && state.error == nil {
                    disconnect()
                    try daemon.unregister()
                    return Reply(availability: .install)
                }
            default:
                state = try link.call { $0.status(reply: $1) }
            }
            // A renewal answered with "off" means the helper ended the session itself: the timer ran
            // out, or the battery or heat cutoff fired. Its reason says which. That is not a fault.
            var ended = false
            if case .renew = action, ownsSession, state.state == .off { ended = true }
            if state.state != .active { ownsSession = false }
            reloaded = false
            let problem = state.state == .active && !ownsSession ? "Another Octal window is keeping this Mac awake."
                : ended ? nil : state.error
            return Reply(availability: .ready, snapshot: state, problem: problem, ownsSession: ownsSession)
        } catch {
            let wasActive = ownsSession
            disconnect()
            // macOS can still list the helper as enabled after another tool has removed it from
            // launchd, so nothing answers. Registering it again loads it. Try that once.
            if case ClientError.unavailable = error, !wasActive, !reloaded, daemon.status == .enabled {
                reloaded = true
                try? daemon.unregister()
                // macOS refuses to register for a moment after unregistering, so allow a few tries.
                // If it keeps refusing, the next pass reports the helper as simply not set up.
                for _ in 0..<6 {
                    if (try? daemon.register()) != nil || daemon.status == .requiresApproval { break }
                    Thread.sleep(forTimeInterval: 0.5)
                }
                return send(action)
            }
            let detail = wasActive ? "The helper disconnected. Check sleep settings." : error.localizedDescription
            return Reply(availability: .unavailable, problem: detail)
        }
    }

    func end() {
        if ownsSession { _ = send(.stop) }
        disconnect()
    }
}

@MainActor final class Model: ObservableObject {
    let prefs = Preferences()
    private let link = HelperLink()
    @Published private(set) var availability: Availability = .install
    /// False until the helper's state has been checked once after launch.
    private(set) var loaded = false
    @Published private(set) var snapshot: Snapshot?
    @Published private(set) var ownsSession = false
    @Published private(set) var busy = false
    @Published private(set) var problem: String?
    @Published private(set) var protections: Bool
    @Published private(set) var reserve: Int
    @Published private(set) var remaining: Int?
    private var activity: NSObjectProtocol?
    private var timer: Timer?
    private var lastCheck = Date.distantPast
    private var endDate: Date?
    private var quitting = false
    var onboardingVisible = false
    var onChange: (() -> Void)?
    var onSetup: (() -> Void)?

    var active: Bool { snapshot?.state == .active }
    var recovering: Bool { snapshot?.state == .recovering }
    var ready: Bool { availability == .ready && !recovering }
    /// One status line: what Octal is doing, or why it last stopped by itself.
    var title: String {
        if recovering { return "Sleep recovery needed" }
        if active { return remaining.map { "Staying awake · \(Preferences.remaining($0)) left" } ?? "Staying awake" }
        guard ready else { return availability.rawValue }
        return snapshot.flatMap { Self.explain($0.reason) }.map { "Off · " + $0 } ?? "Off"
    }

    /// Rewords the helper's reason for the menu. Nil when nothing needs explaining.
    nonisolated static func explain(_ reason: String) -> String? {
        switch reason {
        case "Ready", "Stopped": return nil
        case "Timer expired": return "timer ended"
        case "High thermal pressure": return "stopped when hot"
        case "Power or thermal reading unavailable": return "couldn’t read battery or heat"
        case _ where reason.hasPrefix("Battery at "): return "stopped at low battery"
        default: return reason.prefix(1).lowercased() + reason.dropFirst()
        }
    }

    init() {
        protections = prefs.protections
        reserve = prefs.reserve
    }

    func launch() {
        perform(.refresh)
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.pulse() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func pulse() {
        guard !busy, !quitting else { return }
        if let endDate { remaining = max(0, Int(ceil(endDate.timeIntervalSinceNow))) }
        let cadence: TimeInterval = recovering || onboardingVisible || remaining == 0 ? 2 : active ? 10 : 60
        guard Date().timeIntervalSince(lastCheck) >= cadence else { return }
        perform(ownsSession ? .renew : .refresh, silent: true)
    }

    func start(minutes: Int) {
        guard ready else { onSetup?(); return }
        perform(.start(minutes * 60, protections, reserve))
    }

    func configure(protect: Bool, level: Int) {
        guard !busy else { return }
        prefs.protections = protect
        prefs.reserve = level
        protections = prefs.protections
        reserve = prefs.reserve
        if ownsSession { perform(.update(protections, reserve)) }
        onChange?()
    }

    func perform(_ action: Action, silent: Bool = false) {
        guard (!busy || silent), !quitting else { return }
        if !silent { busy = true }
        lastCheck = Date()
        Task {
            let reply = await link.send(action)
            guard !quitting else { return }
            if !silent { busy = false }
            let previouslyActive = active
            loaded = true
            availability = reply.availability
            snapshot = reply.snapshot
            ownsSession = reply.ownsSession
            if !silent || previouslyActive || reply.problem != nil || availability == .ready && onboardingVisible {
                problem = reply.problem
            }
            remaining = snapshot?.remaining
            endDate = remaining.map { Date().addingTimeInterval(Double($0)) }
            if ownsSession, activity == nil {
                activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep,
                                                               reason: "Renew Octal's wake session")
            } else if !ownsSession, let activity {
                ProcessInfo.processInfo.endActivity(activity)
                self.activity = nil
            }
            if case .register = action, availability == .approve {
                SMAppService.openSystemSettingsLoginItems()
            }
            onChange?()
        }
    }

    func quit() {
        guard !quitting else { return }
        quitting = true
        timer?.invalidate()
        Task {
            await link.end()
            NSApp.reply(toApplicationShouldTerminate: true)
        }
    }
}
