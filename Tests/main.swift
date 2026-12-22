import Foundation

func checkPreferences() {
    let suite = "dev.thetinygoat.octal.tests.\(UUID().uuidString)"
    let store = UserDefaults(suiteName: suite)!
    defer { store.removePersistentDomain(forName: suite) }
    let prefs = Preferences(store)
    precondition(prefs.protections && prefs.reserve == 20 && !prefs.introduced)
    precondition(prefs.customMinutes == 90)
    print("PASS first launch and protection defaults")
    prefs.introduced = true
    prefs.protections = false
    prefs.reserve = 35
    prefs.customMinutes = 75
    let next = Preferences(store)
    precondition(next.introduced && !next.protections && next.reserve == 35 && next.customMinutes == 75)
    print("PASS saved onboarding and wake preferences")
    next.customMinutes = 0
    precondition(next.customMinutes == 1)
    next.customMinutes = 24 * 60 + 1
    precondition(next.customMinutes == 1440)
    precondition(Preferences.remaining(1) == "1 min" && Preferences.remaining(3600) == "1 hr")
    precondition(Preferences.remaining(5400) == "1 hr 30 min")
    print("PASS custom duration bounds and countdown")
}

checkPreferences()

final class Fake: PowerHardware, RecoveryRecord {
    var disabled: Bool? = false
    var consoleUser: uid_t? = getuid()
    var reading = Reading(percent: 80, draining: true, thermal: .nominal)
    var lidClosed: Bool? = false
    var external = false
    var attempts = [Bool]()
    var sleeps = [Bool]()
    var failRestore = false
    var falseSuccess = false
    var partialWrite = false
    var pending = false
    var failArm = false
    var failClear = false
    var conflict = false
    var time: TimeInterval = 0
    enum Problem: Error { case io }

    func arm() throws {
        if failArm || pending { throw Problem.io }
        pending = true
        if conflict { disabled = true }
    }
    func clear() throws {
        if failClear { throw Problem.io }
        pending = false
    }
    func setDisabled(_ value: Bool) -> Bool {
        precondition(pending, "Write before recovery record")
        attempts.append(value)
        if !value && failRestore { return false }
        if value && falseSuccess { return true }
        disabled = value
        return !value || !partialWrite
    }
    func sleepIfClosed(displayOnly: Bool) -> Bool {
        guard lidClosed == true, !external, disabled == displayOnly else { return false }
        sleeps.append(displayOnly)
        return true
    }
    func controller() -> Controller { Controller(hardware: self, record: self) { self.time } }
}

let owner = Peer(uid: getuid())
let start = Request.start(seconds: 0, protections: true, reserve: 20)
func check(_ name: String, _ test: (Fake, Controller) throws -> Void) rethrows {
    let fake = Fake()
    try test(fake, fake.controller())
    print("PASS", name)
}

check("timed, display and sleep") { h, c in
    precondition(c.handle(.start(seconds: 45, protections: true, reserve: 20), from: owner).remaining == 45)
    h.lidClosed = true
    c.tick()
    c.tick()
    precondition(h.sleeps == [true])
    h.time = 45
    c.tick()
    precondition(h.attempts == [true, false] && h.sleeps == [true, false] && !h.pending)
}
check("reopening, dock and user stop") { h, c in
    _ = c.handle(start, from: owner)
    h.lidClosed = true
    c.tick()
    h.lidClosed = false
    c.tick()
    h.lidClosed = true
    c.tick()
    h.external = true
    _ = c.handle(.stop, from: owner)
    precondition(h.sleeps == [true, true] && !h.pending)
}
check("unknown and preexisting flags") { h, c in
    for value: Bool? in [nil, true] {
        h.disabled = value
        precondition(c.handle(start, from: owner).error != nil)
    }
    precondition(h.attempts.isEmpty && !h.pending)
}
check("conflict between preflight and write") { h, c in
    h.conflict = true
    precondition(c.handle(start, from: owner).error != nil)
    precondition(h.disabled == true && h.attempts.isEmpty && !h.pending)
}
check("user and connection ownership") { h, c in
    let stranger = Peer(uid: getuid() + 1)
    let other = Peer(uid: getuid())
    precondition(c.handle(start, from: stranger).error != nil)
    precondition(c.handle(start, from: owner).state == .active)
    precondition(c.handle(.stop, from: other).error != nil)
    precondition(c.handle(.renew, from: other).error != nil)
    c.disconnected(other)
    precondition(h.disabled == true)
    c.disconnected(owner)
    precondition(h.disabled == false && !h.pending)
}
check("heartbeat expiry cannot be revived") { h, c in
    _ = c.handle(start, from: owner)
    h.time = 85
    precondition(c.handle(.renew, from: owner).state == .active)
    h.time = 175
    precondition(c.handle(.renew, from: owner).state == .off)
    precondition(h.disabled == false && h.sleeps.isEmpty)
}
check("logout") { h, c in
    _ = c.handle(start, from: owner)
    h.consoleUser = nil
    c.tick()
    precondition(!h.pending && h.disabled == false)
}
check("live protection changes") { h, c in
    _ = c.handle(start, from: owner)
    _ = c.handle(.update(protections: false, reserve: 20), from: owner)
    h.reading = Reading(percent: 20, draining: true, thermal: .nominal)
    c.tick()
    precondition(h.disabled == true)
    precondition(c.handle(.update(protections: true, reserve: 20), from: owner).state == .off)
    precondition(!h.pending)
}
check("protections off still expires") { h, c in
    _ = c.handle(.start(seconds: 2, protections: false, reserve: 20), from: owner)
    h.time = 2
    c.tick()
    precondition(!h.pending && h.disabled == false)
}
check("thermal, charging, invalid readings") { h, c in
    h.reading = Reading(percent: 15, draining: false, thermal: .fair)
    precondition(c.handle(start, from: owner).state == .active)
    h.reading = Reading(percent: 15, draining: false, thermal: .serious)
    c.tick()
    precondition(h.disabled == false)
    for reading in [Reading(percent: 80, draining: false, thermal: .critical),
                    Reading(percent: nil, draining: nil, thermal: .nominal),
                    Reading(percent: 20, draining: true, thermal: .fair)] {
        h.reading = reading
        precondition(c.handle(start, from: owner).error != nil)
    }
}
check("refuse invalid arguments") { h, c in
    for (seconds, reserve) in [(-1, 20), (Int.max, 20), (5, 0), (5, 101)] {
        precondition(c.handle(.start(seconds: seconds, protections: false, reserve: reserve), from: owner).error != nil)
    }
    precondition(h.attempts.isEmpty)
}
check("write and readback failures") { h, c in
    h.failArm = true
    precondition(c.handle(start, from: owner).error != nil && h.attempts.isEmpty)
    h.failArm = false
    h.falseSuccess = true
    precondition(c.handle(start, from: owner).error != nil && !h.pending)
    h.falseSuccess = false
    h.partialWrite = true
    precondition(c.handle(start, from: owner).error != nil && !h.pending && h.disabled == false)
}
check("external override removed") { h, c in
    _ = c.handle(start, from: owner)
    h.lidClosed = true
    h.disabled = false
    c.tick()
    precondition(h.attempts == [true] && !h.pending && h.sleeps.isEmpty)
}
check("failed restore blocks new sessions and retries") { h, c in
    _ = c.handle(start, from: owner)
    h.failRestore = true
    precondition(c.handle(.stop, from: owner).state == .recovering)
    precondition(c.handle(start, from: owner).error != nil && h.pending)
    h.failRestore = false
    h.time = 6
    c.tick()
    precondition(h.disabled == false && !h.pending && !c.needsMonitoring)
}
check("record cleanup retries never change a competing override") { h, c in
    _ = c.handle(start, from: owner)
    h.failClear = true
    precondition(c.handle(.stop, from: owner).state == .recovering)
    h.disabled = true
    h.failClear = false
    h.time = 6
    c.tick()
    precondition(h.disabled == true && !h.pending && !c.needsMonitoring)
    precondition(h.attempts == [true, false])
}
check("lost record during an owned session") { h, c in
    _ = c.handle(start, from: owner)
    h.pending = false
    h.disabled = false
    c.tick()
    precondition(!c.needsMonitoring && h.attempts == [true])
}
check("unknown flag defers writes until the original session can restore") { h, c in
    _ = c.handle(start, from: owner)
    h.disabled = nil
    h.lidClosed = true
    c.tick()
    precondition(h.pending && h.attempts == [true] && h.sleeps.isEmpty)
    h.disabled = true
    h.time = 6
    c.tick()
    precondition(h.disabled == false && h.sleeps == [false] && !h.pending)
}
check("restart before write, after write and after restore") { h, _ in
    h.pending = true
    _ = h.controller()
    precondition(h.attempts.isEmpty && !h.pending)
    h.pending = true
    h.disabled = true
    h.lidClosed = true
    h.failClear = true
    let recovered = h.controller()
    precondition(h.attempts == [false] && h.pending && recovered.needsMonitoring)
    h.failClear = false
    _ = h.controller()
    precondition(h.attempts == [false] && h.sleeps.isEmpty && !h.pending)
}
check("termination restores before exit") { h, c in
    _ = c.handle(start, from: owner)
    c.shutdown()
    precondition(h.disabled == false && !h.pending && c.handle(start, from: owner).error != nil)
}

if CommandLine.arguments.contains("--signed") {
    let valid = Octal.requirement(for: "dev.thetinygoat.octal.tests")
    let wrong = Octal.requirement(for: Octal.appID)
    for (clientRule, serverRule) in [(valid, valid), (wrong, valid), (valid, wrong)] {
        let h = Fake()
        let server = Server(controller: h.controller())
        let listener = NSXPCListener.anonymous()
        listener.setConnectionCodeSigningRequirement(clientRule)
        listener.delegate = server
        listener.resume()
        let client = Client(connection: NSXPCConnection(listenerEndpoint: listener.endpoint), requirement: serverRule)
        do {
            let state = try client.call { $0.start(seconds: 45, protections: true, reserve: 20, reply: $1) }
            precondition(clientRule == valid && serverRule == valid && state.state == .active)
            let updated = try client.call { $0.update(protections: false, reserve: 25, reply: $1) }
            precondition(!updated.protections && updated.reserve == 25)
            let renewed = try client.call { $0.renew(reply: $1) }
            precondition(renewed.state == .active)
            client.close()
            let next = Client(connection: NSXPCConnection(listenerEndpoint: listener.endpoint), requirement: valid)
            var off = false
            for _ in 0..<20 {
                let response = try next.call { $0.status(reply: $1) }
                if response.state == .off { off = true; break }
                Thread.sleep(forTimeInterval: 0.05)
            }
            precondition(off)
            next.close()
            print("PASS signed XPC round trip and disconnect cleanup")
        } catch ClientError.unavailable {
            precondition(clientRule != valid || serverRule != valid)
            print("PASS XPC rejected mismatched \(clientRule == valid ? "server" : "client")")
        }
        client.close()
        listener.invalidate()
        server.shutdown()
    }
}
