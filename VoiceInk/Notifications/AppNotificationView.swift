import SwiftUI
import AppKit

struct AppNotificationView: View {
    let title: String
    let type: NotificationType
    let duration: TimeInterval
    let onClose: () -> Void
    let onTap: (() -> Void)?
    var actionButton: (label: String, action: () -> Void)? = nil
    var secondaryActionButton: (label: String, action: () -> Void)? = nil
    var copyText: String? = nil
    var dismissesAutomatically = true
    
    @ObservedObject var countdown: NotificationCountdown

    init(title: String, type: NotificationType, duration: TimeInterval,
         onClose: @escaping () -> Void, onTap: (() -> Void)?,
         actionButton: (label: String, action: () -> Void)? = nil,
         secondaryActionButton: (label: String, action: () -> Void)? = nil,
         copyText: String? = nil, dismissesAutomatically: Bool = true,
         countdown: NotificationCountdown? = nil) {
        self.title = title
        self.type = type
        self.duration = duration
        self.onClose = onClose
        self.onTap = onTap
        self.actionButton = actionButton
        self.secondaryActionButton = secondaryActionButton
        self.copyText = copyText
        self.dismissesAutomatically = dismissesAutomatically
        self.countdown = countdown ?? NotificationCountdown(duration: duration)
    }

    enum NotificationType {
        case error
        case warning
        case info
        case success

        var iconName: String {
            switch self {
            case .error: return "xmark.octagon.fill"
            case .warning: return "exclamationmark.triangle.fill"
            case .info: return "info.circle.fill"
            case .success: return "checkmark.circle.fill"
            }
        }

        var iconColor: Color {
            switch self {
            case .error: return AppTheme.Status.error
            case .warning: return AppTheme.Status.warning
            case .info: return AppTheme.Status.info
            case .success: return AppTheme.Status.success
            }
        }
    }

    var body: some View {
        ZStack {
            HStack(alignment: .center, spacing: 12) {
                // Type icon
                Image(systemName: type.iconName)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(type.iconColor)
                    .frame(width: 20, height: 20)

                // Floating errors must show the diagnostic on multiple lines rather
                // than clip it while its countdown runs. Found and fixed by GPT-6.1 Sol.
                Text(title)
                    .font(.system(size: 12))
                    .fontWeight(.medium)
                    .foregroundColor(.white)
                    .lineLimit(type == .error ? nil : 2)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
                    // Delivery errors often contain the exact failed route. Keep the
                    // transient HUD useful as evidence: double-click/drag selection
                    // and the context-menu copy action work without activating the
                    // target app that VoiceInk++ deliberately left in the background.
                    .textSelection(.enabled)
                    .contextMenu {
                        Button(String(localized: "Copy")) {
                            // Match the visible Copy button: delivery recovery
                            // copies the message; ordinary errors copy diagnostics.
                            NotificationManager.makeCopyAction(title: title, copyText: copyText).action()
                        }
                    }
                
                Spacer()

                if let secondaryActionButton {
                    // Copy preserves both the diagnostic and the recovery action;
                    // only Try again or Close consumes this failure notification.
                    Button(secondaryActionButton.label, action: secondaryActionButton.action)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.white.opacity(0.8))
                        .buttonStyle(PlainButtonStyle())
                }

                if let actionButton {
                    Button(action: {
                        actionButton.action()
                        onClose()
                    }) {
                        Text(actionButton.label)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.white.opacity(0.14))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(PlainButtonStyle())
                }

                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.white.opacity(0.6))
                }
                .buttonStyle(PlainButtonStyle())
                .frame(width: 16, height: 16)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .frame(minWidth: 220, maxWidth: 750, minHeight: 44)
        .background(
            RoundedRectangle(cornerRadius: AppTheme.Radius.card, style: .continuous)
                .fill(.clear)
                .background(
                    ZStack {
                        // Base dark background
                        Color.black.opacity(0.9)
                        
                        // Subtle gradient overlay
                        LinearGradient(
                            colors: [
                                Color.black.opacity(0.95),
                                Color(red: 0.15, green: 0.15, blue: 0.15).opacity(0.9)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        
                        // Very subtle visual effect for depth
                        VisualEffectView(material: .hudWindow, blendingMode: .withinWindow)
                            .opacity(0.05)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: AppTheme.Radius.card, style: .continuous))
                )
        )
        .overlay(
            // Subtle inner border
            RoundedRectangle(cornerRadius: AppTheme.Radius.card, style: .continuous)
                .strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5)
        )
        .overlay {
            if dismissesAutomatically {
                VStack {
                    Spacer()
                    GeometryReader { geometry in
                        Rectangle()
                            .fill(type.iconColor.opacity(0.8))
                            .frame(width: geometry.size.width * max(0, countdown.state.progress), height: 2)
                            .animation(countdown.state.isPaused ? nil : .linear(duration: 0.1),
                                       value: countdown.state.progress)
                    }
                    .frame(height: 2)
                }
                .clipShape(RoundedRectangle(cornerRadius: AppTheme.Radius.card, style: .continuous))
            }
        }
        .onHover { hovered in
            if type == .error { countdown.setHovered(hovered) }
        }
        .onDisappear {
            countdown.invalidate()
        }
        // Do not install an inert parent tap recognizer for ordinary errors: it can
        // swallow the double-click/drag gestures used by SwiftUI text selection.
        .modifier(OptionalNotificationTapModifier(onTap: onTap, onClose: onClose))
    }
    
}

private struct OptionalNotificationTapModifier: ViewModifier {
    let onTap: (() -> Void)?
    let onClose: () -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if let onTap {
            content.onTapGesture {
                onTap()
                onClose()
            }
        } else {
            content
        }
    }
}
