import AppKit
import QuartzCore
import SwiftUI

// Both entries in the surf selector style “the whole UI”, including the
// title, controls, navigation and cards. — Claude Fable 5.2
//
// How it is used: nothing here forks a page. The app's shared pieces
// (AppCardBackground, AppScreenHeader, AppIconButton, AppSidebar and friends)
// read `@Environment(\.surfStyle)` and, when it is `.fable`, draw themselves
// with the views in this file. Pages, bindings, identifiers and shortcuts stay
// exactly where they are, so there is still one source for every screen.
//
// The look is “sea glass at sunset”: frosted panels with a thin foam-to-pink
// edge, a navigation rail where a sunset-coloured board slides to the page you
// pick, and a small swell that keeps running under every title. Everything
// that moves on its own is a Core Animation layer; state changes (hover,
// press, selection) ease between their two states. — Claude Fable 5.2

/// Fable's colours, sizes and timings in one place. — Claude Fable 5.2
enum FableTheme {
    static let ink = Color(red: 0.078, green: 0.106, blue: 0.271)
    static let foam = Color(red: 0.49, green: 0.94, blue: 0.89)
    static let coral = Color(red: 1.0, green: 0.36, blue: 0.54)
    static let amber = Color(red: 1.0, green: 0.76, blue: 0.29)
    /// The icon's sky and board: the colour of “where you are”.
    static let sunset = LinearGradient(colors: [coral, Color(red: 1.0, green: 0.54, blue: 0.36), amber],
                                       startPoint: .leading, endPoint: .trailing)
    static let glassTop = adaptive(light: 0xFFFFFF, dark: 0x1D3050)
    static let glassBottom = adaptive(light: 0xF1FAFC, dark: 0x15243F)
    /// Also the window's control tint in Fable. The dark value is kept deep
    /// enough that white lettering on a prominent button stays readable;
    /// `foam` is the bright accent.
    static let lagoon = adaptive(light: 0x086282, dark: 0x067983)
    // Borderless actions such as Refresh Microphones draw the tint itself
    // as text on dark glass. Use a lighter turquoise there. — GPT-6.3 Astra
    static let formAction = adaptive(light: 0x086282, dark: 0x76E6DF)
    static let title = adaptive(light: 0x141B45, dark: 0xF4FBFF)
    static let shadow = adaptive(light: 0x0A3B5C, dark: 0x000814)

    /// One spring for every Fable state change, so hover, press and selection
    /// feel like the same water. — Claude Fable 5.2
    static let settle = Animation.spring(response: 0.36, dampingFraction: 0.8)
    static let quick = Animation.easeOut(duration: 0.16)

    static func nsColour(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }

    private static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(cgColor: nsColour(hex)) ?? .labelColor
        })
    }
}

// MARK: - Sea glass

/// The panel behind every Fable card, row, sheet and button. Solid enough to
/// read over a breaking wave, with a lit top edge and a foam-to-coral rim.
/// A selected panel swaps its rim for the sunset and glows; the change eases
/// instead of snapping. — Claude Fable 5.2
struct FableGlass: View {
    var cornerRadius: CGFloat = 14
    var isSelected = false
    /// A wash of the card's own colour in its top corner (dashboard metrics).
    var tint: Color?
    /// Smaller pieces such as chips and icon buttons sit closer to the page.
    var raised = true
    /// The navigation rail is see-through enough for the breaking wave to
    /// show behind it; reading surfaces keep the default.
    var seeThrough = false

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        shape
            .fill(LinearGradient(colors: [FableTheme.glassTop.opacity(contrast == .increased || reduceTransparency ? 1 : (seeThrough ? 0.74 : 0.93)),
                                          FableTheme.glassBottom.opacity(contrast == .increased || reduceTransparency ? 1 : (seeThrough ? 0.58 : 0.9))],
                                 startPoint: .top, endPoint: .bottom))
            .overlay {
                if let tint {
                    shape.fill(RadialGradient(colors: [tint.opacity(0.22), .clear], center: .topLeading,
                                              startRadius: 0, endRadius: 190))
                }
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(colors: isSelected
                                   ? [FableTheme.coral, FableTheme.amber]
                                   : [FableTheme.foam.opacity(0.7), Color.white.opacity(0.14), FableTheme.coral.opacity(0.38)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: isSelected ? 1.8 : 1)
            }
            .shadow(color: isSelected ? FableTheme.coral.opacity(0.34) : FableTheme.shadow.opacity(raised ? 0.2 : 0.1),
                    radius: isSelected ? 9 : (raised ? 8 : 3), y: isSelected ? 0 : (raised ? 4 : 1))
            .animation(FableTheme.settle, value: isSelected)
    }
}

// MARK: - The running swell

/// A thin wave that keeps travelling under a title. Core Animation slides a
/// drawn line by exactly one wavelength, forever, with no work in the app.
/// With Reduce Motion it is the same line, standing still. — Claude Fable 5.2
struct FableSwell: NSViewRepresentable {
    var strong = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeNSView(context: Context) -> FableSwellView { FableSwellView() }
    func updateNSView(_ view: FableSwellView, context: Context) {
        view.configure(strong: strong, moving: !reduceMotion)
    }
}

@MainActor
final class FableSwellView: SurfMotionView {
    private let front = CAShapeLayer()
    private let back = CAShapeLayer()
    private var moving = false
    private var drawnSize = CGSize.zero
    private static let wavelength: CGFloat = 46

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        for line in [back, front] {
            line.fillColor = nil
            line.lineCap = .round
            line.anchorPoint = .zero
            layer?.addSublayer(line)
        }
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func configure(strong: Bool, moving: Bool) {
        front.strokeColor = FableTheme.nsColour(0x4FE3D6, strong ? 1 : 0.85)
        back.strokeColor = FableTheme.nsColour(0xFF6F91, strong ? 0.8 : 0.55)
        front.lineWidth = strong ? 2.6 : 2
        back.lineWidth = strong ? 2.2 : 1.6
        self.moving = moving
        if !moving { stopMotion() }
        needsLayout = true
    }

    override func layout() {
        super.layout()
        guard bounds.width > 0 else { return }
        if drawnSize != bounds.size {
            drawnSize = bounds.size
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            front.path = Self.wave(width: bounds.width, height: bounds.height, phase: 0)
            back.path = Self.wave(width: bounds.width, height: bounds.height, phase: .pi * 0.9)
            CATransaction.commit()
        }
        updateMotion()
    }

    override func stopMotion() {
        front.removeAllAnimations()
        back.removeAllAnimations()
    }

    override func updateMotion() {
        guard moving && isVisibleForMotion else {
            stopMotion()
            return
        }
        guard front.animation(forKey: "fable.swell") == nil else { return }
        for (line, seconds) in [(front, 2.6), (back, 4.1)] {
            let slide = CABasicAnimation(keyPath: "position.x")
            slide.fromValue = 0
            slide.toValue = -Self.wavelength
            slide.duration = seconds
            slide.repeatCount = .infinity
            slide.isRemovedOnCompletion = false
            line.add(slide, forKey: "fable.swell")
        }
    }

    /// One wavelength wider than the view, so the slide never shows an end.
    private static func wave(width: CGFloat, height: CGFloat, phase: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let middle = height / 2
        let reach = max(1, height / 2 - 1.5)
        var x: CGFloat = 0
        path.move(to: CGPoint(x: 0, y: middle + sin(phase) * reach))
        while x <= width + wavelength + 4 {
            path.addLine(to: CGPoint(x: x, y: middle + sin(phase + x / wavelength * 2 * .pi) * reach))
            x += 2
        }
        return path
    }
}

// MARK: - Title

/// The “Agent Flow title at top of app”. The shared host places this above
/// the Astra / Fable selector (it stays visible in the wave preview too), in
/// a slot at most 196 points wide and 36 tall. — Claude Fable 5.2
struct FableWordmark: View {
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "figure.surfing")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(FableTheme.ink)
                .frame(width: 24, height: 24)
                .background(FableTheme.sunset, in: Circle())
                .overlay(Circle().strokeBorder(Color.white.opacity(0.45), lineWidth: 0.75))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: "Agent Flow")
                    .font(.system(size: 17, weight: .heavy, design: .rounded))
                    .kerning(0.2)
                    .foregroundStyle(FableTheme.title)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                FableSwell(strong: true)
                    .frame(width: 92, height: 6)
            }
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: 196, alignment: .leading)
        .frame(height: 36)
        .background {
            // Keeps the title readable when spray crosses the title bar.
            Capsule(style: .continuous)
                .fill(FableTheme.glassTop.opacity(0.62))
                .padding(.vertical, 2)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "Agent Flow"))
        .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Navigation rail

/// Sizes shared by the rail's rows and the board that slides behind them.
/// Both read the same numbers, so the board always lands exactly on a row.
/// — Claude Fable 5.2
enum FableRail {
    static let rowHeight: CGFloat = 40
    static let rowGap: CGFloat = 5
    static let inset: CGFloat = 8
    static let width: CGFloat = 200

    /// Where the row at `index` sits inside the rail. Rows in the bottom group
    /// are counted up from the rail's bottom edge.
    static func rowFrame(index: Int, fromBottom: Bool, count: Int, railHeight: CGFloat) -> CGRect {
        let step = rowHeight + rowGap
        let y = fromBottom
            ? railHeight - inset - rowHeight - CGFloat(count - 1 - index) * step
            : inset + CGFloat(index) * step
        return CGRect(x: inset, y: y, width: width - inset * 2, height: rowHeight)
    }
}

/// Fable's navigation: one glass rail, and a sunset-coloured surfboard that
/// glides to the page you choose. `Item` is the app's own page type; titles,
/// icons and the selection binding all come from the caller, so this adds no
/// second list of pages. — Claude Fable 5.2
struct FableNavigationRail<Item: Hashable & Identifiable>: View {
    let primary: [Item]
    let secondary: [Item]
    @Binding var selection: Item
    let title: (Item) -> LocalizedStringKey
    let icon: (Item) -> String
    let tint: (Item) -> Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                FableGlass(cornerRadius: 20, seeThrough: true)
                FableBoard(frame: boardFrame(railHeight: proxy.size.height), animated: !reduceMotion)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                VStack(spacing: FableRail.rowGap) {
                    ForEach(primary) { row($0) }
                    Spacer(minLength: 12)
                    ForEach(secondary) { row($0) }
                }
                .padding(FableRail.inset)
            }
        }
        .frame(width: FableRail.width)
    }

    private func row(_ item: Item) -> some View {
        FableRailRow(title: title(item), icon: icon(item), tint: tint(item), isSelected: selection == item) {
            selection = item
        }
    }

    private func boardFrame(railHeight: CGFloat) -> CGRect {
        if let index = primary.firstIndex(of: selection) {
            return FableRail.rowFrame(index: index, fromBottom: false, count: primary.count, railHeight: railHeight)
        }
        let index = secondary.firstIndex(of: selection) ?? 0
        return FableRail.rowFrame(index: index, fromBottom: true, count: secondary.count, railHeight: railHeight)
    }
}

private struct FableRailRow: View {
    let title: LocalizedStringKey
    let icon: String
    let tint: Color
    let isSelected: Bool
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isSelected ? FableTheme.ink : Color.white)
                    .frame(width: 26, height: 26)
                    .background(isSelected ? AnyShapeStyle(Color.white.opacity(0.92)) : AnyShapeStyle(tint.gradient),
                                in: Circle())
                    .scaleEffect(hovering && !isSelected && !reduceMotion ? 1.1 : 1)

                Text(title)
                    .font(.system(size: 13.5, weight: isSelected ? .bold : .medium, design: .rounded))
                    .foregroundStyle(isSelected ? FableTheme.ink : Color.primary)
                    .lineLimit(1)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(height: FableRail.rowHeight)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(Color.primary.opacity(hovering && !isSelected ? 0.08 : 0))
            }
            .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
        .buttonStyle(SurfActionStyle())
        .help(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .onHover { hovering = $0 }
        .animation(FableTheme.settle, value: isSelected)
        .animation(FableTheme.quick, value: hovering)
    }
}

/// The surfboard behind the selected row. A Core Animation spring carries it
/// from the row it is on (wherever it is mid-flight) to the new one, and it
/// stretches a little along the way, like a board picking up speed.
/// — Claude Fable 5.2
struct FableBoard: NSViewRepresentable {
    let frame: CGRect
    let animated: Bool

    func makeNSView(context: Context) -> FableBoardView { FableBoardView() }
    func updateNSView(_ view: FableBoardView, context: Context) { view.move(to: frame, animated: animated) }
}

@MainActor
final class FableBoardView: NSView {
    private let board = CAGradientLayer()
    private let stripe = CALayer()
    private var target = CGRect.null

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        board.colors = [FableTheme.nsColour(0xFF5C8A), FableTheme.nsColour(0xFF8A5C), FableTheme.nsColour(0xFFC24A)]
        board.startPoint = CGPoint(x: 0, y: 0.5)
        board.endPoint = CGPoint(x: 1, y: 0.5)
        board.cornerCurve = .continuous
        board.shadowColor = FableTheme.nsColour(0xFF5C8A)
        board.shadowOpacity = 0.5
        board.shadowRadius = 9
        board.shadowOffset = CGSize(width: 0, height: 2)
        board.opacity = 0
        // The pink stringer down the middle of the icon's board.
        stripe.backgroundColor = FableTheme.nsColour(0xFFFFFF, 0.38)
        stripe.cornerRadius = 1
        board.addSublayer(stripe)
        layer?.addSublayer(board)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func move(to frame: CGRect, animated: Bool) {
        // Reduce Motion can change while the board is still gliding, without
        // changing the selected row. Retire the spring immediately. — GPT-6.3 Astra
        if !animated { board.removeAllAnimations() }
        guard frame != target, !frame.isEmpty else { return }
        let first = target.isNull
        let from = board.presentation()?.position ?? board.position
        target = frame
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        board.bounds = CGRect(origin: .zero, size: frame.size)
        board.position = CGPoint(x: frame.midX, y: frame.midY)
        board.cornerRadius = 13
        board.shadowPath = CGPath(roundedRect: board.bounds, cornerWidth: 13, cornerHeight: 13, transform: nil)
        stripe.frame = CGRect(x: 42, y: frame.height - 5, width: max(0, frame.width - 60), height: 2)
        board.opacity = 1
        CATransaction.commit()

        guard animated else { return }
        if first {
            let appear = CABasicAnimation(keyPath: "opacity")
            appear.fromValue = 0
            appear.toValue = 1
            appear.duration = 0.3
            board.add(appear, forKey: "fable.appear")
            return
        }
        let glide = CASpringAnimation(keyPath: "position")
        glide.fromValue = NSValue(point: from)
        glide.toValue = NSValue(point: board.position)
        glide.mass = 1
        glide.stiffness = 240
        glide.damping = 21
        glide.initialVelocity = 0
        glide.duration = glide.settlingDuration
        board.add(glide, forKey: "fable.glide")

        let distance = abs(board.position.y - from.y)
        let stretch = CAKeyframeAnimation(keyPath: "transform.scale.y")
        let currentScale = board.presentation()?.transform.m22 ?? 1
        stretch.values = [currentScale, 1 + min(0.3, distance / 460), 0.94, 1]
        stretch.keyTimes = [0, 0.3, 0.75, 1]
        stretch.duration = 0.42
        stretch.timingFunction = CAMediaTimingFunction(name: .easeOut)
        board.add(stretch, forKey: "fable.stretch")
    }
}

// MARK: - Buttons

/// The round glass button used for close, settings and other icon actions.
/// It lifts on hover and its glyph turns the lagoon colour. — Claude Fable 5.2
struct FableIconButtonFace: View {
    let systemName: String
    let size: CGFloat
    let iconSize: CGFloat
    let cornerRadius: CGFloat
    let isDisabled: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: iconSize, weight: .semibold))
            .foregroundStyle(isDisabled ? AnyShapeStyle(Color.secondary.opacity(0.45))
                             : (hovering ? AnyShapeStyle(AppTheme.Surf.lagoon) : AnyShapeStyle(Color.primary.opacity(0.74))))
            .frame(width: size, height: size)
            .background(FableGlass(cornerRadius: cornerRadius, isSelected: false, raised: hovering && !isDisabled))
            .scaleEffect(hovering && !isDisabled && !reduceMotion ? 1.06 : 1)
            .onHover { hovering = $0 }
            .animation(FableTheme.settle, value: hovering)
    }
}

// MARK: - Headers and backdrops

/// The page title in Fable: rounded and heavy. The swell runs in the rule
/// beneath the header. Height and padding match the shared header exactly, so switching looks
/// never moves the page below. — Claude Fable 5.2
struct FableScreenTitle: View {
    let title: LocalizedStringKey
    @State private var arrived = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Text(title)
            .font(.system(size: 28, weight: .heavy, design: .rounded))
            .foregroundStyle(FableTheme.title)
            .lineLimit(1)
        // Each page's title rides in on arrival instead of appearing.
        .opacity(arrived ? 1 : 0)
        .offset(x: arrived || reduceMotion ? 0 : -14)
        .onAppear { withAnimation(reduceMotion ? nil : FableTheme.settle) { arrived = true } }
    }
}

/// The line that closes a Fable header: a quiet full-width swell.
struct FableHeaderRule: View {
    var height: CGFloat = 8

    var body: some View {
        FableSwell()
            .frame(height: height)
            .opacity(0.7)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Behind sheets, popovers and side panels: still water at dusk. Small
/// reading areas get the palette without a second moving ocean. — Claude Fable 5.2
struct FableBackdrop: View {
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack(alignment: .bottom) {
            LinearGradient(colors: [FableTheme.glassTop, FableTheme.glassBottom], startPoint: .top, endPoint: .bottom)
            if contrast != .increased && !reduceTransparency {
                RadialGradient(colors: [FableTheme.coral.opacity(0.16), .clear], center: .topTrailing,
                               startRadius: 0, endRadius: 320)
                RadialGradient(colors: [FableTheme.foam.opacity(0.18), .clear], center: .bottomLeading,
                               startRadius: 0, endRadius: 360)
                FableWave()
                    .fill(LinearGradient(colors: [FableTheme.foam.opacity(0.3), FableTheme.lagoon.opacity(0.12)],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(height: 30)
            }
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Fable's replacement for the shared wash strip: two overlapping swells,
/// foam over coral, that fit any strip height. — Claude Fable 5.2
struct FableWash: View {
    var body: some View {
        ZStack {
            FableWave(phase: 0.9)
                .fill(LinearGradient(colors: [FableTheme.coral.opacity(0.75), FableTheme.amber.opacity(0.75)],
                                     startPoint: .leading, endPoint: .trailing))
            FableWave()
                .fill(LinearGradient(colors: [FableTheme.foam, FableTheme.lagoon.opacity(0.85)],
                                     startPoint: .leading, endPoint: .trailing))
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A filled sine swell, closed along the bottom. — Claude Fable 5.2
struct FableWave: Shape {
    var phase: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard rect.width.isFinite, rect.width > 0 else { return path }
        let waves = max(1, (rect.width / 150).rounded())
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        var x = rect.minX
        while x <= rect.maxX + 3 {
            let turn = (x - rect.minX) / rect.width * waves * 2 * .pi + phase * .pi
            path.addLine(to: CGPoint(x: x, y: rect.minY + rect.height * (0.42 + 0.3 * sin(turn))))
            x += 3
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

// MARK: - Whole-window settings

/// Stable chrome across both looks. Keep the same view tree and keyboard
/// focus when the user chooses another theme. — Claude Fable 5.2; GPT-6.3 Astra
struct FableRootChrome: ViewModifier {
    @Environment(\.surfStyle) private var surfStyle

    func body(content: Content) -> some View {
        content
            .fontDesign(surfStyle == .fable ? .rounded : nil)
            .tint(surfStyle == .fable ? FableTheme.lagoon : AppTheme.Accent.primary)
    }
}
