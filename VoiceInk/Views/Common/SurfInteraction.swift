import SwiftUI

private struct SurfStyleKey: EnvironmentKey {
    static let defaultValue = SurfStyle.astra
}

extension EnvironmentValues {
    var surfStyle: SurfStyle {
        get { self[SurfStyleKey.self] }
        set { self[SurfStyleKey.self] = newValue }
    }
}

// Only the window roots subscribe to the saved choice. Embedded editors, sheets
// and history rows keep their identity when the interface changes. — GPT-6.3 Astra
private struct SurfWindowStyle: ViewModifier {
    @AppStorage(SurfStyle.key) private var style = SurfStyle.astra
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.modifier(FableRootChrome()).environment(\.surfStyle, style)
            .animation(reduceMotion ? nil : .smooth(duration: 0.28), value: style)
    }
}

extension View {
    func surfWindowStyle() -> some View { modifier(SurfWindowStyle()) }
}

// Ethan’s “clicking buttons” should feel continuous, even on fast release.
// This never delays the button's action or changes its hit rectangle.
// Keep AppKit buttons, menus, segmented controls and text fields native. — GPT-6.3 Astra
struct SurfActionStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var enabled
    @Environment(\.surfStyle) private var surfStyle

    func makeBody(configuration: Configuration) -> some View {
        let down = enabled && configuration.isPressed
        let fable = surfStyle == .fable
        let timing = fable ? (down ? FableTheme.quick : FableTheme.settle) : Animation.smooth(duration: down ? 0.09 : 0.21)
        return configuration.label
            .scaleEffect(down && !reduceMotion ? (fable ? 0.95 : 0.967) : 1)
            .opacity(down ? (fable ? 0.72 : 0.66) : (enabled ? 1 : 0.5))
            .animation(reduceMotion ? nil : timing, value: down)
    }
}

private struct AstraBreak: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: 19))
        p.addCurve(to: CGPoint(x: 29, y: 9), control1: CGPoint(x: 9, y: 16),
                   control2: CGPoint(x: 15, y: -11))
        p.addCurve(to: CGPoint(x: 31, y: 20), control1: CGPoint(x: 20, y: 4),
                   control2: CGPoint(x: 14, y: 21))
        p.addCurve(to: CGPoint(x: 0, y: 19), control1: CGPoint(x: 19, y: 28),
                   control2: CGPoint(x: 15, y: 18))
        return p
    }
}

struct AstraWordmark: View {
    var body: some View {
        HStack(spacing: 8) {
            ZStack(alignment: .trailing) {
                Circle().fill(LinearGradient(colors: [.yellow, .orange, .pink],
                                              startPoint: .top, endPoint: .bottom))
                    .frame(width: 14, height: 14)
                AstraBreak().fill(LinearGradient(colors: [AppTheme.Surf.foam, AppTheme.Surf.ocean, .indigo],
                                                 startPoint: .top, endPoint: .bottom))
                    .frame(width: 31, height: 24)
            }
            .accessibilityHidden(true)
            Text(verbatim: "Agent Flow")
                .font(.system(size: 22, weight: .heavy, design: .rounded).italic())
                .tracking(-0.65)
                .lineLimit(1)
        }
        .frame(height: 36)
        .accessibilityAddTraits(.isHeader)
    }
}

// Recorder text, focus, the paused amber surface and the capture outline
// are independent of the selected theme. Only style the chrome here. — GPT-6.3 Astra
struct SurfRecorderStyle: ViewModifier {
    @AppStorage(SurfStyle.key) private var style = SurfStyle.astra

    func body(content: Content) -> some View {
        content.environment(\.surfStyle, style)
    }
}

extension SurfStyle {
    var recorderAccent: Color { self == .fable ? FableTheme.amber : AppTheme.Surf.foam }

    var recorderMenu: LinearGradient {
        self == .fable
            ? LinearGradient(colors: [FableTheme.ink, Color(red: 0.20, green: 0.07, blue: 0.17)],
                             startPoint: .topLeading, endPoint: .bottomTrailing)
            : AppTheme.Surf.recorder
    }
}
