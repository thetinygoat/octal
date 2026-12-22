import Foundation

protocol PowerHardware {
    var disabled: Bool? { get }
    var consoleUser: uid_t? { get }
    var reading: Reading { get }
    var lidClosed: Bool? { get }
    func setDisabled(_ value: Bool) -> Bool
    func sleepIfClosed(displayOnly: Bool) -> Bool
}

protocol RecoveryRecord {
    var pending: Bool { get throws }
    func arm() throws
    func clear() throws
}

struct Peer: Equatable {
    let id = UUID()
    let uid: uid_t
}

enum Request {
    case start(seconds: Int, protections: Bool, reserve: Int)
    case renew
    case update(protections: Bool, reserve: Int)
    case stop
    case status
}

// Access is serialized on the daemon's control queue, including startup recovery.
final class Controller {
    private struct Session {
        let owner: Peer
        let deadline: TimeInterval?
        var renewBy: TimeInterval
        var protections: Bool
        var reserve: Int
        var displayHandled = false
    }

    private let hardware: PowerHardware
    private let record: RecoveryRecord
    private let now: () -> TimeInterval
    private var session: Session?
    private var recovering = false
    private var cleanupOnly = false
    private var restoreOwner: Peer?
    private var retryAt: TimeInterval = 0
    private var reason = "Ready"
    private var shuttingDown = false
    private let lease: TimeInterval = 90

    var needsMonitoring: Bool { session != nil || recovering }

    init(hardware: PowerHardware, record: RecoveryRecord, now: @escaping () -> TimeInterval) {
        self.hardware = hardware
        self.record = record
        self.now = now
        do {
            if try record.pending { restore("Recovered interrupted session") }
        } catch {
            recoveryFailed()
        }
    }

    private func snapshot(_ error: String? = nil) -> Snapshot {
        Snapshot(state: recovering ? .recovering : session == nil ? .off : .active,
                 reason: reason, error: error, protections: session?.protections ?? true,
                 reserve: session?.reserve ?? 20,
                 remaining: session?.deadline.map { max(0, Int(ceil($0 - now()))) })
    }

    func handle(_ request: Request, from peer: Peer) -> Snapshot {
        guard !shuttingDown, peer.uid != 0, hardware.consoleUser == peer.uid else {
            return snapshot("Only the active console user can control Octal")
        }
        tick()
        if case .status = request { return snapshot() }
        guard !recovering else { return snapshot("Sleep restoration pending") }
        if let session, session.owner != peer { return snapshot("Another connection owns this session") }
        switch request {
        case .start(let seconds, let protections, let reserve):
            guard session == nil else { return snapshot("Already active") }
            guard (0...Int(Int32.max)).contains(seconds), (1...100).contains(reserve) else {
                return snapshot("Invalid duration or reserve")
            }
            guard hardware.disabled == false, hardware.lidClosed == false else {
                return snapshot("Check the lid and existing sleep override")
            }
            if protections, let stop = hardware.reading.stopReason(reserve: reserve) {
                return snapshot(stop)
            }
            do { try record.arm() } catch {
                return snapshot("Cannot save recovery record")
            }
            guard hardware.disabled == false else {
                // No write yet. A competing utility may have changed the setting.
                clearRecord("Start cancelled")
                return snapshot("Power settings changed while starting")
            }
            guard hardware.setDisabled(true), hardware.disabled == true else {
                restore("Could not verify sleep override")
                return snapshot("Start failed")
            }
            let start = now()
            session = Session(owner: peer, deadline: seconds == 0 ? nil : start + Double(seconds),
                              renewBy: start + lease, protections: protections, reserve: reserve)
            reason = "Keeping awake"
            tick()
        case .renew:
            guard session != nil else { return snapshot("Session ended") }
            session?.renewBy = now() + lease
        case .update(let protections, let reserve):
            guard session != nil, (1...100).contains(reserve) else { return snapshot("Invalid update") }
            session?.protections = protections
            session?.reserve = reserve
            tick()
        case .stop:
            if session != nil { restore("Stopped") }
        case .status: break
        }
        return snapshot()
    }

    func tick() {
        if recovering, now() >= retryAt { restore("Restored after retry") }
        guard let current = session else { return }
        guard hardware.consoleUser == current.owner.uid else { return restore("Console user changed") }
        guard now() < current.renewBy else { return restore("Client stopped responding") }
        if let deadline = current.deadline, now() >= deadline { return restore("Timer expired") }
        guard hardware.disabled == true else { return restore("Power setting changed") }
        if current.protections, let stop = hardware.reading.stopReason(reserve: current.reserve) {
            return restore(stop)
        }
        guard let closed = hardware.lidClosed else { return restore("Lid reading unavailable") }
        if !closed {
            session?.displayHandled = false
        } else if !current.displayHandled {
            session?.displayHandled = hardware.sleepIfClosed(displayOnly: true)
        }
    }

    func disconnected(_ peer: Peer) {
        if session?.owner == peer { restore("Client disconnected") }
    }

    func shutdown() {
        shuttingDown = true
        if needsMonitoring { restore("Helper stopped") }
    }

    private func recoveryFailed() {
        recovering = true
        retryAt = now() + 5
        reason = "Recovery required. Check SleepDisabled."
    }

    private func clearRecord(_ message: String) {
        // If unlink fails, retry only the file removal. Another tool may take
        // ownership of the power flag after we have already restored it.
        cleanupOnly = true
        restoreOwner = nil
        do {
            if try record.pending { try record.clear() }
            cleanupOnly = false
            recovering = false
            reason = message
        } catch { recoveryFailed() }
    }

    private func restore(_ message: String) {
        if cleanupOnly { return clearRecord(message) }
        if let session { restoreOwner = session.owner }
        session = nil
        do {
            let pending = try record.pending
            guard pending || restoreOwner != nil else {
                recovering = false
                reason = "Ready"
                return
            }
            guard let wasDisabled = hardware.disabled else { return recoveryFailed() }
            if wasDisabled { _ = hardware.setDisabled(false) }
            guard hardware.disabled == false else { return recoveryFailed() }
            let owner = restoreOwner
            clearRecord(message)
            // A stale record at boot or an external settings change must never force sleep.
            if wasDisabled, let owner, hardware.consoleUser == owner.uid {
                _ = hardware.sleepIfClosed(displayOnly: false)
            }
        } catch { recoveryFailed() }
    }
}
