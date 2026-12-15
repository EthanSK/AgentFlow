import SwiftUI

extension View {
    func surfWindowStyle() -> some View { tint(AppTheme.Accent.primary) }
}

// Ethan’s “clicking buttons” should feel continuous, even on fast release.
// This never delays the button's action or changes its hit rectangle.
// Keep AppKit buttons, menus, segmented controls and text fields native. — GPT-6.3 Astra
struct SurfActionStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let down = enabled && configuration.isPressed
        let timing = Animation.smooth(duration: down ? 0.09 : 0.21)
        return configuration.label
            .scaleEffect(down && !reduceMotion ? 0.967 : 1)
            .opacity(down ? 0.66 : (enabled ? 1 : 0.5))
            .animation(reduceMotion ? nil : timing, value: down)
    }
}

struct AstraWordmark: View {
    var body: some View {
        HStack(spacing: 8) {
            // Use the installed artwork, including the sunset and rider. — GPT-6.3 Astra
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: 40, height: 40)
                .accessibilityHidden(true)
            // Size the title from the full name. A wave with its own width can
            // let SwiftUI truncate the text even when the line fits. — GPT-6.3 Astra
            Text(verbatim: "Agent Flow")
                .font(.system(size: 22, weight: .heavy, design: .rounded).italic())
                .tracking(-0.65)
                .lineLimit(1)
                .fixedSize()
                .padding(.bottom, 6)
                .overlay(alignment: .bottom) {
                    TitleSwell(strong: true)
                        .frame(height: 6)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
        }
        .frame(height: 40)
        .accessibilityAddTraits(.isHeader)
    }
}
