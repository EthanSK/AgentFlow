import SwiftUI

struct AppSidebar: View {
    @Binding var selectedView: ViewType
    @Environment(\.surfStyle) private var surfStyle

    /// Room the root view needs above the first row, in both looks, for the
    /// Agent Flow title and the Astra / Fable selector.
    private static let titleAndSelectorHeight: CGFloat = 82

    var body: some View {
        Group {
            if surfStyle == .fable {
                // Same pages, order, titles, icons and selection binding as
                // below. Only the chrome differs: one glass rail with a board
                // that glides to the chosen page. — Claude Fable 5.2
                FableNavigationRail(primary: ViewType.primaryItems, secondary: ViewType.secondaryItems,
                                    selection: $selectedView, title: \.title, icon: \.icon,
                                    tint: { $0.sidebarIconStyle.background })
                    .padding(.top, Self.titleAndSelectorHeight)
                    .padding(.bottom, 10)
            } else {
                sidebarContent
            }
        }
            .frame(width: 220)
            .frame(maxHeight: .infinity)
            .onAppear {
                ViewType.assertSidebarItemsCoverAllCases()
            }
    }

    private var sidebarContent: some View {
        VStack(spacing: 0) {
            sidebarSection(ViewType.primaryItems)
                .padding(.top, Self.titleAndSelectorHeight)
                .background {
                    // On either ride, white spray can cross the labels in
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

            Spacer(minLength: 16)

            sidebarSection(ViewType.secondaryItems)
                .padding(.bottom, 14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func sidebarSection(_ items: [ViewType]) -> some View {
        VStack(spacing: 6) {
            ForEach(items) { viewType in
                SidebarItemButton(
                    viewType: viewType,
                    isSelected: selectedView == viewType
                ) {
                    selectedView = viewType
                }
            }
        }
        .padding(.horizontal, 10)
    }
}

extension ViewType {
    static let primaryItems: [ViewType] = [
        .history,
        .dashboard,
        .modes,
        .transcribeAudio,
        .vocabulary,
        .models,
        .audio
    ]

    static let secondaryItems: [ViewType] = [
        .settings
    ]

    static func assertSidebarItemsCoverAllCases() {
        #if DEBUG
        let sidebarItems = primaryItems + secondaryItems
        assert(Set(sidebarItems) == Set(allCases) && sidebarItems.count == allCases.count)
        #endif
    }
}

extension ViewType {
    var title: LocalizedStringKey {
        switch self {
        case .transcribeAudio:
            return "Transcribe"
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

    private var onWater: Bool { viewType == .settings }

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
            .foregroundStyle(isSelected || onWater ? Color.white : Color.primary)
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
            } else if onWater {
                outline.fill(AppTheme.Surf.ink.opacity(hovering ? 0.88 : 0.68))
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
