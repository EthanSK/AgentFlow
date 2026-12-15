import SwiftUI

/// Compact utilities and popovers keep the palette without fitting a second
/// animated ocean into a small reading area. — GPT-6.3 Astra
struct SurfBackdrop: View {
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.surfStyle) private var surfStyle

    // Fable draws this piece its own way; Astra's drawing below is unchanged. — Claude Fable 5.2
    @ViewBuilder var body: some View {
        if surfStyle == .fable { FableBackdrop() } else { astraBackdrop }
    }

    private var astraBackdrop: some View {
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
    @Environment(\.surfStyle) private var surfStyle

    // Fable draws this piece its own way; Astra's drawing below is unchanged. — Claude Fable 5.2
    @ViewBuilder var body: some View {
        if surfStyle == .fable { FableWash() } else { astraWash }
    }

    private var astraWash: some View {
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

struct AppCardBackground: View {
    var isSelected: Bool = false
    var cornerRadius: CGFloat = 12
    @Environment(\.surfStyle) private var surfStyle

    // Fable draws this piece its own way; Astra's drawing below is unchanged. — Claude Fable 5.2
    @ViewBuilder var body: some View {
        if surfStyle == .fable {
            FableGlass(cornerRadius: cornerRadius, isSelected: isSelected)
        } else {
            astraCard
        }
    }

    private var astraCard: some View {
        RoundedRectangle(cornerRadius: cornerRadius)
            .fill(AppTheme.Surface.card)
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

    @Environment(\.surfStyle) private var surfStyle

    // Fable draws this piece its own way; Astra's drawing below is unchanged. — Claude Fable 5.2
    @ViewBuilder var body: some View {
        if surfStyle == .fable {
            FableGlass(cornerRadius: cornerRadius, isSelected: isSelected)
        } else {
            astraCard
        }
    }

    private var astraCard: some View {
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
    @Environment(\.surfStyle) private var surfStyle

    // Fable draws this piece its own way; Astra's drawing below is unchanged. — Claude Fable 5.2
    @ViewBuilder var body: some View {
        if surfStyle == .fable {
            FableGlass(cornerRadius: cornerRadius, tint: color)
        } else {
            astraTint
        }
    }

    private var astraTint: some View {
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
