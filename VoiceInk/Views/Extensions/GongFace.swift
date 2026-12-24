import SwiftUI

/// The brass gong from the Gong Room page, small enough for a settings row. It swings
/// and sends out rings on every strike, including real recordings, so the page shows
/// that the switch works. Between strikes it hangs still and costs nothing. — Claude Opus 5.6
struct GongFace: View {
    /// Counts up once per gong. Each change plays the swing. — Claude Opus 5.6
    let strikes: Int
    /// Dulls the brass while Gong Room is off. — Claude Opus 5.6
    var lit = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let diameter: CGFloat = 58
    private static let glint = Color(red: 1, green: 0.93, blue: 0.67)
    private static let brass = Color(red: 0.93, green: 0.71, blue: 0.36)
    private static let shade = Color(red: 0.55, green: 0.31, blue: 0.13)
    private static let lacquer = Color(red: 0.19, green: 0.07, blue: 0.04)
    private static let cord = Color(red: 0.70, green: 0.28, blue: 0.20)

    var body: some View {
        ZStack {
            ForEach(0..<3, id: \.self) { ring in ripple(after: Double(ring) * 0.26) }
            hangingGong
        }
        .frame(width: 92, height: 92)
        .saturation(lit ? 1 : 0.35)
        .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: lit)
        .accessibilityHidden(true)
    }

    private var hangingGong: some View {
        let swing: [Double] = reduceMotion ? [0] : [0, 6, -4.5, 3, -1.5]
        return metal
            .background { cords }
            .offset(y: 6)
            .phaseAnimator(swing, trigger: strikes) { gong, angle in
                gong.rotationEffect(.degrees(angle), anchor: UnitPoint(x: 0.5, y: -0.25))
            } animation: { _ in
                .easeInOut(duration: 0.24)
            }
    }

    /// Reduce Motion keeps the rings in place and lets them fade. — Claude Opus 5.6
    private func ripple(after delay: Double) -> some View {
        Circle()
            .strokeBorder(Self.brass, lineWidth: 1.5)
            .frame(width: Self.diameter, height: Self.diameter)
            .offset(y: 6)
            .phaseAnimator(Ripple.allCases, trigger: strikes) { ring, phase in
                ring.scaleEffect(phase == .spread && !reduceMotion ? 1.45 : 1.04)
                    .opacity(phase == .struck ? 0.85 : 0)
            } animation: { phase in
                phase == .spread ? .easeOut(duration: 1.6).delay(delay) : .linear(duration: 0.01)
            }
    }

    private enum Ripple: CaseIterable {
        case still, struck, spread
    }

    private var metal: some View {
        ZStack {
            Circle().fill(AngularGradient(
                colors: [Self.brass, Self.glint, Self.brass, Self.shade, Self.brass, Self.glint, Self.shade, Self.brass],
                center: .center, angle: .degrees(-70)))
            Circle().strokeBorder(Self.lacquer.opacity(0.55), lineWidth: 1).padding(4)
            Circle().fill(RadialGradient(
                colors: [Self.lacquer.opacity(0.85), Self.shade.opacity(0.7), Self.brass.opacity(0.1)],
                center: .center, startRadius: 5, endRadius: 24)).padding(6)
            ForEach([9.0, 12.0, 15.0], id: \.self) { inset in
                Circle().strokeBorder(Self.lacquer.opacity(0.28), lineWidth: 0.6).padding(inset)
            }
            Circle().fill(RadialGradient(
                colors: [Self.glint, Self.brass, Self.shade],
                center: UnitPoint(x: 0.35, y: 0.27), startRadius: 0, endRadius: 17)).padding(19)
        }
        .frame(width: Self.diameter, height: Self.diameter)
        .shadow(color: .black.opacity(0.32), radius: 4, y: 3)
    }

    private var cords: some View {
        ForEach([-1.0, 1.0], id: \.self) { side in
            Capsule()
                .fill(Self.cord)
                .frame(width: 2.5, height: 22)
                .rotationEffect(.degrees(side * 18))
                .offset(x: side * 18, y: -31)
        }
    }
}
