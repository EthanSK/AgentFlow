// Follow macOS power, display and wake events for the recorder bar's speaker.
// One app-wide observer, never a timer or a separate check for each sound. — GPT-6.3 Astra
import AppKit
import IOKit.ps

@MainActor
final class RecorderSoundDock {
    static let shared = RecorderSoundDock()
    private var source: CFRunLoopSource?
    private var screenObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?

    // As in Hey Mac, “docked in” needs power AND an external display. Charging
    // the MacBook on its own doesn't mean it's back at the desk. — GPT-6.3 Astra
    static func isDocked(onPower: Bool, externalDisplay: Bool) -> Bool {
        onPower && externalDisplay
    }

    static var current: Bool? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let supply = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue(),
              !NSScreen.screens.isEmpty else { return nil }
        let external = NSScreen.screens.contains { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            else { return false }
            return CGDisplayIsBuiltin(number.uint32Value) == 0
        }
        return isDocked(onPower: (supply as String) == kIOPSACPowerValue, externalDisplay: external)
    }

    func start() {
        guard screenObserver == nil else { return }
        source = IOPSNotificationCreateRunLoopSource({ _ in
            Task { @MainActor in RecorderSoundDock.refresh() }
        }, nil)?.takeRetainedValue()
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { _ in Task { @MainActor in RecorderSoundDock.refresh() } }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { _ in Task { @MainActor in RecorderSoundDock.refresh() } }
        Self.refresh()
    }

    static func refresh() {
        let effects = RecorderSoundEffects.shared
        guard effects.muteWhenUndocked else { return }
        effects.applyDockChange(current)
    }
}
