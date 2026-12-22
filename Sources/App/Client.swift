import Foundation

enum ClientError: Error { case unavailable, timedOut, invalidResponse }

final class Client {
    private let connection: NSXPCConnection

    convenience init() {
        self.init(connection: NSXPCConnection(machServiceName: Octal.service, options: .privileged),
                  requirement: Octal.requirement(for: Octal.service))
    }

    init(connection: NSXPCConnection, requirement: String) {
        self.connection = connection
        connection.remoteObjectInterface = NSXPCInterface(with: PowerService.self)
        connection.setCodeSigningRequirement(requirement)
        connection.interruptionHandler = { [weak connection] in connection?.invalidate() }
        connection.resume()
    }

    deinit { connection.invalidate() }
    func close() { connection.invalidate() }

    // Only use this blocking adapter off the app's UI thread.
    func call(_ request: (PowerService, @escaping (Data) -> Void) -> Void) throws -> Snapshot {
        let ready = DispatchSemaphore(value: 0)
        var result: Data?
        guard let service = connection.remoteObjectProxyWithErrorHandler({ _ in ready.signal() }) as? PowerService
        else { throw ClientError.unavailable }
        request(service) { data in result = data; ready.signal() }
        guard ready.wait(timeout: .now() + 15) == .success else {
            connection.invalidate()
            throw ClientError.timedOut
        }
        guard let result else { throw ClientError.unavailable }
        guard let state = try? JSONDecoder().decode(Snapshot.self, from: result) else {
            throw ClientError.invalidResponse
        }
        return state
    }
}
