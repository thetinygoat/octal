import SwiftUI

/// The flat, outlined look shared by the app icon and onboarding.
enum Sticker {
    static let pink = Color(red: 1.0, green: 0.31, blue: 0.64)
    static let yellow = Color(red: 1.0, green: 0.824, blue: 0.247)
    static let ink = Color(red: 0.055, green: 0.051, blue: 0.047)
    static let cream = Color(red: 1.0, green: 0.969, blue: 0.925)
    static let muted = Color(red: 0.353, green: 0.325, blue: 0.376)
}

private func ramp(_ time: Double, _ start: Double, _ end: Double) -> Double {
    let value = min(1, max(0, (time - start) / (end - start)))
    return value * value * (3 - 2 * value)
}

private extension View {
    /// Places a view by its top-left corner inside a top-leading scene.
    func at(_ x: CGFloat, _ y: CGFloat) -> some View { offset(x: x, y: y) }

    /// A filled shape with an ink outline and a hard offset shadow.
    func sticker<S: InsettableShape>(_ shape: S, fill: Color, line: CGFloat = 3, drop: CGFloat = 6) -> some View {
        background {
            ZStack {
                if drop > 0 { shape.fill(Sticker.ink).offset(x: drop, y: drop) }
                shape.fill(fill)
                shape.strokeBorder(Sticker.ink, lineWidth: line)
            }
        }
    }
}

struct WalkthroughArt: View {
    static let size = CGSize(width: 540, height: 250)
    let page: Int
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var start = Date()
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduce)) { frame in
            let t = reduce ? 4.5 : frame.date.timeIntervalSince(start).truncatingRemainder(dividingBy: 6)
            WalkthroughScene(page: page, t: t)
        }
        .accessibilityHidden(true)
    }
}

/// One frame of the artwork. Kept separate from the clock so it can be drawn at a fixed time.
struct WalkthroughScene: View {
    let page: Int
    let t: Double
    var body: some View {
        ZStack(alignment: .topLeading) {
            Sticker.pink
            switch page {
            case 0: WelcomeScene(t: t)
            case 1: ApprovalScene(t: t)
            default: ReadyScene()
            }
        }
        .frame(width: WalkthroughArt.size.width, height: WalkthroughArt.size.height, alignment: .topLeading)
        .overlay(alignment: .bottom) { Sticker.ink.frame(height: 3) }
        .clipped()
        .environment(\.colorScheme, .light)
    }
}

private struct WelcomeScene: View {
    let t: Double
    var body: some View {
        // Three-second period, so the six-second loop wraps without a jump.
        let bob = 3.5 * (1 - cos(t * 2 * .pi / 3))
        ZStack(alignment: .topLeading) {
            Image("Coil").resizable().frame(width: 210, height: 159).at(165, 24 - bob)
            Color.clear.frame(width: 300, height: 22)
                .sticker(UnevenRoundedRectangle(topLeadingRadius: 6, bottomLeadingRadius: 11,
                                                bottomTrailingRadius: 11, topTrailingRadius: 6), fill: Sticker.cream)
                .at(120, 192)
            Sticker.ink.frame(width: 294, height: 2).at(123, 201)
            UnevenRoundedRectangle(bottomLeadingRadius: 4, bottomTrailingRadius: 4).fill(Sticker.ink)
                .frame(width: 40, height: 4).at(250, 203)
        }
    }
}

private struct ApprovalScene: View {
    let t: Double
    private var name: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Octal" }
    var body: some View {
        let on = ramp(t, 1.6, 2.1) - ramp(t, 5.6, 5.95)
        let nudge = 2 * (1 - cos(t * 2 * .pi / 1.5))
        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Login Items & Extensions").font(.system(size: 13, weight: .heavy, design: .rounded))
                Text("BACKGROUND APP ACTIVITY").font(.system(size: 11, weight: .heavy, design: .rounded)).tracking(0.6)
                    .foregroundStyle(Sticker.muted).padding(.top, 12)
                HStack(spacing: 10) {
                    Image("Coil").resizable().frame(width: 24, height: 18).frame(width: 34, height: 34)
                        .sticker(RoundedRectangle(cornerRadius: 9, style: .continuous), fill: Sticker.pink, line: 2, drop: 0)
                    Text(name).font(.system(size: 15, weight: .heavy, design: .rounded))
                    Spacer()
                    Circle().fill(.white).overlay { Circle().strokeBorder(Sticker.ink, lineWidth: 2) }
                        .frame(width: 18, height: 18).offset(x: -10 + 20 * on)
                        .frame(width: 46, height: 26)
                        .background {
                            Capsule().fill(.white)
                            Capsule().fill(Sticker.yellow).opacity(on)
                            Capsule().strokeBorder(Sticker.ink, lineWidth: 2)
                        }
                }
                .padding(.horizontal, 12).padding(.vertical, 9)
                .sticker(RoundedRectangle(cornerRadius: 12, style: .continuous), fill: .white, line: 2, drop: 0)
                .padding(.top, 8)
            }
            .foregroundStyle(Sticker.ink)
            .padding(17)
            .frame(width: 380, alignment: .leading)
            .sticker(RoundedRectangle(cornerRadius: 16, style: .continuous), fill: Sticker.cream)
            .at(80, 38)
            Path { p in
                p.move(to: CGPoint(x: 8, y: 50))
                p.addCurve(to: CGPoint(x: 34, y: 8), control1: CGPoint(x: 6, y: 30), control2: CGPoint(x: 20, y: 16))
                p.move(to: CGPoint(x: 23, y: 6))
                p.addLine(to: CGPoint(x: 35, y: 7))
                p.addLine(to: CGPoint(x: 32, y: 19))
            }
            .stroke(Sticker.ink, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            .frame(width: 50, height: 52).at(372, 148)
            Text("Turn this on").font(.system(size: 12, weight: .heavy, design: .rounded)).foregroundStyle(Sticker.ink)
                .padding(.horizontal, 11).padding(.vertical, 6)
                .sticker(RoundedRectangle(cornerRadius: 9, style: .continuous), fill: Sticker.yellow, line: 2, drop: 3)
                .rotationEffect(.degrees(-4))
                .at(318, 201 - nudge)
        }
    }
}

private struct ReadyScene: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            HStack(spacing: 13) {
                Spacer()
                Image("MenuBarOutline").renderingMode(.template).resizable().frame(width: 22, height: 16)
                    .frame(width: 34, height: 22)
                    .background(.white.opacity(0.24), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                Image(systemName: "wifi").font(.system(size: 12, weight: .semibold))
                Image(systemName: "battery.75percent").font(.system(size: 15))
                Text("9:41").font(.system(size: 12, weight: .bold, design: .rounded))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(width: 400, height: 30)
            .background(Sticker.ink, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .at(70, 40)
            VStack(spacing: 0) {
                row("power", "Stay Awake").background(Sticker.yellow, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                row("timer", "Stay Awake For", chevron: true)
                Sticker.ink.opacity(0.22).frame(height: 1).padding(.horizontal, 8).padding(.vertical, 5)
                row("checkmark", "Stop at Low Battery or When Hot")
            }
            .font(.system(size: 13, weight: .bold, design: .rounded))
            .foregroundStyle(Sticker.ink)
            .padding(9)
            .frame(width: 300)
            .sticker(RoundedRectangle(cornerRadius: 13, style: .continuous), fill: Sticker.cream)
            .at(170, 78)
        }
    }

    private func row(_ symbol: String, _ label: String, chevron: Bool = false) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 12, weight: .bold)).frame(width: 15)
            Text(label)
            Spacer(minLength: 0)
            if chevron { Image(systemName: "chevron.right").font(.system(size: 9, weight: .heavy)) }
        }
        .padding(.horizontal, 8).frame(height: 32)
    }
}
