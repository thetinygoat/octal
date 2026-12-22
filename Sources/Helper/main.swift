import Foundation

guard geteuid() == 0 else { exit(1) }
let server = Server(controller: Controller(hardware: MacPower(), record: SystemRecord()) {
    Double(clock_gettime_nsec_np(CLOCK_MONOTONIC)) / 1_000_000_000
})
let listener = NSXPCListener(machServiceName: Octal.service)
listener.setConnectionCodeSigningRequirement(Octal.requirement(for: Octal.appID))
listener.delegate = server
signal(SIGTERM, SIG_IGN)
let termination = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .global())
termination.setEventHandler {
    server.shutdown()
    exit(0)
}
termination.activate()
listener.resume()
dispatchMain()
