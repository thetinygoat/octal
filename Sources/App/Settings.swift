import SwiftUI

struct PreferencesView: View {
    @ObservedObject var model: Model
    @State private var confirming = false

    var body: some View {
        Form {
            Section {
                Stepper(value: Binding(get: { model.reserve }, set: {
                    model.configure(protect: model.protections, level: $0)
                }), in: 1...100) {
                    HStack {
                        Text("Low battery level")
                        Spacer()
                        Text("\(model.reserve)%").monospacedDigit().foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Low battery")
            } footer: {
                Text("On battery, Octal stops keeping your Mac awake when the charge falls to this level, so it can sleep before the battery runs flat. Only applies while Stop at Low Battery or When Hot is checked in the menu.")
            }
            .disabled(model.busy || model.active && !model.ownsSession)
            Section {
                HStack {
                    Text(model.availability.rawValue)
                    Spacer()
                    if model.ready {
                        Button("Uninstall…") { confirming = true }
                            .disabled(model.active || model.busy)
                    } else if !model.recovering {
                        Button("Set Up…") { model.onSetup?() }
                    }
                }
                if let problem = model.problem { Text(problem).foregroundStyle(.orange) }
                if model.recovering || model.availability == .unavailable || model.problem != nil {
                    Button("Check Again") { model.perform(.refresh) }.disabled(model.busy)
                }
                DisclosureGroup("If your Mac won’t sleep") {
                    Text("Octal turns normal sleep back on when it stops. If your Mac still won’t sleep, leave the helper installed, check that no other app is keeping it awake, then run this in Terminal.")
                    Text("sudo /usr/bin/pmset -a disablesleep 0").font(.system(.body, design: .monospaced)).textSelection(.enabled)
                }
            } header: {
                Text("Helper")
            } footer: {
                Text("The helper is the background part of Octal that changes your Mac’s sleep setting. Uninstall it before deleting Octal.")
            }
            Section("Setup") {
                HStack {
                    Text("Setup guide")
                    Spacer()
                    Button("Show Again…") { model.onSetup?() }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 444)
        .alert("Uninstall the helper?", isPresented: $confirming) {
            Button("Cancel", role: .cancel) { }
            Button("Uninstall", role: .destructive) { model.perform(.remove) }
        } message: {
            Text("Octal can’t keep your Mac awake until you set the helper up again.")
        }
    }
}

struct DurationView: View {
    @ObservedObject var model: Model
    let close: () -> Void
    @State private var hours: Int
    @State private var minutes: Int

    init(model: Model, close: @escaping () -> Void) {
        self.model = model
        self.close = close
        _hours = State(initialValue: model.prefs.customMinutes / 60)
        _minutes = State(initialValue: model.prefs.customMinutes % 60)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Picker("Hours", selection: $hours) {
                    ForEach(0..<25) { Text("\($0)").tag($0) }
                }
                Picker("Minutes", selection: $minutes) {
                    ForEach(0..<60) { Text("\($0)").tag($0) }
                }.disabled(hours == 24)
            }
            .onChange(of: hours) { _, new in if new == 24 { minutes = 0 } }
            HStack {
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button("Stay Awake") {
                    model.prefs.customMinutes = hours * 60 + minutes
                    model.start(minutes: model.prefs.customMinutes)
                    close()
                }.keyboardShortcut(.defaultAction)
                    .disabled(hours + minutes == 0 || model.active || model.busy || !model.ready)
            }
        }
        .padding(22).frame(width: 365)
    }
}
