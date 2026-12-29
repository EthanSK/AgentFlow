import AppKit
import Darwin

/// Ethan's “screenshot sound” acknowledges a newly accepted screenshot. The Mac
/// normally plays its own shutter, but both Wand capture paths save silently.
@MainActor
enum ScreenshotFeedback {
    nonisolated static let preferenceKey = "screenshotSound"
    nonisolated static let defaultValue = true

    enum Source: Equatable, Sendable {
        case macOS, silentWand
    }

    /// Read only the one-byte marker alongside the watcher's other metadata.
    /// This never establishes that a file is a screenshot or changes its eligibility.
    nonisolated static func source(at url: URL) -> Source {
        var marker: UInt8 = 0
        let count = url.withUnsafeFileSystemRepresentation { path -> Int in
            guard let path else { return -1 }
            return getxattr(path, "com.ethansk.wand.manualScreenshot", &marker, 1, 0, XATTR_NOFOLLOW)
        }
        return count == 1 && marker == UInt8(ascii: "1") ? .silentWand : .macOS
    }

    /// An unknown Mac setting may already produce a shutter. Only fill a known
    /// silence, without changing any of the Mac's sound or output preferences.
    static func playIfNeeded(_ source: Source, muted: Bool = false, preference: (String) -> Any?, play: () -> Void) {
        guard !muted, preference(preferenceKey) as? Bool ?? defaultValue else { return }
        if source == .macOS {
            let effects = preference("com.apple.sound.uiaudio.enabled") as? NSNumber
            let volume = preference("com.apple.sound.beep.volume") as? NSNumber
            guard effects?.boolValue == false || volume?.doubleValue == 0 else { return }
        }
        play()
    }

    // Local system asset only. A missing sound must never delay or fail capture.
    private static let shutter: NSSound? = {
        let url = URL(fileURLWithPath: "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/Screen Capture.aif")
        let sound = NSSound(contentsOf: url, byReference: false)
        sound?.volume = 0.45
        return sound
    }()

    static func accepted(_ source: Source) {
        playIfNeeded(source, muted: RecorderSoundEffects.shared.muted, preference: UserDefaults.standard.object(forKey:)) {
            guard let shutter else { return }
            // Retrigger now for a second shot. Never queue a sound for later.
            if shutter.isPlaying { shutter.stop() }
            shutter.play()
        }
    }

    // Successful auto-circles use a private folder outside the screenshot watcher.
    static func circled() {
        accepted(.silentWand)
    }
}
