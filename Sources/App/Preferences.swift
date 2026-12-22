import Foundation

struct Preferences {
    let store: UserDefaults
    init(_ store: UserDefaults = .standard) {
        self.store = store
        store.register(defaults: ["protections": true, "reserve": 20, "customMinutes": 90])
    }

    var protections: Bool {
        get { store.bool(forKey: "protections") }
        nonmutating set { store.set(newValue, forKey: "protections") }
    }
    var reserve: Int {
        get { min(100, max(1, store.integer(forKey: "reserve"))) }
        nonmutating set { store.set(min(100, max(1, newValue)), forKey: "reserve") }
    }
    var customMinutes: Int {
        get { min(1440, max(1, store.integer(forKey: "customMinutes"))) }
        nonmutating set { store.set(min(1440, max(1, newValue)), forKey: "customMinutes") }
    }
    var introduced: Bool {
        get { store.bool(forKey: "introduced") }
        nonmutating set { store.set(newValue, forKey: "introduced") }
    }

    static func remaining(_ seconds: Int) -> String {
        let minutes = (max(0, seconds) + 59) / 60
        if minutes < 60 { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60) hr" : "\(minutes / 60) hr \(minutes % 60) min"
    }
}
