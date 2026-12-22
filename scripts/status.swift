import CoreGraphics
import Foundation

func displaySummary() -> String {
    var ids = [CGDirectDisplayID](repeating: 0, count: 16)
    var count: UInt32 = 0
    guard CGGetOnlineDisplayList(UInt32(ids.count), &ids, &count) == .success else { return "unknown" }
    let displays = ids.prefix(Int(count)).map { id in
        let kind = CGDisplayIsBuiltin(id) != 0 ? "internal" : "external"
        return kind + (CGDisplayIsAsleep(id) != 0 ? "-asleep" : "-awake")
    }
    return displays.isEmpty ? "none" : displays.joined(separator: "+")
}

@main struct Status {
    static func main() {
        let system = SystemReadings()
        let battery = system.reading
        let lid = system.lidClosed.map { $0 ? "closed" : "open" } ?? "unknown"
        let flag = system.disabled.map { $0 ? "1" : "0" } ?? "unknown"
        let source = system.external.map { $0 ? "AC" : "battery" } ?? "unknown"
        print([lid, flag, source, battery.percent.map(String.init) ?? "?", battery.heat, displaySummary()].joined(separator: "\t"))
    }
}
