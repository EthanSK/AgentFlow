import SwiftUI

struct AppSidebar: View {
    @ObservedObject var navigation: PageNavigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var previewSurf: () -> Void = {}
    static let headerHeight: CGFloat = 60

    var body: some View {
        sidebarContent
            .frame(width: 220)
            .background { PageMouseInput(navigation: navigation) }
            .frame(maxHeight: .infinity)
            .onAppear {
                ViewType.assertSidebarItemsCoverAllCases()
            }
    }

    private var sidebarContent: some View {
        VStack(spacing: 0) {
            pageControls
                .padding(.top, Self.headerHeight)
            sidebarSection(ViewType.sidebarItems)
                .background {
                    // White spray can cross the labels in
                    // dark mode. Fade away before the open water. — GPT-6.3 Astra
                    LinearGradient(stops: [
                        .init(color: AppTheme.Surface.window.opacity(0.86), location: 0),
                        .init(color: AppTheme.Surface.window.opacity(0.79), location: 0.56),
                        .init(color: .clear, location: 1)
                    ], startPoint: .leading, endPoint: .trailing)
                    .mask(LinearGradient(stops: [
                        .init(color: .white.opacity(0.25), location: 0),
                        .init(color: .white, location: 0.59),
                        .init(color: .white, location: 0.92),
                        .init(color: .clear, location: 1)
                    ], startPoint: .top, endPoint: .bottom))
                    .padding(.bottom, -49)
                    .allowsHitTesting(false)
                }

            // Ethan’s double-click shortcut belongs only to the empty water below
            // Settings. Let the rows, title and page keep their own gestures. — GPT-6.3 Astra
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture(count: 2, perform: previewSurf)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // SwiftUI scopes these shortcuts to the window. The parent disables this
    // row alongside the page during surf preview, including its key equivalents.
    private var pageControls: some View {
        HStack(spacing: 0) {
            Button {
                navigation.goBack()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.backward")
                    Text("Back")
                }
                .frame(maxWidth: .infinity, minHeight: 28)
                .contentShape(Rectangle())
            }
            .help("Go back (⌘[)")
            .accessibilityIdentifier("pages.back")
            .keyboardShortcut("[", modifiers: .command)
            .disabled(navigation.backDestination == nil)

            Divider().frame(height: 14)

            Button {
                navigation.goForward()
            } label: {
                HStack(spacing: 6) {
                    Text("Forward")
                    Image(systemName: "chevron.forward")
                }
                .frame(maxWidth: .infinity, minHeight: 28)
                .contentShape(Rectangle())
            }
            .help("Go forward (⌘])")
            .accessibilityIdentifier("pages.forward")
            .keyboardShortcut("]", modifiers: .command)
            .disabled(navigation.forwardDestination == nil)
        }
        .font(.system(size: 12, weight: .semibold))
        .buttonStyle(SurfActionStyle())
        .background(.primary.opacity(0.075), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(.primary.opacity(0.10))
                .allowsHitTesting(false)
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.18), value: navigation.current)
        .padding(.horizontal, 10)
        .padding(.bottom, 10)
    }

    private func sidebarSection(_ items: [ViewType]) -> some View {
        VStack(spacing: 6) {
            ForEach(items) { viewType in
                SidebarItemButton(
                    viewType: viewType,
                    isSelected: navigation.current == viewType
                ) {
                    navigation.visit(viewType)
                }
            }
        }
        .padding(.horizontal, 10)
    }
}

// Auxiliary mouse clicks arrive as AppKit events, independently of Command-[
// and Command-]. Listen only in this app, for this window, while pages are
// interactive. No global input monitor or change to the recorder. — GPT-6.3 Astra
private struct PageMouseInput: NSViewRepresentable {
    let navigation: PageNavigation
    @Environment(\.isEnabled) private var isEnabled

    final class Receiver: NSView {
        weak var navigation: PageNavigation?
        var monitor: Any?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func route(_ event: NSEvent) -> NSEvent? {
            guard let window, window === event.window, window.isKeyWindow,
                  window.attachedSheet == nil, NSApp.modalWindow == nil,
                  !isHiddenOrHasHiddenAncestor, let navigation,
                  event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty,
                  navigation.handleMouseButton(event.buttonNumber) else { return event }
            return nil
        }
    }

    func makeNSView(context: Context) -> Receiver {
        let view = Receiver()
        view.monitor = NSEvent.addLocalMonitorForEvents(matching: .otherMouseDown) { [weak view] event in
            guard let view else { return event }
            return view.route(event)
        }
        return view
    }

    func updateNSView(_ view: Receiver, context: Context) {
        view.navigation = isEnabled ? navigation : nil
    }

    static func dismantleNSView(_ view: Receiver, coordinator: ()) {
        if let monitor = view.monitor { NSEvent.removeMonitor(monitor) }
        view.monitor = nil
    }
}

extension ViewType {
    static let sidebarItems: [ViewType] = [
        .history,
        .vocabulary,
        .models,
        .audio,
        .dashboard,
        .extensions,
        .transcribeAudio,
        .modes,
        .settings
    ]

    static func assertSidebarItemsCoverAllCases() {
        #if DEBUG
        assert(Set(sidebarItems) == Set(allCases) && sidebarItems.count == allCases.count)
        #endif
    }
}

extension ViewType {
    var title: LocalizedStringKey {
        switch self {
        case .extensions:
            // Keep the existing Extensions navigation ID and the user's sidebar order. — GPT-6.3 Astra
            return "Sound Effects"
        case .transcribeAudio:
            return "Transcribe"
        case .audio:
            // Keep “Audio” as the navigation ID for existing callers.
            return "Audio Settings"
        default:
            return LocalizedStringKey(rawValue)
        }
    }

    var icon: String {
        switch self {
        case .dashboard: return "gauge.medium"
        case .transcribeAudio: return "waveform.path"
        case .history: return "doc.text.fill"
        case .models: return "cpu"
        case .modes: return "sparkles.square.fill.on.square"
        case .audio: return "mic.fill"
        case .vocabulary: return "text.book.closed.fill"
        case .extensions: return "speaker.wave.2.fill"
        case .settings: return "gearshape.fill"
        }
    }
}

private extension ViewType {
    var sidebarIconStyle: SidebarIconStyle {
        switch self {
        case .dashboard:
            return .init(background: AppTheme.Sidebar.dashboard)
        case .modes:
            return .init(background: AppTheme.Sidebar.modes)
        case .models:
            return .init(background: AppTheme.Sidebar.models)
        case .audio:
            return .init(background: AppTheme.Surf.ocean)
        case .vocabulary:
            return .init(background: AppTheme.Sidebar.dictionary)
        case .history:
            return .init(background: AppTheme.Sidebar.audio)
        case .transcribeAudio:
            return .init(background: AppTheme.Sidebar.transcribeAudio)
        case .extensions:
            return .init(background: AppTheme.Sidebar.extensions)
        case .settings:
            return .init(background: AppTheme.Sidebar.fallback)
        }
    }
}

private struct SidebarIconStyle {
    let background: Color
    var foreground: Color = .white
}

private struct SidebarItemButton: View {
    let viewType: ViewType
    let isSelected: Bool
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                SidebarIconTile(
                    systemName: viewType.icon,
                    style: viewType.sidebarIconStyle
                )

                Text(viewType.title)
                    .font(.system(size: 13.5, weight: isSelected ? .semibold : .medium))
                    .lineLimit(1)

                Spacer(minLength: 0)

                Image(systemName: "water.waves")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppTheme.Surf.foam)
                    .offset(x: isSelected || reduceMotion ? 0 : -7)
                    .opacity(isSelected ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .padding(.leading, 8)
            .padding(.trailing, 10)
            .frame(height: 38)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(rowBackground)
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(SurfActionStyle())
        .help(viewType.title)
        .accessibilityLabel(viewType.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .onHover { hovering = $0 }
        .animation(reduceMotion ? nil : .smooth(duration: 0.17), value: hovering)
        .animation(reduceMotion ? nil : .smooth(duration: 0.24), value: isSelected)
    }

    private var rowBackground: some View {
        let outline = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return ZStack(alignment: .bottom) {
            if isSelected {
                outline.fill(AppTheme.Surf.horizon)
                SurfWash().frame(height: 11).opacity(0.44)
                outline.strokeBorder(AppTheme.Surf.foam.opacity(0.55), lineWidth: 1)
            } else if hovering {
                outline.fill(AppTheme.Selection.fill)
            }
        }
        .clipShape(outline)
        .allowsHitTesting(false)
    }
}

private struct SidebarIconTile: View {
    let systemName: String
    let style: SidebarIconStyle

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(style.background)
                .overlay(alignment: .top) {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.white.opacity(0.18))
                        .frame(height: 11)
                        .blendMode(.screen)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.24), lineWidth: 0.5)
                }
                .shadow(color: Color.black.opacity(0.18), radius: 1.2, y: 1)

            Image(systemName: systemName)
                .font(.system(size: 14.5, weight: .semibold))
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(style.foreground)
                .shadow(color: Color.black.opacity(0.16), radius: 0.5, y: 0.5)
        }
        .frame(width: 24, height: 24)
    }
}
