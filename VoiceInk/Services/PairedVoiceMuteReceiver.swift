import ApplicationServices
import Foundation
import os

/// Recipient side of paired Voice suppression: an owner-only UNIX stream socket that the paired
/// source reaches through its Agent Bridge SSH login plus the system `nc`.
///
/// It lives inside the recipient's running Agent Flow, which uses this Mac's configured
/// PID-targeted ChatGPT microphone and speaker commands under its existing rules,
/// under the Accessibility permission Agent Flow already holds. No helper binary, shell
/// interpreter or new permission owner exists on this side.
///
/// Safety boundaries:
/// - Requests are opt-in per machine (`PairedVoiceMuteSettings.receiverEnabledKey`). While off,
///   only `release` is honoured so an earlier lease can still end cleanly.
/// - The socket and its directory are private to this user, and each connection's peer must be
///   this same user. Over SSH that is the paired account, which Agent Bridge pairing already
///   grants full shell authority; this endpoint adds no wider authority than that.
/// - One bounded line in, one line out, a small connection cap, and no request can do anything
///   except the three ownership operations or the side-effect-free `status` probe.
final class PairedVoiceMuteReceiver: @unchecked Sendable {
    typealias Failure = PrivatePairedSocket.Failure

    /// Shared with `AgentBridgePairedVoiceMuteTransport.remoteCommand`; the remote shell
    /// prefixes the paired account's `$HOME`. Kept short for the 104-byte socket path limit.
    static let relativeSocketPath = "Library/Application Support/VoiceInkPlusPlus/VoiceMute/v.sock"
    static var defaultSocketPath: String {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(relativeSocketPath).path
    }

    static let shared = PairedVoiceMuteReceiver(
        path: defaultSocketPath,
        receiverID: PairedVoiceMuteBroadcaster.shared.sourceID,
        isEnabled: { PairedVoiceMuteSettings.receiverEnabled() },
        readiness: { PairedVoiceMuteReceiver.systemReadiness() },
        handler: { request in
            await ChatGPTVoiceCaptureMuteCoordinator.shared.handlePairedRequest(request)
        }
    )

    private let socket: PrivatePairedSocket
    private let logger = Logger(
        subsystem: "com.ethansk.VoiceInkPlusPlus",
        category: "PairedVoiceMuteReceiver"
    )

    init(
        path: String,
        receiverID: String? = nil,
        isEnabled: @escaping @Sendable () -> Bool,
        readiness: @escaping @Sendable () -> String,
        handler: @escaping @Sendable (PairedVoiceMuteRequest) async -> PairedVoiceMuteResponse
    ) {
        let id = receiverID?.lowercased()
        socket = PrivatePairedSocket(path: path, maximumRequestBytes: PairedVoiceMuteRequest.maximumEncodedBytes) { line in
            await Self.reply(to: line, receiverID: id, isEnabled: isEnabled,
                             readiness: readiness, handler: handler).encodedLine()
        }
    }

    /// Acquire and renew need an enabled receiver. Release never does: refusing it would only keep a
    /// paired lease (and possibly the mute) alive until expiry after the user turned this off.
    static func admits(_ request: PairedVoiceMuteRequest, receiverEnabled: Bool) -> Bool {
        receiverEnabled || request.operation == .release
    }

    /// Read-only prerequisites for the `status` probe. Neither check posts input or reads
    /// ChatGPT's interface.
    static func systemReadiness() -> String {
        readiness(
            shortcut: SystemChatGPTVoiceMuteTransport.deviceShortcutResolution(),
            speakerShortcut: SystemChatGPTVoiceMuteTransport.speakerShortcutResolution(),
            accessibilityTrusted: AXIsProcessTrusted()
        )
    }

    /// Reports the binding a paired request would actually use, not the stricter local one:
    /// a recipient keeps whatever validated shortcut its user already has for this command.
    static func readiness(
        shortcut: ChatGPTVoiceShortcutResolution,
        speakerShortcut: ChatGPTVoiceShortcutResolution,
        accessibilityTrusted: Bool
    ) -> String {
        switch shortcut {
        case .missing: return "shortcutMissing"
        case .unsupported: return "shortcutUnsupported"
        case .resolved: break
        }
        switch speakerShortcut {
        case .missing: return "speakerShortcutMissing"
        case .unsupported: return "speakerShortcutUnsupported"
        case .resolved: return accessibilityTrusted ? "ready" : "accessibilityMissing"
        }
    }

    /// Launch-time entry point. A failure is logged and leaves every local feature unchanged.
    func startForApplication() {
        do {
            try start()
            logger.info("Paired Voice mute endpoint listening; requests are honoured only when enabled")
        } catch {
            let reason = (error as? Failure)?.diagnostic ?? "filesystem"
            logger.error("Paired Voice mute endpoint unavailable reason=\(reason, privacy: .public); local capture is unchanged")
        }
    }

    func start() throws { try socket.start() }
    func stop() { socket.stop() }

    private static func reply(
        to line: Data?,
        receiverID: String?,
        isEnabled: @Sendable () -> Bool,
        readiness: @Sendable () -> String,
        handler: @Sendable (PairedVoiceMuteRequest) async -> PairedVoiceMuteResponse
    ) async -> PairedVoiceMuteResponse {
        guard let line, let message = PairedVoiceMuteMessage.decode(line: line) else {
            return .init(status: .rejected, detail: "malformed")
        }
        switch message {
        case .status:
            return isEnabled()
                ? .init(status: .ready, detail: readiness(), receiverID: receiverID)
                : .init(status: .disabled)
        case .lease(let request):
            guard admits(request, receiverEnabled: isEnabled()) else {
                return .init(status: .disabled)
            }
            if let expectedReceiver = request.receiverID {
                guard expectedReceiver == receiverID, request.source != receiverID else {
                    return .init(status: .rejected, detail: "receiverChanged")
                }
                // Only acquire needs a fresh binding and Accessibility check. Release must stay possible.
                if request.operation == .acquire, readiness() != "ready" {
                    return .init(status: .rejected, detail: "receiverNotReady")
                }
            }
            return await handler(request)
        }
    }
}
