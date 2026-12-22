import SwiftUI

/// Colors shared by onboarding. The pink is the app icon's.
enum Brand {
    static let pink = Color(red: 1.0, green: 0.31, blue: 0.64)
    static let blush = Color(red: 1.0, green: 0.929, blue: 0.961)
    static let selection = Color(red: 1.0, green: 0.863, blue: 0.922)
    static let ink = Color(red: 0.114, green: 0.102, blue: 0.122)
    static let muted = Color(red: 0.42, green: 0.396, blue: 0.439)
    static let hairline = ink.opacity(0.08)
    static let shade = Color(red: 0.47, green: 0.157, blue: 0.314)
}

private extension View {
    /// Places a view by its top-left corner inside a top-leading scene.
    func at(_ x: CGFloat, _ y: CGFloat) -> some View { offset(x: x, y: y) }

    /// A white surface with a hairline edge and a soft shadow.
    func card(radius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background {
            shape.fill(.white).shadow(color: Brand.shade.opacity(0.13), radius: 16, y: 12)
            shape.strokeBorder(Brand.hairline)
        }
    }
}

struct WalkthroughArt: View {
    static let size = CGSize(width: 540, height: 250)
    let page: Int
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var on = false
    var body: some View {
        WalkthroughScene(page: page, on: on)
            // The only motion: the switch turns on once, then stays. It starts after the window has
            // settled, because an animation begun as a view appears also animates its first layout.
            .task {
                if !reduce { try? await Task.sleep(for: .seconds(1)) }
                guard !Task.isCancelled else { return }
                withAnimation(reduce ? nil : .easeInOut(duration: 0.45)) { on = true }
            }
            .accessibilityHidden(true)
    }
}

/// The artwork for one step. `on` is the state of the switch in step two.
struct WalkthroughScene: View {
    let page: Int
    let on: Bool
    var body: some View {
        ZStack(alignment: .topLeading) {
            Brand.blush
            switch page {
            case 0: WelcomeScene()
            case 1: ApprovalScene(on: on)
            default: ReadyScene()
            }
        }
        .frame(width: WalkthroughArt.size.width, height: WalkthroughArt.size.height, alignment: .topLeading)
        .overlay(alignment: .bottom) { Brand.hairline.frame(height: 1) }
        .clipped()
        .environment(\.colorScheme, .light)
    }
}

/// The app icon's tile and coil, drawn flat so it stays crisp at any size.
private struct IconTile: View {
    let side: CGFloat
    var body: some View {
        Image("Coil").resizable().frame(width: side * 0.75, height: side * 0.75 / 1.32)
            .frame(width: side, height: side)
            .background(Brand.pink, in: RoundedRectangle(cornerRadius: side * 0.232, style: .continuous))
    }
}

private struct WelcomeScene: View {
    private let edge = Brand.ink.opacity(0.14)
    var body: some View {
        ZStack(alignment: .topLeading) {
            IconTile(side: 112)
                .shadow(color: Color(red: 0.84, green: 0.145, blue: 0.478).opacity(0.26), radius: 17, y: 16)
                .at(214, 40)
            Ellipse().fill(Brand.shade.opacity(0.2)).frame(width: 220, height: 14).blur(radius: 9).at(160, 190)
            UnevenRoundedRectangle(topLeadingRadius: 6, topTrailingRadius: 6)
                .fill(Color(red: 0.969, green: 0.961, blue: 0.976))
                .overlay { UnevenRoundedRectangle(topLeadingRadius: 6, topTrailingRadius: 6).strokeBorder(edge) }
                .frame(width: 280, height: 9).at(130, 178)
            UnevenRoundedRectangle(bottomLeadingRadius: 9, bottomTrailingRadius: 9)
                .fill(Color(red: 0.867, green: 0.847, blue: 0.882))
                .overlay { UnevenRoundedRectangle(bottomLeadingRadius: 9, bottomTrailingRadius: 9).strokeBorder(edge) }
                .frame(width: 280, height: 8).at(130, 187)
            UnevenRoundedRectangle(bottomLeadingRadius: 3, bottomTrailingRadius: 3).fill(Brand.ink.opacity(0.22))
                .frame(width: 40, height: 3).at(250, 187)
        }
    }
}

private struct ApprovalScene: View {
    let on: Bool
    private var name: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Octal" }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Login Items & Extensions").font(.system(size: 13, weight: .semibold))
            Text("Background App Activity").font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Brand.muted).padding(.top, 12)
            HStack(spacing: 10) {
                IconTile(side: 32)
                Text(name).font(.system(size: 14, weight: .medium))
                Spacer()
                Circle().fill(.white).shadow(color: .black.opacity(0.22), radius: 1.5, y: 1)
                    .frame(width: 20, height: 20).offset(x: on ? 8 : -8)
                    .frame(width: 40, height: 24)
                    .background(on ? Color(red: 0.204, green: 0.78, blue: 0.349) : Color(red: 0.835, green: 0.82, blue: 0.851),
                                in: Capsule())
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(Color(red: 0.965, green: 0.957, blue: 0.969), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .padding(.top, 8)
        }
        .foregroundStyle(Brand.ink)
        .padding(16)
        .frame(width: 360, alignment: .leading)
        .card(radius: 14)
        .at(90, 56)
    }
}

private struct ReadyScene: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            HStack(spacing: 12) {
                Spacer()
                Image("MenuBarOutline").renderingMode(.template).resizable().frame(width: 22, height: 16)
                    .frame(width: 32, height: 20)
                    .background(Brand.ink.opacity(0.1), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                Image(systemName: "wifi").font(.system(size: 12, weight: .medium))
                Image(systemName: "battery.75percent").font(.system(size: 15))
                Text("9:41").font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(Brand.ink)
            .padding(.horizontal, 12)
            .frame(width: 420, height: 28)
            .background {
                RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.white.opacity(0.8))
                RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Brand.hairline)
            }
            .at(60, 52)
            VStack(spacing: 0) {
                row("Stay Awake").background(Brand.selection, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                row("Stay Awake For", chevron: true)
                Brand.ink.opacity(0.1).frame(height: 1).padding(.horizontal, 10).padding(.vertical, 4)
                row("Stop at Low Battery or When Hot", checked: true)
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Brand.ink)
            .padding(5)
            .frame(width: 280)
            .card(radius: 10)
            .at(200, 88)
        }
    }

    private func row(_ label: String, checked: Bool = false, chevron: Bool = false) -> some View {
        HStack(spacing: 0) {
            Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).opacity(checked ? 1 : 0)
                .frame(width: 28)
            Text(label).lineLimit(1)
            Spacer(minLength: 0)
            if chevron {
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(Brand.muted)
            }
        }
        .padding(.trailing, 10).frame(height: 28)
    }
}
