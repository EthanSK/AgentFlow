import SwiftUI

enum AppTheme {
    /// Light and dark materials follow the pink sky, sea glass, indigo rider and
    /// golden board in the Agent Flow icon. Semantic alerts keep macOS colours. — GPT-6.3 Astra
    enum Surf {
        static let foam = Color(red: 0.37, green: 0.91, blue: 0.85)
        static let ocean = Color(red: 0.03, green: 0.43, blue: 0.60)
        static let ink = Color(red: 0.08, green: 0.10, blue: 0.25)
        static let lagoon = adaptive(light: 0x006A80, dark: 0x66E1D9)
        static let sand = adaptive(light: 0xFFF3E8, dark: 0x282036)
        static let mist = adaptive(light: 0xDDF5F6, dark: 0x10374A)
        static let horizon = LinearGradient(colors: [ink, ocean], startPoint: .leading, endPoint: .trailing)
        static let recorder = LinearGradient(
            colors: [ink, Color(red: 0.025, green: 0.095, blue: 0.16)],
            startPoint: .topLeading, endPoint: .bottomTrailing
        )
    }

    enum Accent {
        static let primary = adaptive(light: 0x0A699D, dark: 0x65C6E7)
        static let fillSubtle = primary.opacity(0.10)
        static let fill = primary.opacity(0.14)
        static let fillStrong = primary.opacity(0.28)
        static let border = primary.opacity(0.40)
        static let disabled = primary.opacity(0.50)
        static let foreground = primary.opacity(0.65)
        static let strong = primary.opacity(0.80)
        static let shadow = primary.opacity(0.20)
    }

    enum Surface {
        static let paper = adaptive(light: 0xFFFFFF, dark: 0x0C1226)
        static let card = paper.opacity(0.95)
        static let cardFill = SurfCardFill()
        static let materialCard = card
        static let subtle = Color.primary.opacity(0.06)
        static let controlActive = Color.secondary.opacity(0.14)
        static let control = Color(nsColor: .controlBackgroundColor)
        static let window = adaptive(light: 0xF2F8FA, dark: 0x111D30)
        static let clear = Color.clear
    }

    enum Border {
        static let subtle = Surf.lagoon.opacity(0.17)
        static let card = Surf.lagoon.opacity(0.22)
        static let control = Color(nsColor: .separatorColor)
        static let tint = Color.primary.opacity(0.12)
        static let sidePanelOuter = Color.white.opacity(0.12)
    }

    enum Selection {
        static let fill = Surf.lagoon.opacity(0.13)
        static let border = Surf.lagoon.opacity(0.70)
        static let foreground = Color.primary.opacity(0.78)
    }

    enum Status {
        static let success = Color(nsColor: .alternateSelectedControlTextColor).opacity(0.85)
        static let positive = Color(nsColor: .systemGreen)
        static let info = Color(nsColor: .alternateSelectedControlTextColor).opacity(0.75)
        static let infoStrong = Color(nsColor: .systemBlue)
        static let warning = Color(nsColor: .alternateSelectedControlTextColor).opacity(0.85)
        static let warningStrong = Color(nsColor: .systemOrange)
        static let error = Color(nsColor: .systemRed)
    }

    enum Data {
        static let transcript = Color.indigo
        static let audio = Color.teal
        static let enhancement = Color.mint
        static let purple = Color(nsColor: .systemPurple)
        static let yellow = Color(nsColor: .systemYellow)
        static let orange = Color(nsColor: .systemOrange)
    }

    enum Sidebar {
        static let dashboard = adaptive(light: 0xB54D22, dark: 0xED7748)
        static let modes = Color(nsColor: .systemIndigo)
        static let models = adaptive(light: 0x007071, dark: 0x1B9E9C)
        static let audio = adaptive(light: 0xC12F5E, dark: 0xDC466C)
        static let dictionary = adaptive(light: 0x145FA5, dark: 0x3C8CD8)
        static let transcribeAudio = adaptive(light: 0xB43B31, dark: 0xD7574E)
        static let extensions = adaptive(light: 0x8F5A12, dark: 0xB87A23)
        static let fallback = Color(nsColor: .systemGray)
        static let success = Color(nsColor: .systemGreen)
    }

    enum Waveform {
        static let hoverBubble = Color.primary.opacity(0.74)
        static let hoverMarker = Color.primary.opacity(0.68)
        static let playedLower = Color.primary
        static let playedUpper = Color.primary.opacity(0.80)
        static let unplayedLower = Color.primary.opacity(0.30)
        static let unplayedUpper = Color.primary.opacity(0.20)
    }

    enum Text {
        static let primary = Color(nsColor: .labelColor)
        static let secondary = Color(nsColor: .secondaryLabelColor)
        static let muted = secondary
        static let disabled = Color(nsColor: .disabledControlTextColor)
        static let onAccent = Color(nsColor: .alternateSelectedControlTextColor)
    }

    enum NativeText {
        static let primary = NSColor.labelColor
    }

    enum Action {
        static let primaryFill = Surf.ocean
        static let primaryFillStyle = primaryFill
        static let primaryForeground = Color.white
        static let secondaryForeground = Text.primary
        static let disabledFill = Surface.controlActive
        static let disabledForeground = Text.disabled
    }

    enum Radius {
        static let control: CGFloat = 14
        static let card: CGFloat = 12
        static let pill: CGFloat = 22
    }

    private static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let rgb = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(rgb >> 16) / 255,
                           green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
    }
}

extension View {
    /// Keep standalone captions legible against the moving sun and spray.
    /// The rest of the surf stays unobscured. — GPT-6.3 Astra
    func surfCaption(compact: Bool = false) -> some View {
        padding(.horizontal, compact ? 12 : 20)
            .padding(.vertical, compact ? 6 : 16)
            .background(AppTheme.Surface.cardFill, in: RoundedRectangle(
                cornerRadius: compact ? 10 : 18, style: .continuous))
    }
}

// Pearl in daylight, midnight ink after dark. Put the colour at the edges
// so the entire column of transcript text has even contrast. — GPT-6.3 Astra
struct SurfCardFill: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> some ShapeStyle {
        if environment.accessibilityReduceTransparency || environment.colorSchemeContrast == .increased {
            return AnyShapeStyle(AppTheme.Surface.paper)
        }
        let night = environment.colorScheme == .dark
        return AnyShapeStyle(LinearGradient(stops: [
            .init(color: night ? Color(red: 0.055, green: 0.125, blue: 0.205).opacity(0.96)
                               : Color(red: 0.93, green: 1, blue: 1).opacity(0.95), location: 0),
            .init(color: AppTheme.Surface.card, location: 0.46),
            .init(color: night ? Color(red: 0.09, green: 0.067, blue: 0.18).opacity(0.94)
                               : Color(red: 1, green: 0.965, blue: 0.97).opacity(0.95), location: 1)
        ], startPoint: .topLeading, endPoint: .bottomTrailing))
    }
}
