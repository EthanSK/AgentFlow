import SwiftUI

/// Compact utilities and popovers keep the palette without fitting a second
/// animated ocean into a small reading area. — GPT-6.3 Astra
struct SurfBackdrop: View {
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        ZStack(alignment: .bottom) {
            AppTheme.Surface.window
            if contrast != .increased {
                LinearGradient(colors: [AppTheme.Surf.sand, .clear, AppTheme.Surf.mist],
                               startPoint: .topTrailing, endPoint: .bottomLeading)
                RadialGradient(colors: [AppTheme.Surf.foam.opacity(0.13), .clear],
                               center: .topLeading, startRadius: 0, endRadius: 375)
            }
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A pair of shallow wave faces keeps the same line through headers, cards and
/// the edge of the workspace. The contents above it remain still. — GPT-6.3 Astra
struct SurfWash: View {
    var body: some View {
        ZStack {
            SurfBreak()
                .fill(LinearGradient(colors: [AppTheme.Surf.foam, AppTheme.Surf.ocean],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            SurfBreak()
                .fill(AppTheme.Surf.foam.opacity(0.6))
                .scaleEffect(x: -1, y: 0.64, anchor: .bottom)
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct SurfBreak: Shape {
    func path(in rect: CGRect) -> Path {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + rect.width * x, y: rect.minY + rect.height * y)
        }
        return Path { path in
            path.move(to: point(-0.02, 0.42))
            path.addCurve(to: point(0.46, 0.64), control1: point(0.13, 0.06), control2: point(0.32, 0.58))
            path.addCurve(to: point(1.02, 0.2), control1: point(0.68, 0.76), control2: point(0.77, 0.05))
            path.addLine(to: point(1.02, 1.02))
            path.addLine(to: point(-0.02, 1.02))
            path.closeSubpath()
        }
    }
}

/// Static reflections on the History cards. Only the ocean behind them
/// moves, even when scrolling a long transcript. — GPT-6.3 Astra
struct HistoryGlass: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var opaque

    var body: some View {
        let card = RoundedRectangle(cornerRadius: 17, style: .continuous)
        let dark = scheme == .dark
        let rim = dark ? AppTheme.Surf.foam : AppTheme.Surf.ocean
        let dusk = Color(red: 0.96, green: 0.45, blue: 0.65)
        let solid = opaque || contrast == .increased
        ZStack {
            // Let the wave show through History without fading the transcript
            // or the controls. Keep the solid accessibility surface. — GPT-6.3 Astra
            card.fill(AppTheme.Surface.cardFill)
                .opacity(solid ? 1 : (dark ? 0.76 : 0.82))
            if !solid {
                card.fill(RadialGradient(colors: [rim.opacity(dark ? 0.10 : 0.05), .clear],
                                         center: .topLeading, startRadius: 0, endRadius: 235))
                card.fill(RadialGradient(colors: [dusk.opacity(0.085), .clear],
                                         center: .bottomTrailing, startRadius: 0, endRadius: 210))
                card.strokeBorder(LinearGradient(colors: [
                    rim.opacity(dark ? 0.52 : 0.3), Color.primary.opacity(0.09),
                    Color.primary.opacity(0.07), dusk.opacity(0.32)
                ], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
            } else {
                card.strokeBorder(Color.primary.opacity(0.56), lineWidth: 1)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct AppCardBackground: View {
    var isSelected: Bool = false
    var cornerRadius: CGFloat = 12

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius)
            .fill(AppTheme.Surface.cardFill)
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .strokeBorder(
                        isSelected ? AppTheme.Selection.border : AppTheme.Border.subtle,
                        lineWidth: isSelected ? 1.5 : 1
                    )
            )
    }
}

struct AppMaterialCardBackground: View {
    var isSelected: Bool = false
    var cornerRadius: CGFloat = 12

    static let fill = AppTheme.Surface.materialCard

    static func border(for isSelected: Bool) -> Color {
        isSelected ? AppTheme.Selection.border : AppTheme.Border.card
    }

    static func lineWidth(for isSelected: Bool) -> CGFloat {
        isSelected ? 1.5 : 1
    }

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius)
            .fill(Self.fill)
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .strokeBorder(
                        Self.border(for: isSelected),
                        lineWidth: Self.lineWidth(for: isSelected)
                    )
            )
    }
}

struct MetricTintBackground: View {
    let color: Color
    var cornerRadius: CGFloat = AppTheme.Radius.card

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius)
            .fill(
                LinearGradient(
                    gradient: Gradient(stops: [
                        .init(color: color.opacity(0.15), location: 0),
                        .init(color: AppTheme.Surface.window.opacity(0.1), location: 0.6)
                    ]),
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .stroke(
                        LinearGradient(
                            gradient: Gradient(colors: [
                                AppTheme.Border.subtle,
                                AppTheme.Border.subtle.opacity(0.4)
                            ]),
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1
                    )
            )
            .shadow(color: Color.black.opacity(0.05), radius: 5, y: 3)
    }
}
