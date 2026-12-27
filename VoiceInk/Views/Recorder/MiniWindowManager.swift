import SwiftUI
import AppKit
import Combine

enum RecorderDisplayReusePolicy {
    enum WindowSetPlan: Equatable {
        case keepExisting
        case reuse
        case rebuild
    }

    struct ScreenIdentity: Hashable {
        let value: String
    }

    static func shouldReuse(
        existingDisplayIDs: [ScreenIdentity],
        currentDisplayIDs: [ScreenIdentity]
    ) -> Bool {
        !existingDisplayIDs.isEmpty && existingDisplayIDs == currentDisplayIDs
    }

    static func windowSetPlan(
        existingDisplayIDs: [ScreenIdentity],
        currentDisplayIDs: [ScreenIdentity]
    ) -> WindowSetPlan {
        guard !currentDisplayIDs.isEmpty else { return .keepExisting }
        return shouldReuse(
            existingDisplayIDs: existingDisplayIDs,
            currentDisplayIDs: currentDisplayIDs
        ) ? .reuse : .rebuild
    }

    static func displayID(for screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?
            .uint32Value
    }

    static func screenIdentity(
        displayID: CGDirectDisplayID?,
        fallbackIndex: Int,
        frame: NSRect,
        backingScaleFactor: CGFloat
    ) -> ScreenIdentity {
        if let displayID {
            return ScreenIdentity(value: "display:\(displayID)")
        }

        // NSScreenNumber is normally present, but display wake/reconfiguration can
        // transiently omit it. Skipping that screen created a truthful-looking app
        // icon and recording sound with no HUD on the affected monitor. Geometry plus
        // ordinal is a conservative reuse key: if it changes, rebuilding is cheaper
        // and safer than silently dropping one mirrored panel.
        return ScreenIdentity(
            value: [
                "fallback",
                String(fallbackIndex),
                String(describing: frame.origin.x),
                String(describing: frame.origin.y),
                String(describing: frame.size.width),
                String(describing: frame.size.height),
                String(describing: backingScaleFactor)
            ].joined(separator: ":")
        )
    }

    static func screenIdentity(for screen: NSScreen, index: Int) -> ScreenIdentity {
        screenIdentity(
            displayID: displayID(for: screen),
            fallbackIndex: index,
            frame: screen.frame,
            backingScaleFactor: screen.backingScaleFactor
        )
    }
}

enum RecorderPanelApplicationVisibilityPolicy {
    static func shouldRecoverHiddenApplication(applicationIsHidden: Bool) -> Bool {
        applicationIsHidden
    }
}

@MainActor
enum RecorderPanelApplicationVisibility {
    private struct MaskedWindow {
        let window: NSWindow
        let originalAlpha: CGFloat
    }

    /// `orderFrontRegardless()` cannot make any panel visible while the owning
    /// application is globally hidden (for example, after a release launcher used
    /// `open -j`). Recover that AppKit state without activation, then immediately keep
    /// every non-recorder window ordered out so starting dictation reveals only the
    /// black HUD and never raises VoiceInk++'s main/settings/history windows.
    @discardableResult
    static func prepareForHUDPresentation() -> Bool {
        guard RecorderPanelApplicationVisibilityPolicy.shouldRecoverHiddenApplication(
            applicationIsHidden: NSApp.isHidden
        ) else {
            return false
        }

        let maskedWindows = NSApp.windows.compactMap { window -> MaskedWindow? in
            guard !(window is MiniRecorderPanel),
                  !(window is NotchRecorderPanel),
                  !NotificationManager.shared.isNotificationWindow(window) else {
                return nil
            }
            return MaskedWindow(window: window, originalAlpha: window.alphaValue)
        }

        // `unhideWithoutActivation()` and `orderOut` are separate WindowServer
        // operations. Mask unrelated windows first so a main/settings/history window
        // cannot flash for one compositor frame. Keep an active error notification
        // unmasked: it is truthful diagnostic evidence and must survive HUD recovery.
        maskedWindows.forEach { $0.window.alphaValue = 0 }
        NSApp.unhideWithoutActivation()
        maskedWindows.forEach { $0.window.orderOut(nil) }
        maskedWindows.forEach { $0.window.alphaValue = $0.originalAlpha }
        return true
    }
}

struct RecorderPanelPresentationReport: Equatable {
    let expectedScreenCount: Int
    let materializedPanelCount: Int
    let visibleOnScreenPanelCount: Int

    var isComplete: Bool {
        RecorderPanelPresentationPolicy.isComplete(
            expectedScreenCount: expectedScreenCount,
            materializedPanelCount: materializedPanelCount,
            visibleOnScreenPanelCount: visibleOnScreenPanelCount
        )
    }

    var hasVisiblePanel: Bool {
        visibleOnScreenPanelCount > 0
    }
}

enum RecorderPanelPresentationPolicy {
    static func isComplete(
        expectedScreenCount: Int,
        materializedPanelCount: Int,
        visibleOnScreenPanelCount: Int
    ) -> Bool {
        expectedScreenCount > 0
            && materializedPanelCount == expectedScreenCount
            && visibleOnScreenPanelCount == expectedScreenCount
    }

    static func shouldRemirror(isLogicallyVisible: Bool) -> Bool {
        isLogicallyVisible
    }
}

@MainActor
class MiniWindowManager {
    private struct WindowEntry {
        let screenIdentity: RecorderDisplayReusePolicy.ScreenIdentity
        let panel: MiniRecorderPanel
        let host: ScaledRecorderHostingView
        let windowController: NSWindowController
    }

    private var windows: [WindowEntry] = []
    private let dismissal = RecorderPanelDismissal()
    private var receiverChanges: AnyCancellable?
    private var writingWatch: Task<Void, Never>?
    private let hudScale = RecorderHUDScaleStore.shared
    private var scaleSubscription: AnyCancellable?

    private let makeView: (MiniRecorderPlacement) -> AnyView

    init(
        engine: VoiceInkEngine,
        recorder: Recorder,
        assistantSession: AssistantSession,
        onRecordButtonTapped: @escaping () -> Void,
        onCloseTapped: @escaping () -> Void,
        // onCancelTapped: red "X" → stop without paste, retain audio/HUD draft in
        // History, and resume paused media. Permanent deletion remains explicit.
        onCancelTapped: @escaping () -> Void,
        onAssistantFollowUp: @escaping (String) -> Void,
        // onCancelSession: per-card cancel for a SPECIFIC background transcribing session
        // (record-while-transcribing stack). Routed to engine.cancelSession(id:).
        onCancelSession: @escaping (UUID) -> Void
    ) {
        self.makeView = { placement in
            AnyView(
                // Host the STACK container (one card per engine.sessions entry) rather than
                // a single MiniRecorderView. The stack renders the active/base card with full
                // controls and older transcribing cards piled upward.
                MiniRecorderStackView(
                    engine: engine,
                    hudScale: RecorderHUDScaleStore.shared,
                    placement: placement,
                    recorder: recorder,
                    assistantSession: assistantSession,
                    onRecordButtonTapped: onRecordButtonTapped,
                    onCloseTapped: onCloseTapped,
                    onCancelTapped: onCancelTapped,
                    onAssistantFollowUp: onAssistantFollowUp,
                    onCancelSession: onCancelSession
                )
            )
        }
        scaleSubscription = hudScale.$scale.dropFirst().sink { [weak self] newValue in
            // @Published emits before storage changes. Use the incoming size.
            self?.refreshScale(CGFloat(newValue))
        }
    }

    @discardableResult
    /// Only observe the Receiver while the mini recorder is up. Its
    /// nonactivating panel can open or close without an app switch. Share
    /// one off-main window list between all displays, never one per meter.
    /// Stop sampling on hide or Receiver exit. — GPT-6.3 Astra
    private func followWritingBar() {
        guard receiverChanges == nil else { return }
        receiverChanges = NSWorkspace.shared.publisher(for: \.runningApplications)
            .map { apps in apps.first { $0.bundleIdentifier == WandReceiverApp.bundleID }?.processIdentifier }
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] pid in
                guard let self else { return }
                self.writingWatch?.cancel()
                guard let pid else {
                    for entry in self.windows { entry.panel.placement?.avoidWritingBar(nil) }
                    return
                }
                self.writingWatch = Task { [weak self] in
                    while !Task.isCancelled, self != nil {
                        let list = await Self.receiverWindows(pid: pid)
                        guard !Task.isCancelled else { return }
                        if NSEvent.pressedMouseButtons == 0 {
                            self?.placeAroundWritingBar(list, pid: pid)
                        }
                        try? await Task.sleep(for: .milliseconds(400))
                    }
                }
            }
    }

    private nonisolated static func receiverWindows(pid: pid_t) async -> [LiveSelectionWindow] {
        LiveSelectionWindow.onScreen().filter { $0.ownerPID == pid }
    }

    private func placeAroundWritingBar(_ list: [LiveSelectionWindow], pid: pid_t) {
        guard let top = NSScreen.screens.first?.frame.maxY else { return }
        for entry in windows where entry.panel.isVisible {
            guard let placement = entry.panel.placement else { continue }
            let bar = MiniRecorderPlacement.writingBar(windows: list, receiver: pid,
                screen: placement.screenFrame, desktopTop: top)
            placement.avoidWritingBar(bar)
        }
    }

    private func stopFollowingWritingBar() {
        receiverChanges = nil
        writingWatch?.cancel()
        writingWatch = nil
    }

    func show() -> RecorderPanelPresentationReport {
        dismissal.cancel(panels: windows.map(\.panel))
        let screens = NSScreen.screens
        let currentDisplayIDs = screens.enumerated().map { index, screen in
            RecorderDisplayReusePolicy.screenIdentity(for: screen, index: index)
        }
        let existingDisplayIDs = windows.map(\.screenIdentity)

        // Never destroy a previously materialized HUD because AppKit briefly reports
        // no screens during wake/reconfiguration. The caller treats this report as a
        // failed initial presentation (so recording cannot start invisibly), while an
        // already-active lifecycle keeps its old panels until a screen event retries.
        switch RecorderDisplayReusePolicy.windowSetPlan(
            existingDisplayIDs: existingDisplayIDs,
            currentDisplayIDs: currentDisplayIDs
        ) {
        case .keepExisting:
            return RecorderPanelPresentationReport(
                expectedScreenCount: 0,
                materializedPanelCount: windows.count,
                visibleOnScreenPanelCount: 0
            )
        case .rebuild:
            // Recorder panels are deliberately mirrored across every monitor, but the
            // SwiftUI trees are expensive: rebuild only when the physical display set
            // changes, never on every recording start.
            initializeWindows(screens: screens)
            followWritingBar()
            return presentationReport(for: screens)
        case .reuse:
            followWritingBar()
            for (entry, screen) in zip(windows, screens) {
                entry.host.setScale(CGFloat(hudScale.scale))
                entry.panel.show(on: screen, scale: CGFloat(hudScale.scale))
            }
            return presentationReport(for: screens)
        }
    }

    func hide(animated: Bool = false, completion: @escaping @MainActor () -> Void = {}) {
        stopFollowingWritingBar()
        dismissal.hide(panels: windows.map(\.panel), animated: animated) { [weak self] in
            self?.windows.forEach { $0.panel.placement?.avoidWritingBar(nil) }
            completion()
        }
    }

    func displayIfNeeded() {
        // Only our already-visible panels; never order, activate or make key.
        for entry in windows where entry.panel.isVisible {
            entry.host.layoutSubtreeIfNeeded()
            entry.panel.displayIfNeeded()
        }
    }

    func adjustedFrame(on screen: NSScreen) -> NSRect? {
        windows.first { $0.panel.isVisible && $0.panel.screen == screen
            && $0.panel.placement?.hasAdjustedFrame == true }?.panel.frame
    }

    private func refreshScale(_ scale: CGFloat) {
        guard !dismissal.isFading else { return }
        guard !windows.isEmpty else { return }
        let screens = NSScreen.screens
        let identities = screens.enumerated().map { index, screen in
            RecorderDisplayReusePolicy.screenIdentity(for: screen, index: index)
        }
        guard identities == windows.map(\.screenIdentity) else {
            // A display may change during a drag. Rebuild with the same policy as a
            // recording start rather than resize a panel against the wrong screen.
            if windows.contains(where: { $0.panel.isVisible }) { _ = show() }
            return
        }
        for (entry, screen) in zip(windows, screens) {
            entry.host.setScale(scale)
            if entry.panel.isVisible {
                entry.panel.show(on: screen, scale: scale)
            }
        }
    }

    func destroyWindow() {
        deinitializeWindows()
    }

    private func initializeWindows(screens: [NSScreen] = NSScreen.screens) {
        deinitializeWindows()

        // Mirror the recorder on every connected display. Each panel hosts its own
        // SwiftUI view hierarchy, but all of them observe the same engine/session
        // objects, so waveform, transcription state, and controls stay synchronized.
        for (index, screen) in screens.enumerated() {
            let metrics = MiniRecorderPanel.calculateWindowMetrics(
                for: screen, scale: CGFloat(hudScale.scale)
            )
            let panel = MiniRecorderPanel(contentRect: metrics)
            let placement = MiniRecorderPlacement(
                screenFrame: screen.frame, visibleFrame: screen.visibleFrame,
                display: MiniRecorderPlacement.displayKey(for: screen))
            panel.placement = placement
            placement.panel = panel
            let host = ScaledRecorderHostingView(
                rootView: makeView(placement),
                scale: CGFloat(hudScale.scale)
            )
            panel.contentView = host
            let windowController = NSWindowController(window: panel)
            windows.append(WindowEntry(
                screenIdentity: RecorderDisplayReusePolicy.screenIdentity(
                    for: screen,
                    index: index
                ),
                panel: panel,
                host: host,
                windowController: windowController
            ))
            panel.show(on: screen, scale: CGFloat(hudScale.scale))
        }
    }

    private func presentationReport(for screens: [NSScreen]) -> RecorderPanelPresentationReport {
        let screensByIdentity = Dictionary(
            screens.enumerated().map { index, screen in
                (RecorderDisplayReusePolicy.screenIdentity(for: screen, index: index), screen)
            },
            uniquingKeysWith: { first, _ in first }
        )
        let currentEntries = windows.filter { screensByIdentity[$0.screenIdentity] != nil }
        let visibleOnScreenCount = currentEntries.reduce(into: 0) { count, entry in
            guard let screen = screensByIdentity[entry.screenIdentity] else { return }
            if entry.panel.isVisible && entry.panel.frame.intersects(screen.frame) {
                count += 1
            }
        }

        return RecorderPanelPresentationReport(
            expectedScreenCount: screens.count,
            materializedPanelCount: currentEntries.count,
            visibleOnScreenPanelCount: visibleOnScreenCount
        )
    }

    private func deinitializeWindows() {
        stopFollowingWritingBar()
        dismissal.cancel(panels: windows.map(\.panel))
        windows.forEach {
            $0.panel.orderOut(nil)
            $0.windowController.close()
        }
        windows.removeAll()
    }
}

/// Fades both mirrored recorder layouts with AppKit, without keeping a session alive
/// or waiting in the delivery path. New presentation invalidates the old completion.
/// The existing SwiftUI removal transition stays onscreen until this finishes. — GPT-6.1 Sol
@MainActor
final class RecorderPanelDismissal {
    typealias Animation = ([NSPanel], TimeInterval, @escaping @MainActor () -> Void) -> Void
    private let animate: Animation
    private var identity = UUID()
    private var priorMouseHandling: [ObjectIdentifier: Bool] = [:]
    private(set) var isFading = false

    init(animate: @escaping Animation = RecorderPanelDismissal.animatePanels) {
        self.animate = animate
    }

    func hide(panels: [NSPanel], animated: Bool,
              reducedMotion: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              completion: @escaping @MainActor () -> Void = {}) {
        guard animated, !reducedMotion, panels.contains(where: \.isVisible) else {
            cancel(panels: panels)
            panels.forEach { $0.orderOut(nil) }
            completion()
            return
        }
        guard !isFading else { return }
        isFading = true
        let id = UUID()
        identity = id
        for panel in panels {
            priorMouseHandling[ObjectIdentifier(panel)] = panel.ignoresMouseEvents
            panel.ignoresMouseEvents = true
        }
        animate(panels, 0.22) { [weak self] in
            guard let self, self.identity == id else { return }
            panels.forEach { $0.orderOut(nil) }
            self.cancel(panels: panels)
            completion()
        }
    }

    func cancel(panels: [NSPanel]) {
        identity = UUID()
        isFading = false
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            for panel in panels {
                panel.animator().alphaValue = 1
                if let original = priorMouseHandling.removeValue(forKey: ObjectIdentifier(panel)) {
                    panel.ignoresMouseEvents = original
                }
            }
        }
    }

    private static func animatePanels(_ panels: [NSPanel], duration: TimeInterval,
                                      completion: @escaping @MainActor () -> Void) {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panels.forEach { $0.animator().alphaValue = 0 }
        }, completionHandler: {
            Task { @MainActor in completion() }
        })
    }
}
