import Foundation
import IOKit

struct Reading {
    let percent: Int?
    let draining: Bool?
    let thermal: ProcessInfo.ThermalState?

    func stopReason(reserve: Int) -> String? {
        if thermal == .serious || thermal == .critical { return "High thermal pressure" }
        guard let percent, let draining, thermal == .nominal || thermal == .fair else {
            return "Power or thermal reading unavailable"
        }
        return draining && percent <= reserve ? "Battery at \(percent)%" : nil
    }
}

struct SystemReadings {
    private func properties(_ service: String, _ keys: [String]) -> [String: NSNumber] {
        let item = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(service))
        guard item != 0 else { return [:] }
        defer { IOObjectRelease(item) }
        var values: [String: NSNumber] = [:]
        for key in keys {
            values[key] = IORegistryEntryCreateCFProperty(item, key as CFString, nil, 0)?
                .takeRetainedValue() as? NSNumber
        }
        return values
    }

    var disabled: Bool? { properties("IOPMrootDomain", ["SleepDisabled"])["SleepDisabled"]?.boolValue }
    var lidClosed: Bool? { properties("IOPMrootDomain", ["AppleClamshellState"])["AppleClamshellState"]?.boolValue }

    var reading: Reading {
        let battery = properties("AppleSmartBattery", ["CurrentCapacity", "MaxCapacity", "ExternalConnected", "IsCharging"])
        let thermal = ProcessInfo.processInfo.thermalState
        guard let capacity = battery["CurrentCapacity"]?.intValue,
              let maximum = battery["MaxCapacity"]?.intValue,
              maximum > 0, (0...maximum).contains(capacity),
              let external = battery["ExternalConnected"]?.boolValue,
              let charging = battery["IsCharging"]?.boolValue else {
            return Reading(percent: nil, draining: nil, thermal: thermal)
        }
        return Reading(percent: Int(100 * Double(capacity) / Double(maximum)),
                       draining: !external || !charging, thermal: thermal)
    }

    var external: Bool? { properties("AppleSmartBattery", ["ExternalConnected"])["ExternalConnected"]?.boolValue }
}

extension Reading {
    var heat: String {
        switch thermal {
        case .nominal: "Normal"
        case .fair: "Warm"
        case .serious: "Hot"
        case .critical: "Critical"
        default: "Unknown"
        }
    }
}
