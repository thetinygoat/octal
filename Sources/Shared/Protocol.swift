import Foundation

enum Octal {
    #if DEBUG
    static let appID = "dev.thetinygoat.octal.debug"
    #else
    static let appID = "dev.thetinygoat.octal"
    #endif
    static let service = appID + ".helper"
    static let plist = service + ".plist"

    static func requirement(for identifier: String) -> String {
        "anchor apple generic and certificate leaf[subject.OU] = \"DP5STKBRSS\" and identifier \"\(identifier)\""
    }
}

struct Snapshot: Codable {
    enum State: String, Codable { case off, active, recovering }
    let state: State
    let reason: String
    let error: String?
    let protections: Bool
    let reserve: Int
    let remaining: Int?
}

// No client-supplied paths, command strings, process IDs or user IDs cross this boundary.
@objc(OctalPowerService) protocol PowerService {
    func start(seconds: Int, protections: Bool, reserve: Int, reply: @escaping (Data) -> Void)
    func renew(reply: @escaping (Data) -> Void)
    func update(protections: Bool, reserve: Int, reply: @escaping (Data) -> Void)
    func stop(reply: @escaping (Data) -> Void)
    func status(reply: @escaping (Data) -> Void)
}
