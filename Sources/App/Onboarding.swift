import SwiftUI
import ServiceManagement

struct Onboarding: View {
    static let size = NSSize(width: 540, height: 474)
    @ObservedObject var model: Model
    /// Called with true when the last step is finished, false when setup is put off.
    let close: (Bool) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.colorScheme) private var scheme
    @State private var page: Int

    init(model: Model, page: Int = 0, close: @escaping (Bool) -> Void) {
        self.model = model
        self.close = close
        _page = State(initialValue: page)
    }

    private var dark: Bool { scheme == .dark }
    private var paper: Color { dark ? Color(red: 0.118, green: 0.114, blue: 0.129) : .white }
    private var text: Color { dark ? Color(red: 0.957, green: 0.949, blue: 0.965) : Brand.ink }
    private var sub: Color { dark ? Color(red: 0.71, green: 0.686, blue: 0.729) : Brand.muted }

    private var name: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Octal" }
    private var title: String {
        if page == 0 { return "Run agents with the lid closed" }
        if page == 2 { return "Find Octal in the menu bar" }
        if model.availability == .move { return "Move Octal to Applications" }
        return model.ready ? "Helper approved" : "Approve Octal’s helper"
    }
    private var detail: String {
        switch page {
        case 0: return "Octal keeps your Mac awake after you close it, even on battery. The display still turns off."
        case 1:
            switch model.availability {
            case .move: return "Move \(name) to your Applications folder, then open it from there to set up the helper."
            case .approve: return "Octal uses a background helper to change sleep settings, and macOS needs you to approve it. Switch on \(name) in Login Items."
            case .ready: return "The helper is running. It turns normal sleep back on when you stop Octal or quit the app."
            case .unavailable: return "Octal can’t reach its helper. Check that \(name) is switched on in Login Items, then try again."
            default: return "Octal uses a background helper to change sleep settings. macOS will ask you to approve it."
            }
        default:
            return model.protections ?
                "Choose Stay Awake, then close the lid. If the battery gets low or your Mac gets too hot, Octal lets it sleep." :
                "Choose Stay Awake, then close the lid. Your Mac stays awake until you choose Stop or the timer ends."
        }
    }
    private var actionTitle: String {
        if page == 0 { return "Get Started" }
        if page == 2 { return "Done" }
        switch model.availability {
        case .move: return "Show in Finder"
        case .install: return "Set Up Helper"
        case .approve: return "Open System Settings"
        case .unavailable: return "Try Again"
        case .ready: return "Continue"
        }
    }

    private func advance(_ target: Int) {
        withAnimation(reduce ? nil : .easeInOut(duration: 0.34)) { page = target }
    }

    private func primary() {
        switch page {
        case 0: advance(1)
        case 1:
            switch model.availability {
            case .move: NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
            case .approve: SMAppService.openSystemSettingsLoginItems()
            case .install: model.perform(.register)
            case .ready: advance(2)
            case .unavailable: model.perform(.refresh)
            }
        default: close(true)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                WalkthroughArt(page: page).id(page).transition(.opacity)
            }.frame(height: WalkthroughArt.size.height)
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    ForEach(0..<3) { step in
                        Capsule()
                            .fill(step == page ? Brand.pink : text.opacity(dark ? 0.26 : 0.16))
                            .frame(width: step == page ? 18 : 6, height: 6)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Step \(page + 1) of 3")
                VStack(spacing: 8) {
                    Text(title).font(.system(size: 24, weight: .bold)).tracking(-0.3)
                    Text(detail).font(.system(size: 14)).foregroundStyle(sub)
                        .multilineTextAlignment(.center).lineSpacing(3)
                        .frame(width: 400).fixedSize(horizontal: false, vertical: true)
                }
                .id(page)
                .transition(.opacity)
                .padding(.top, 14)
                if page == 1, let problem = model.problem {
                    Text(problem).font(.system(size: 12, weight: .medium))
                        .foregroundStyle(dark ? Color.orange : Color(red: 0.66, green: 0.24, blue: 0.04))
                        .lineLimit(2).padding(.top, 6)
                }
                Spacer(minLength: 0)
                HStack(spacing: 14) {
                    if page > 0 {
                        Button { advance(page - 1) } label: {
                            Image(systemName: "chevron.left").font(.system(size: 13, weight: .semibold))
                                .frame(width: 40, height: 40).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityLabel("Back")
                    }
                    Spacer()
                    if page != 2 && !model.ready {
                        Button("Not Now") { close(false) }.buttonStyle(.plain)
                            .font(.system(size: 14, weight: .medium)).foregroundStyle(sub)
                    }
                    Button(action: primary) {
                        Text(actionTitle).font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(paper)
                            .padding(.horizontal, 20).frame(minWidth: 110, minHeight: 40)
                            .background(text, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain).keyboardShortcut(.defaultAction)
                    .disabled(model.busy).opacity(model.busy ? 0.6 : 1)
                }
            }
            .foregroundStyle(text)
            .padding(.horizontal, 28).padding(.top, 24).padding(.bottom, 22)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(paper)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .ignoresSafeArea()
        .onChange(of: model.ready) { _, ready in
            if page == 1 && ready {
                advance(2)
                NSApp.activate(ignoringOtherApps: true)
            } else if page == 2 && !ready { advance(1) }
        }
    }
}
