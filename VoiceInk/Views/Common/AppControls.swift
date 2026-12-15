import SwiftUI
import Foundation

struct AppIconButton: View {
    let systemName: String
    let help: LocalizedStringResource
    var size: CGFloat = 40
    var iconSize: CGFloat = 18
    var cornerRadius: CGFloat = AppTheme.Radius.pill
    var isDisabled = false
    let action: () -> Void

    init(
        systemName: String,
        help: LocalizedStringResource,
        size: CGFloat = 40,
        iconSize: CGFloat = 18,
        cornerRadius: CGFloat = AppTheme.Radius.pill,
        isDisabled: Bool = false,
        action: @escaping () -> Void
    ) {
        self.systemName = systemName
        self.help = help
        self.size = size
        self.iconSize = iconSize
        self.cornerRadius = cornerRadius
        self.isDisabled = isDisabled
        self.action = action
    }

    @Environment(\.surfStyle) private var surfStyle

    var body: some View {
        Group {
            if surfStyle == .fable {
                // Same action, help and label; Fable adds a glass face that
                // lifts on hover and dips when pressed. — Claude Fable 5.2
                Button(action: action) {
                    FableIconButtonFace(systemName: systemName, size: size, iconSize: iconSize,
                                        cornerRadius: cornerRadius, isDisabled: isDisabled)
                }
                .buttonStyle(SurfActionStyle())
            } else {
                Button(action: action) {
                    Image(systemName: systemName)
                        .font(.system(size: iconSize, weight: .medium))
                        .foregroundColor(isDisabled ? .secondary.opacity(0.45) : .primary.opacity(0.7))
                        .frame(width: size, height: size)
                        .background(
                            AppCardBackground(isSelected: false, cornerRadius: cornerRadius)
                        )
                }
                .buttonStyle(SurfActionStyle())
            }
        }
        .disabled(isDisabled)
        .help(help)
        .accessibilityLabel(help)
    }
}

struct AppPanelHeader: View {
    let title: LocalizedStringKey
    let onClose: () -> Void
    @Environment(\.surfStyle) private var surfStyle

    var body: some View {
        HStack(spacing: 12) {
            Text(title)
                .font(surfStyle == .fable ? .system(size: 15, weight: .heavy, design: .rounded) : .headline)
                .fontWeight(surfStyle == .fable ? .heavy : .semibold)
                .foregroundColor(.primary)

            Spacer()

            AppIconButton(
                systemName: "xmark",
                help: "Close",
                size: 28,
                iconSize: 14,
                cornerRadius: AppTheme.Radius.control,
                action: onClose
            )
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) {
            if surfStyle == .fable {
                FableHeaderRule(height: 7)
            } else {
                SurfWash().frame(height: 9).opacity(0.58)
            }
        }
        .zIndex(1)
    }
}

struct AppScreenHeader<Trailing: View>: View {
    let title: LocalizedStringKey
    var infoMessage: LocalizedStringKey?
    var infoURL: String?
    @ViewBuilder let trailing: () -> Trailing
    @Environment(\.surfStyle) private var surfStyle

    var body: some View {
        HStack {
            HStack(spacing: 8) {
                if surfStyle == .fable {
                    // Same title, same 40-point slot; Fable's lettering rides
                    // in and carries its own small swell. — Claude Fable 5.2
                    FableScreenTitle(title: title)
                } else {
                    Text(title)
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .foregroundColor(.primary)
                }

                if let infoMessage {
                    if let infoURL {
                        InfoTip(infoMessage, learnMoreURL: infoURL)
                    } else {
                        InfoTip(infoMessage)
                    }
                }
            }

            Spacer()

            trailing()
        }
        .frame(height: 40)
        .padding(.horizontal, 24)
        .padding(.top, 20)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .bottom) {
            if surfStyle == .fable {
                FableHeaderRule().padding(.horizontal, 24)
            } else {
                SurfWash().frame(height: 11).opacity(0.42)
            }
        }
    }
}

extension AppScreenHeader where Trailing == EmptyView {
    init(title: LocalizedStringKey, infoMessage: LocalizedStringKey? = nil, infoURL: String? = nil) {
        self.title = title
        self.infoMessage = infoMessage
        self.infoURL = infoURL
        self.trailing = { EmptyView() }
    }
}

/// Settings and Audio share the same full-window surf scene. A transparent
/// safe-area inset lets scrolling labels cross the title, so give the form
/// its own viewport below the header. — GPT-6.3 Astra
struct AppSettingsForm<Rows: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let rows: () -> Rows
    @Environment(\.surfStyle) private var surfStyle

    var body: some View {
        VStack(spacing: 0) {
            AppScreenHeader(title: title)
            Form { rows() }
                .formStyle(.grouped)
                .tint(surfStyle == .fable ? FableTheme.formAction : AppTheme.Accent.primary)
                .scrollContentBackground(.hidden)
                .clipped()
                .padding(.vertical, surfStyle == .fable ? 5 : 0)
                .background {
                    if surfStyle == .fable {
                        // Long forms sit on one sheet of sea glass, so every
                        // label stays readable while the surf runs behind.
                        // — Claude Fable 5.2
                        FableGlass(cornerRadius: 20)
                            .padding(.horizontal, 12)
                    }
                }
                .padding(.top, surfStyle == .fable ? 6 : 0)
                .padding(.bottom, surfStyle == .fable ? 12 : 0)
        }
    }
}
