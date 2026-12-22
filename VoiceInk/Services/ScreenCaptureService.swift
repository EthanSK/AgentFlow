import Foundation
import ScreenCaptureKit

/// Only the user-initiated onboarding request. This does not take a screenshot.
/// Telegram's optional fallback and destination identity checks are separate.
@MainActor
enum ScreenCaptureService {
    static func requestScreenCapturePermissionRegistration() async -> Bool {
        if CGPreflightScreenCaptureAccess() {
            return true
        }

        if CGRequestScreenCaptureAccess() {
            return true
        }

        do {
            _ = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            return CGPreflightScreenCaptureAccess()
        }

        return CGPreflightScreenCaptureAccess()
    }
}
