import Foundation

/// The floating thing is macOS’s screenshot thumbnail. The file may only arrive
/// after Stop. Read the same preference as Screenshot, including its default
/// on a fresh Mac. Never write it on launch or introduce a recording delay.
struct ScreenshotSaving {
    static let system = ScreenshotSaving(domain: "com.apple.screencapture")
    static let thumbnailKey = "show-thumbnail"
    let domain: String

    var defaults: UserDefaults? { UserDefaults(suiteName: domain) }

    func setThumbnail(_ enabled: Bool) -> Bool {
        let name = domain as CFString
        let key = Self.thumbnailKey as CFString
        guard !CFPreferencesAppValueIsForced(key, name) else { return false }
        CFPreferencesSetAppValue(key, enabled as CFBoolean, name)
        guard CFPreferencesAppSynchronize(name) else { return false }
        var valid = DarwinBoolean(false)
        let saved = CFPreferencesGetAppBooleanValue(key, name, &valid)
        return valid.boolValue && saved == enabled
    }
}
