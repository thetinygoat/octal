import Foundation

final class Server: NSObject, NSXPCListenerDelegate {
    private let queue = DispatchQueue(label: Octal.service + ".control")
    private let controller: Controller
    private let timer: DispatchSourceTimer
    private var monitoring = false

    init(controller: Controller) {
        self.controller = controller
        timer = DispatchSource.makeTimerSource(queue: queue)
        super.init()
        timer.setEventHandler { [weak self] in
            self?.controller.tick()
            self?.schedule()
        }
        timer.activate()
        schedule()
    }

    private func schedule() {
        guard monitoring != controller.needsMonitoring else { return }
        monitoring = controller.needsMonitoring
        if monitoring {
            timer.schedule(deadline: .now() + 1, repeating: 1, leeway: .milliseconds(100))
        } else {
            timer.schedule(deadline: .distantFuture)
        }
    }

    func shutdown() { queue.sync { controller.shutdown() } }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        let peer = Peer(uid: connection.effectiveUserIdentifier)
        guard peer.uid != 0 else { return false }
        let endpoint = Endpoint { [self] request in
            queue.sync {
                defer { schedule() }
                return controller.handle(request, from: peer)
            }
        }
        connection.exportedInterface = NSXPCInterface(with: PowerService.self)
        connection.exportedObject = endpoint
        connection.invalidationHandler = { [self] in
            queue.async { [self] in
                controller.disconnected(peer)
                schedule()
            }
        }
        connection.interruptionHandler = { [weak connection] in connection?.invalidate() }
        connection.resume()
        return true
    }
}

private final class Endpoint: NSObject, PowerService {
    private let perform: (Request) -> Snapshot
    init(perform: @escaping (Request) -> Snapshot) { self.perform = perform }

    private func send(_ request: Request, _ reply: (Data) -> Void) {
        reply((try? JSONEncoder().encode(perform(request))) ?? Data())
    }

    func start(seconds: Int, protections: Bool, reserve: Int, reply: @escaping (Data) -> Void) {
        send(.start(seconds: seconds, protections: protections, reserve: reserve), reply)
    }
    func renew(reply: @escaping (Data) -> Void) { send(.renew, reply) }
    func update(protections: Bool, reserve: Int, reply: @escaping (Data) -> Void) {
        send(.update(protections: protections, reserve: reserve), reply)
    }
    func status(reply: @escaping (Data) -> Void) { send(.status, reply) }
    func stop(reply: @escaping (Data) -> Void) { send(.stop, reply) }
}
