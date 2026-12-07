import Foundation
import AppKit
import Carbon
import Darwin
import os

struct ForegroundPasteboardLease: Equatable {
    let sessionID: String
    let expectedText: String
    let changeCount: Int

    var logID: String {
        String(sessionID.prefix(8))
    }

    func isOwned(on pasteboard: NSPasteboard) -> Bool {
        pasteboard.changeCount == changeCount &&
            pasteboard.string(forType: .string) == expectedText &&
            pasteboard.string(forType: ClipboardManager.pasteSessionType) == sessionID
    }
}

@MainActor
final class ForegroundPasteTransactionCoordinator {
    private struct Waiter {
        let id: UUID
        let continuation: CheckedContinuation<Void, Never>
    }

    private(set) var activeLeaseID: UUID?
    private var waiters: [Waiter] = []

    var waitingCount: Int {
        waiters.count
    }

    func acquire(_ id: UUID) async {
        if activeLeaseID == nil {
            activeLeaseID = id
            return
        }

        await withCheckedContinuation { continuation in
            waiters.append(Waiter(id: id, continuation: continuation))
        }
    }

    func release(_ id: UUID, settlementNanoseconds: UInt64 = 0) {
        guard activeLeaseID == id else { return }
        if settlementNanoseconds == 0 {
            advance(after: id)
            return
        }

        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: settlementNanoseconds)
            self?.advance(after: id)
        }
    }

    private func advance(after id: UUID) {
        guard activeLeaseID == id else { return }
        guard !waiters.isEmpty else {
            activeLeaseID = nil
            return
        }

        let next = waiters.removeFirst()
        activeLeaseID = next.id
        next.continuation.resume()
    }
}

class CursorPaster {
    private typealias ClipboardItemSnapshot = [(NSPasteboard.PasteboardType, Data)]
    private typealias ClipboardSnapshot = [ClipboardItemSnapshot]
    private static let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "CursorPaster")

    enum PasteResult: Equatable {
        case commandPosted
        case commandNotPosted
        case actionGuardRefused

        var didPostPasteCommand: Bool {
            self == .commandPosted
        }
    }

    enum AutoSendResult: Equatable {
        case commandPosted
        case commandNotPosted
        case actionGuardRefused
        case dispatchUnconfirmed
    }

    enum AutoSendMethod: Equatable {
        case systemEvents
        case cgEvent
    }

    private static let minimumClipboardRestoreDelay: TimeInterval = 0.25
    private static let appleScriptPasteTimeout: TimeInterval = 2.0
    private static let systemEventsAutoSendTimeout: TimeInterval = 1.0
    private static let postPasteSettlementNanoseconds: UInt64 = 150_000_000
    private static let maximumClipboardLeaseAttempts = 2
    @MainActor
    private static let foregroundPasteCoordinator = ForegroundPasteTransactionCoordinator()
    // A queued transaction can acquire the clipboard before its predecessor's
    // delayed restore. Inherit that original snapshot, never the transient paste.
    @MainActor
    private static var pendingRestore: (lease: ForegroundPasteboardLease, contents: ClipboardSnapshot)?

    private enum PasteCommandResult: Equatable {
        case commandPosted
        case commandNotPosted
        case actionGuardRefused
        case clipboardLeaseLost

        var publicResult: PasteResult {
            switch self {
            case .commandPosted:
                return .commandPosted
            case .actionGuardRefused:
                return .actionGuardRefused
            case .commandNotPosted, .clipboardLeaseLost:
                return .commandNotPosted
            }
        }
    }

    static func pasteAtCursor(_ text: String) {
        Task {
            let pasteTask = await MainActor.run {
                startPasteAtCursor(text)
            }
            _ = await pasteTask.value
        }
    }

    @MainActor
    @discardableResult
    static func startPasteAtCursor(
        _ text: String,
        canPost: @escaping @MainActor () -> Bool = { true }
    ) -> Task<PasteResult, Never> {
        let queuedAt = Date()
        return Task { @MainActor in
            let queueMs = Date().timeIntervalSince(queuedAt) * 1_000
            logger.info("Foreground paste worker started queueMs=\(queueMs, privacy: .public)")
            return await performPasteSession(text, canPost: canPost)
        }
    }

    @MainActor
    static func pasteAtCursorAndWaitUntilPosted(_ text: String) async -> PasteResult {
        // An already-awaited Primary paste needs no new Task/main-run-loop turn.
        // Keep the same FIFO lease, own-HUD guard and one system-focused Cmd-V.
        await performPasteSession(text, canPost: { true })
    }

    @MainActor
    private static func performPasteSession(
        _ text: String,
        canPost requestedCanPost: @escaping @MainActor () -> Bool
    ) async -> PasteResult {
        // Refactor of the existing startPasteAtCursor responder guard: both
        // queued and directly awaited entry points must reject our own typing HUD.
        // This is local responder safety, never AX targeting or focus repair.
        let canPost: @MainActor () -> Bool = {
            !RecorderTypingTextView.ownsKeyboard && requestedCanPost()
        }
        let preparationStarted = Date()
        let pasteboard = NSPasteboard.general
        let shouldRestoreClipboard = UserDefaults.standard.bool(forKey: "restoreClipboardAfterPaste")
        let sessionID = UUID().uuidString
        let transactionID = UUID()
        let wasQueued = foregroundPasteCoordinator.activeLeaseID != nil
        let preparedAt = Date()
        await foregroundPasteCoordinator.acquire(transactionID)
        let acquiredAt = Date()
        var savedContents = shouldRestoreClipboard ? originalClipboardContents(on: pasteboard) : []
        let setupMs = preparedAt.timeIntervalSince(preparationStarted) * 1_000
        let waitMs = acquiredAt.timeIntervalSince(preparedAt) * 1_000
        let snapshotMs = Date().timeIntervalSince(acquiredAt) * 1_000
        var settlementNanoseconds: UInt64 = 0
        defer {
            // Keep every VoiceInk foreground paste mutation FIFO. A successful Cmd-V
            // returns immediately to its caller so current auto-send stays fast, while
            // only a later pasteboard mutation waits for the target's event loop to
            // consume this payload.
            foregroundPasteCoordinator.release(
                transactionID,
                settlementNanoseconds: settlementNanoseconds
            )
        }
        logger.info("Foreground pasteboard transaction acquired queued=\(wasQueued, privacy: .public) waiting=\(foregroundPasteCoordinator.waitingCount, privacy: .public) textChars=\(text.count, privacy: .public) setupMs=\(setupMs, privacy: .public) waitMs=\(waitMs, privacy: .public) snapshotMs=\(snapshotMs, privacy: .public)")

        var finalLease: ForegroundPasteboardLease?
        var commandResult: PasteCommandResult = .commandNotPosted
        for attempt in 1...maximumClipboardLeaseAttempts {
            guard let lease = preparePasteboardLease(
                text,
                transient: shouldRestoreClipboard,
                sessionID: sessionID,
                on: pasteboard
            ) else {
                logger.error("Failed to prepare clipboard for paste attempt=\(attempt, privacy: .public) textChars=\(text.count, privacy: .public)")
                commandResult = .commandNotPosted
                break
            }
            finalLease = lease
            logger.info("Foreground pasteboard lease prepared lease=\(lease.logID, privacy: .public) attempt=\(attempt, privacy: .public) ownershipVerified=true changeCount=\(lease.changeCount, privacy: .public) textChars=\(text.count, privacy: .public) payloadDigest=\(TranscriptionLineageDigest.make(text), privacy: .public)")

            // Ethan requested no artificial finish padding (2026-11-01). Prepare
            // the pasteboard synchronously, then revalidate the current-input boundary
            // immediately before Cmd-V. Never substitute time for the existing
            // action and pasteboard ownership checks: Cmd-V is irreversible.
            // A lost lease is rewritten once; V is never posted
            // while the pasteboard contains pre-existing or another session's payload.
            guard canPost() else {
                logger.error("Refused foreground paste because the exact-input action guard changed")
                commandResult = .actionGuardRefused
                break
            }
            guard logPasteboardOwnership(lease, on: pasteboard, boundary: "beforeCommand") else {
                if shouldRestoreClipboard {
                    savedContents = snapshotClipboard(from: pasteboard)
                }
                commandResult = .clipboardLeaseLost
                continue
            }

            commandResult = await postPasteCommand(
                canPost: canPost,
                lease: lease,
                on: pasteboard
            )
            if commandResult == .clipboardLeaseLost {
                if shouldRestoreClipboard {
                    savedContents = snapshotClipboard(from: pasteboard)
                }
                continue
            }
            break
        }

        if commandResult == .commandPosted {
            settlementNanoseconds = postPasteSettlementNanoseconds
        }
        if shouldRestoreClipboard,
           commandResult != .actionGuardRefused,
           let finalLease {
            scheduleClipboardRestore(
                savedContents,
                lease: finalLease,
                on: pasteboard
            )
        }
        if commandResult == .clipboardLeaseLost {
            logger.error("Foreground pasteboard lease could not be reacquired; Cmd-V was not posted textChars=\(text.count, privacy: .public)")
        }

        return commandResult.publicResult
    }


    @MainActor
    private static func originalClipboardContents(on board: NSPasteboard) -> ClipboardSnapshot {
        if let pendingRestore, pendingRestore.lease.isOwned(on: board) {
            return pendingRestore.contents
        }
        return snapshotClipboard(from: board)
    }

    static func preparePasteboardLease(
        _ text: String,
        transient: Bool,
        sessionID: String,
        on pasteboard: NSPasteboard
    ) -> ForegroundPasteboardLease? {
        guard ClipboardManager.setClipboard(
            text,
            transient: transient,
            sessionID: sessionID,
            on: pasteboard
        ) else {
            return nil
        }

        let lease = ForegroundPasteboardLease(
            sessionID: sessionID,
            expectedText: text,
            changeCount: pasteboard.changeCount
        )
        return lease.isOwned(on: pasteboard) ? lease : nil
    }

    private static func snapshotClipboard(from pasteboard: NSPasteboard) -> ClipboardSnapshot {
        (pasteboard.pasteboardItems ?? []).map { item in
            item.types.compactMap { type in
                if let data = item.data(forType: type) {
                    return (type, data)
                }
                return nil
            }
        }
    }

    @MainActor
    private static func postPasteCommand(
        canPost: @escaping @MainActor () -> Bool,
        lease: ForegroundPasteboardLease,
        on pasteboard: NSPasteboard
    ) async -> PasteCommandResult {
        guard canPost() else { return .actionGuardRefused }
        guard logPasteboardOwnership(lease, on: pasteboard, boundary: "beforeCommandDown") else {
            return .clipboardLeaseLost
        }
        if PasteMethod.current() == .appleScript {
            return await pasteUsingAppleScript() ? .commandPosted : .commandNotPosted
        } else {
            return pasteFromClipboard(
                canPost: canPost,
                lease: lease,
                on: pasteboard
            )
        }
    }

    @MainActor
    private static func scheduleClipboardRestore(
        _ savedContents: ClipboardSnapshot,
        lease: ForegroundPasteboardLease,
        on pasteboard: NSPasteboard
    ) {
        pendingRestore = (lease, savedContents)
        let delay = max(
            UserDefaults.standard.double(forKey: "clipboardRestoreDelay"),
            minimumClipboardRestoreDelay
        )

        Task { @MainActor in
            await wait(delay)
            defer {
                if pendingRestore?.lease == lease { pendingRestore = nil }
            }
            guard lease.isOwned(on: pasteboard) else {
                return
            }
            pasteboard.clearContents()
            if !savedContents.isEmpty {
                pasteboard.writeObjects(pasteboardItems(from: savedContents))
            }
        }
    }

    @discardableResult
    private static func logPasteboardOwnership(
        _ lease: ForegroundPasteboardLease,
        on pasteboard: NSPasteboard,
        boundary: String
    ) -> Bool {
        let textMatches = pasteboard.string(forType: .string) == lease.expectedText
        let markerMatches = pasteboard.string(forType: ClipboardManager.pasteSessionType) == lease.sessionID
        let changeCountMatches = pasteboard.changeCount == lease.changeCount
        let verified = textMatches && markerMatches && changeCountMatches
        logger.info("Foreground pasteboard lease boundary lease=\(lease.logID, privacy: .public) boundary=\(boundary, privacy: .public) ownershipVerified=\(verified, privacy: .public) expectedChangeCount=\(lease.changeCount, privacy: .public) actualChangeCount=\(pasteboard.changeCount, privacy: .public) textMatches=\(textMatches, privacy: .public) markerMatches=\(markerMatches, privacy: .public)")
        return verified
    }

    private static func pasteboardItems(from snapshot: ClipboardSnapshot) -> [NSPasteboardItem] {
        snapshot.map { itemSnapshot in
            let item = NSPasteboardItem()
            for (type, data) in itemSnapshot {
                item.setData(data, forType: type)
            }
            return item
        }
    }

    // MARK: - AppleScript paste

    // "X – QWERTY ⌘" layouts remap to QWERTY when Command is held, so keystroke "v" resolves
    // the wrong key code. key code 9 (physical V) bypasses layout translation for those layouts.
    @MainActor
    private static var layoutSwitchesToQWERTYOnCommand: Bool {
        let source = TISCopyCurrentKeyboardInputSource().takeRetainedValue()
        guard let nameRef = TISGetInputSourceProperty(source, kTISPropertyLocalizedName) else { return false }
        return (Unmanaged<CFString>.fromOpaque(nameRef).takeUnretainedValue() as String).hasSuffix("⌘")
    }

    @MainActor
    private static func pasteUsingAppleScript() async -> Bool {
        let source = layoutSwitchesToQWERTYOnCommand
            ? "tell application \"System Events\" to key code 9 using command down"
            : "tell application \"System Events\" to keystroke \"v\" using command down"
        let startedAt = ProcessInfo.processInfo.systemUptime
        logger.info("Bounded AppleScript paste started timeoutSeconds=\(appleScriptPasteTimeout, privacy: .public)")

        do {
            // System Events can wait for the full 120-second Apple Event timeout.
            // Running the helper away from MainActor keeps the recorder and shortcut
            // tap responsive; killing it at the deadline also prevents a stale paste
            // from arriving in a different input after Ethan has continued working.
            _ = try await BoundedAppleScriptRunner.run(
                source: source,
                timeout: appleScriptPasteTimeout
            )
            let elapsed = ProcessInfo.processInfo.systemUptime - startedAt
            logger.info("Bounded AppleScript paste completed elapsed=\(elapsed, format: .fixed(precision: 3))s")
            return true
        } catch {
            let elapsed = ProcessInfo.processInfo.systemUptime - startedAt
            logger.error("Bounded AppleScript paste failed elapsed=\(elapsed, format: .fixed(precision: 3))s error=\(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    // MARK: - CGEvent paste

    // Posts Cmd+V via CGEvent without modifying the active input source.
    @MainActor
    private static func pasteFromClipboard(
        canPost: @escaping @MainActor () -> Bool,
        lease: ForegroundPasteboardLease,
        on pasteboard: NSPasteboard
    ) -> PasteCommandResult {
        guard AXIsProcessTrusted() else {
            logger.error("Accessibility permission is required to paste with simulated key events")
            return .commandNotPosted
        }

        // Extraction of the same four events; only artificial key gaps were
        // removed. Keep action and exact clipboard ownership checks at both
        // irreversible boundaries. No application-specific target is captured.
        switch ForegroundKeyboardSequence.commandV(canPost: canPost, ownsClipboard: { boundary in
            logPasteboardOwnership(lease, on: pasteboard, boundary: boundary)
        }) {
        case .posted: return .commandPosted
        case .unavailable: return .commandNotPosted
        case .actionGuardRefused: return .actionGuardRefused
        case .clipboardLeaseLost: return .clipboardLeaseLost
        }
    }

    private static func wait(_ seconds: TimeInterval) async {
        guard seconds > 0 else { return }
        let nanoseconds = UInt64(seconds * 1_000_000_000)
        try? await Task.sleep(nanoseconds: nanoseconds)
    }

    // MARK: - Verified background exact-input delivery

    /// Electron ignores ordinary process-targeted keyboard events while inactive.
    /// A real background app transition delivers these two private AppKit state
    /// notifications first; the exact two-window Codex probe proved that reproducing
    /// them lets the app acknowledge its saved internal window/editor without becoming
    /// macOS frontmost. Callers still verify the AX window, AX editor, resulting text,
    /// and unchanged frontmost PID before treating any post as delivered.
    @MainActor
    static func beginTargetedInputSession(pid: pid_t) -> Bool {
        guard let keyFocusReturned = makeOtherEvent(
            typeRawValue: 21,
            subtypeRawValue: 0x8000
        ),
        let applicationActivated = makeOtherEvent(
            typeRawValue: NSEvent.EventType.appKitDefined.rawValue,
            subtypeRawValue: 1
        ) else {
            logger.error("Failed to create targeted input activation-state events pid=\(pid, privacy: .public)")
            return false
        }
        keyFocusReturned.postToPid(pid)
        applicationActivated.postToPid(pid)
        return true
    }

    @MainActor
    static func endTargetedInputSession(pid: pid_t) {
        makeOtherEvent(
            typeRawValue: NSEvent.EventType.appKitDefined.rawValue,
            subtypeRawValue: 2
        )?.postToPid(pid)
    }

    @MainActor
    /// Emit bounded Unicode only after FocusLockService has opened and verified one
    /// exact internal activation-state session. This function deliberately does not
    /// begin/end its own nested session; text and any later semantic Send action must
    /// remain bound to the same prepared editor until the caller finishes it.
    static func typeTextIntoPreparedTargetedProcess(
        _ text: String,
        pid: pid_t,
        canPost: @escaping @MainActor () -> Bool,
        canRevalidateContext: @escaping @MainActor () -> Bool
    ) async -> Bool {
        guard !text.isEmpty,
              AXIsProcessTrusted(),
              canPost(),
              canRevalidateContext() else {
            return false
        }

        let source = CGEventSource(stateID: .hidSystemState)
        let utf16 = Array(text.utf16)
        for start in stride(from: 0, to: utf16.count, by: 20) {
            // PID-addressed Unicode follows Electron's current internal editor. Recheck
            // the exact window/editor plus target-not-system-focused boundary before
            // every chunk so a long transcript cannot split into a newer composer.
            guard canPost() else {
                logger.error("Stopped targeted Unicode because the exact session boundary changed pid=\(pid, privacy: .public) utf16Offset=\(start, privacy: .public)")
                return false
            }
            // The full task/document resolver is intentionally less frequent than the
            // fast per-chunk boundary: Chromium history trees can be large. Re-run it
            // every 200 UTF-16 units so context drift cannot persist through long text.
            if start > 0, start.isMultiple(of: 200),
               !canRevalidateContext() {
                logger.error("Stopped targeted Unicode because exact context revalidation failed pid=\(pid, privacy: .public) utf16Offset=\(start, privacy: .public)")
                return false
            }
            let end = min(start + 20, utf16.count)
            let chunk = Array(utf16[start..<end])
            guard let keyDown = CGEvent(
                keyboardEventSource: source,
                virtualKey: 0,
                keyDown: true
            ),
            let keyUp = CGEvent(
                keyboardEventSource: source,
                virtualKey: 0,
                keyDown: false
            ) else {
                logger.error("Failed to create targeted Unicode keyboard events pid=\(pid, privacy: .public)")
                return false
            }

            chunk.withUnsafeBufferPointer { buffer in
                keyDown.keyboardSetUnicodeString(
                    stringLength: buffer.count,
                    unicodeString: buffer.baseAddress
                )
            }
            keyDown.postToPid(pid)
            await wait(0.005)
            keyUp.postToPid(pid)
            await wait(0.005)
        }
        await wait(0.05)
        guard canPost(), canRevalidateContext() else { return false }
        logger.info("Issued targeted Unicode text events pid=\(pid, privacy: .public) utf16Units=\(utf16.count, privacy: .public)")
        return true
    }

    /// Click one exact, action-time-revalidated OpenAI Send control without moving
    /// the system cursor or bringing its app forward.
    ///
    /// This is intentionally smaller than Cua/Trope's general background driver.
    /// FocusLockService already owns and verifies the one internal activation-state
    /// session, so this primitive omits PSN focus-without-raise and every activation,
    /// public PID-post, and HID-tap fallback. All five NSEvent-bridged mouse events are
    /// stamped before the first post. The off-window primer has no semantic target;
    /// the target mouse-down is the sole irreversible Send attempt, and mouse-up is
    /// unconditional cleanup. The caller must verify exact composer clear/reset and
    /// must never follow this with AXPress, Return, or a second click.
    @MainActor
    static func performTargetedOpenAISendClick(
        targetPID: pid_t,
        windowID: CGWindowID,
        targetPoint: CGPoint,
        targetPointInWindow: CGPoint,
        offWindowPoint: CGPoint,
        canPost: @MainActor () -> Bool
    ) async -> AutoSendResult {
        guard AXIsProcessTrusted() else {
            logger.error("Accessibility permission is required for targeted OpenAI Send click")
            return .commandNotPosted
        }
        guard canPost() else {
            logger.error("Refused targeted OpenAI Send click because the exact-input boundary changed targetPid=\(targetPID, privacy: .public)")
            return .actionGuardRefused
        }

        func makeMouseEvent(
            _ type: NSEvent.EventType,
            clickCount: Int
        ) -> CGEvent? {
            NSEvent.mouseEvent(
                with: type,
                location: .zero,
                modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: Int(windowID),
                context: nil,
                eventNumber: 0,
                clickCount: clickCount,
                pressure: 1
            )?.cgEvent
        }

        guard let move = makeMouseEvent(.mouseMoved, clickCount: 0),
              let primerDown = makeMouseEvent(.leftMouseDown, clickCount: 1),
              let primerUp = makeMouseEvent(.leftMouseUp, clickCount: 1),
              let targetDown = makeMouseEvent(.leftMouseDown, clickCount: 1),
              let targetUp = makeMouseEvent(.leftMouseUp, clickCount: 1) else {
            logger.error("Failed to create NSEvent-bridged targeted OpenAI Send click events targetPid=\(targetPID, privacy: .public)")
            return .commandNotPosted
        }

        let clickGroupID = Int64(
            (ProcessInfo.processInfo.systemUptime * 1_000_000)
                .truncatingRemainder(dividingBy: Double(Int32.max))
        )
        let offWindowLocalPoint = CGPoint(x: -2_048, y: -2_048)
        let preparations = [
            SkyLightTargetedMouseEventPost.prepareMouseEvent(
                move,
                targetPID: targetPID,
                windowID: windowID,
                screenPoint: targetPoint,
                windowLocalPoint: targetPointInWindow,
                phase: 2,
                clickState: 0,
                clickGroupID: clickGroupID
            ),
            SkyLightTargetedMouseEventPost.prepareMouseEvent(
                primerDown,
                targetPID: targetPID,
                windowID: windowID,
                screenPoint: offWindowPoint,
                windowLocalPoint: offWindowLocalPoint,
                phase: 1,
                clickState: 1,
                clickGroupID: clickGroupID
            ),
            SkyLightTargetedMouseEventPost.prepareMouseEvent(
                primerUp,
                targetPID: targetPID,
                windowID: windowID,
                screenPoint: offWindowPoint,
                windowLocalPoint: offWindowLocalPoint,
                phase: 2,
                clickState: 1,
                clickGroupID: clickGroupID
            ),
            SkyLightTargetedMouseEventPost.prepareMouseEvent(
                targetDown,
                targetPID: targetPID,
                windowID: windowID,
                screenPoint: targetPoint,
                windowLocalPoint: targetPointInWindow,
                phase: 3,
                clickState: 1,
                clickGroupID: clickGroupID
            ),
            SkyLightTargetedMouseEventPost.prepareMouseEvent(
                targetUp,
                targetPID: targetPID,
                windowID: windowID,
                screenPoint: targetPoint,
                windowLocalPoint: targetPointInWindow,
                phase: 3,
                clickState: 1,
                clickGroupID: clickGroupID
            )
        ]
        guard preparations.allSatisfy({ $0 }), canPost() else {
            logger.error("Targeted OpenAI Send click preparation failed or exact-input boundary changed targetPid=\(targetPID, privacy: .public) bridgeAvailable=\(SkyLightTargetedMouseEventPost.isAvailable, privacy: .public) preparedCount=\(preparations.filter { $0 }.count, privacy: .public)")
            return canPost() ? .commandNotPosted : .actionGuardRefused
        }

        guard SkyLightTargetedMouseEventPost.postPreparedEvent(
            move,
            to: targetPID
        ) else {
            return .commandNotPosted
        }
        await wait(0.015)
        guard canPost(),
              SkyLightTargetedMouseEventPost.postPreparedEvent(
                primerDown,
                to: targetPID
              ) else {
            return canPost() ? .commandNotPosted : .actionGuardRefused
        }
        await wait(0.001)
        _ = SkyLightTargetedMouseEventPost.postPreparedEvent(
            primerUp,
            to: targetPID
        )
        await wait(0.1)

        // The primer is deliberately outside the exact window. Revalidate every
        // saved-input and Send-vs-Stop condition once more before the only target hit.
        guard canPost() else {
            logger.notice("Targeted OpenAI Send click cancelled after off-window primer because its action boundary changed targetPid=\(targetPID, privacy: .public)")
            return .actionGuardRefused
        }
        guard SkyLightTargetedMouseEventPost.postPreparedEvent(
            targetDown,
            to: targetPID
        ) else {
            return .commandNotPosted
        }
        await wait(0.001)
        let boundaryAfterMouseDown = canPost()
        let mouseUpPosted = SkyLightTargetedMouseEventPost.postPreparedEvent(
            targetUp,
            to: targetPID
        )
        if !mouseUpPosted {
            logger.fault("Targeted OpenAI Send mouse-up cleanup failed after posted mouse-down targetPid=\(targetPID, privacy: .public)")
        }
        logger.info("Issued one targeted OpenAI Send click targetPid=\(targetPID, privacy: .public) windowId=\(windowID, privacy: .public) targetX=\(Int(targetPoint.x), privacy: .public) targetY=\(Int(targetPoint.y), privacy: .public) mouseUpPosted=\(mouseUpPosted, privacy: .public) boundaryAfterMouseDown=\(boundaryAfterMouseDown, privacy: .public)")
        return .commandPosted
    }

    @MainActor
    private static func makeOtherEvent(
        typeRawValue: UInt,
        subtypeRawValue: UInt16
    ) -> CGEvent? {
        guard let eventType = NSEvent.EventType(rawValue: typeRawValue) else { return nil }
        return NSEvent.otherEvent(
            with: eventType,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            subtype: Int16(bitPattern: subtypeRawValue),
            data1: 0,
            data2: 0
        )?.cgEvent
    }

    /// Submit one already-verified Telegram composer without activating Telegram.
    /// Telegram ignores the ordinary two-event per-PID Return used by earlier
    /// VoiceInk++ builds. A disposable Saved Messages probe established that its
    /// native composer instead accepts the public CoreGraphics sequence used by
    /// Computer Use: HID-system event source, modifier-state boundary, Return
    /// down/up, then restoration of the live modifier state. This stays Telegram-
    /// only and one-shot; the caller must revalidate exact chat identity immediately
    /// before calling and must verify that the exact composer cleared afterward.
    @MainActor
    static func performTargetedTelegramHIDReturn(
        targetPID: pid_t,
        canPost: @MainActor () -> Bool
    ) -> AutoSendResult {
        guard AXIsProcessTrusted() else {
            logger.error("Accessibility permission is required for targeted Telegram Return")
            return .commandNotPosted
        }
        guard canPost() else {
            logger.error("Refused targeted Telegram Return because the exact chat boundary changed targetPid=\(targetPID, privacy: .public)")
            return .actionGuardRefused
        }
        guard let source = CGEventSource(stateID: .hidSystemState),
              let modifiersBegan = CGEvent(source: source),
              let keyDown = CGEvent(
                  keyboardEventSource: source,
                  virtualKey: 0x24,
                  keyDown: true
              ),
              let keyUp = CGEvent(
                  keyboardEventSource: source,
                  virtualKey: 0x24,
                  keyDown: false
              ),
              let modifiersEnded = CGEvent(source: source) else {
            logger.error("Failed to create targeted Telegram Return sequence targetPid=\(targetPID, privacy: .public)")
            return .commandNotPosted
        }

        modifiersBegan.type = .flagsChanged
        modifiersBegan.flags = []
        keyDown.flags = []
        keyUp.flags = []
        modifiersEnded.type = .flagsChanged
        modifiersEnded.flags = CGEventSource.flagsState(.combinedSessionState)

        modifiersBegan.timestamp = mach_absolute_time()
        modifiersBegan.postToPid(targetPID)
        guard canPost() else {
            // The initial flags event has no Send semantics, but Telegram still needs
            // its modifier state repaired if the exact-chat boundary changed before
            // the sole irreversible Return-down.
            modifiersEnded.timestamp = mach_absolute_time()
            modifiersEnded.postToPid(targetPID)
            logger.notice("Cancelled targeted Telegram Return after modifier setup because the exact chat boundary changed targetPid=\(targetPID, privacy: .public)")
            return .actionGuardRefused
        }

        keyDown.timestamp = mach_absolute_time()
        keyDown.postToPid(targetPID)
        // Once Return-down is posted, key-up and modifier restoration are mandatory
        // cleanup. Never turn a later boundary change into a second Send attempt.
        keyUp.timestamp = mach_absolute_time()
        keyUp.postToPid(targetPID)
        modifiersEnded.timestamp = mach_absolute_time()
        modifiersEnded.postToPid(targetPID)

        let boundaryAfterAction = canPost()
        logger.info("Issued one targeted Telegram HID Return sequence targetPid=\(targetPID, privacy: .public) boundaryAfterAction=\(boundaryAfterAction, privacy: .public)")
        return .commandPosted
    }

    // MARK: - Auto Send Keys

    // Ethan asked for a few ordinary Enters in Codex. Capture only the foreground
    // process and pointer activity, so extra keys never require a draft read or focus change.
    @MainActor
    static func primaryCodexEnterFollowupGuard(for key: AutoSendKey) -> (() -> Bool)? {
        // Both desktop shells use this identity. Ethan's current Codex workspace
        // runs in ChatGPT.app, so the bundle filename cannot be part of the gate.
        guard key == .enter, let app = NSWorkspace.shared.frontmostApplication,
              app.bundleIdentifier == CodexConversationContextPolicy.bundleIdentifier else { return nil }
        let pid = app.processIdentifier
        let clickTypes: [CGEventType] = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        let clickCounts = clickTypes.map { CGEventSource.counterForEventType(.combinedSessionState, eventType: $0) }
        return {
            NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
                && clickTypes.map { CGEventSource.counterForEventType(.combinedSessionState, eventType: $0) } == clickCounts
        }
    }

    /// Follow the original Enter with up to two more complete, ordinary key presses.
    @MainActor
    static func postPrimaryCodexEnterFollowups(
        canPost: () -> Bool,
        wait: (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        emit: (CGEvent) -> Void = { $0.post(tap: .cghidEventTap) }
    ) async -> Int {
        let deadline = ContinuousClock.now + .milliseconds(180)
        var posted = 0
        for _ in 0..<2 {
            guard canPost() else { break }
            do { try await wait(.milliseconds(45)) } catch { break }
            guard !Task.isCancelled, ContinuousClock.now < deadline,
                  ForegroundKeyboardSequence.returnKey(flags: [], canPost: canPost, emit: emit) == .posted
            else { break }
            posted += 1
        }
        return posted
    }

    // This primitive issues exactly one system-keyboard-focused key. That includes a
    // non-activating panel which owns real keyboard focus while another application is
    // still reported frontmost. Callers retain their own continuation policy.
    // Generic editors and terminals never receive the Primary Codex follow-ups.
    @MainActor
    static func performAutoSend(
        _ key: AutoSendKey,
        // Diagnostic only. Primary intentionally owns no PID and omits it;
        // exact Next callers retain their separately proven identity/preflight.
        targetPID: pid_t? = nil,
        method: AutoSendMethod = .cgEvent,
        canPost: @escaping @MainActor () -> Bool
    ) async -> AutoSendResult {
        guard key.isEnabled else {
            logger.error("Refused to auto-send a disabled key")
            return .commandNotPosted
        }
        guard AXIsProcessTrusted() else {
            logger.error("Accessibility permission is required to auto-send Return")
            return .commandNotPosted
        }
        guard canPost() else {
            logger.error("Refused to auto-send Return because the exact input no longer owns system keyboard focus targetPid=\(targetPID ?? -1, privacy: .public)")
            return .actionGuardRefused
        }

        // Re-run the caller's exact-input/continuity boundary at Return-down. This is
        // still one immediate HID action; it adds no settling delay or target mutation.
        return await issueAutoSendKey(
            key,
            method: method,
            preflight: { canPost() }
        )
    }

    @MainActor
    private static func issueAutoSendKey(
        _ key: AutoSendKey,
        method: AutoSendMethod,
        preflight: (() -> Bool)?
    ) async -> AutoSendResult {
        switch method {
        case .systemEvents:
            return await issueAutoSendUsingSystemEvents(key, preflight: preflight)
        case .cgEvent:
            return issueAutoSendUsingCGEvent(key, preflight: preflight)
        }
    }

    @MainActor
    private static func issueAutoSendUsingSystemEvents(
        _ key: AutoSendKey,
        preflight: (() -> Bool)?
    ) async -> AutoSendResult {
        let source: String
        switch key {
        case .none:
            logger.error("Refused to auto-send .none")
            return .commandNotPosted
        case .enter:
            source = "tell application \"System Events\" to key code 36"
        case .shiftEnter:
            source = "tell application \"System Events\" to key code 36 using shift down"
        case .commandEnter:
            source = "tell application \"System Events\" to key code 36 using command down"
        }
        guard preflight?() != false else {
            logger.notice("Cancelled System Events auto-send because the exact-input preflight changed immediately before Return")
            return .actionGuardRefused
        }

        let startedAt = ProcessInfo.processInfo.systemUptime
        logger.info("Bounded System Events auto-send started key=\(key.rawValue, privacy: .public) timeoutSeconds=\(systemEventsAutoSendTimeout, privacy: .public)")
        do {
            // System Events is process-global and can spend the full 120-second
            // Apple Event timeout behind an unrelated Accessibility command. Never
            // run that wait on MainActor: it freezes the recorder HUD and disables
            // the shortcut event tap. The helper is killed at this short deadline,
            // and an indeterminate Return is never retried through another transport.
            _ = try await BoundedAppleScriptRunner.run(
                source: source,
                timeout: systemEventsAutoSendTimeout
            )
        } catch BoundedAppleScriptError.launchFailed {
            // Process.run threw before the helper could issue any Apple Event.
            logger.error("System Events auto-send helper could not start")
            return .commandNotPosted
        } catch {
            let elapsed = ProcessInfo.processInfo.systemUptime - startedAt
            logger.error("Bounded System Events auto-send failed key=\(key.rawValue, privacy: .public) elapsed=\(elapsed, format: .fixed(precision: 3))s error=\(error.localizedDescription, privacy: .public) retry=false")
            // The client can fail after System Events has already received the
            // command. Its error is not permission to try another transport.
            return .dispatchUnconfirmed
        }

        let elapsed = ProcessInfo.processInfo.systemUptime - startedAt
        logger.info("Issued foreground auto-send through bounded System Events key=\(key.rawValue, privacy: .public) elapsed=\(elapsed, format: .fixed(precision: 3))s")
        return .commandPosted
    }

    @MainActor
    private static func issueAutoSendUsingCGEvent(
        _ key: AutoSendKey,
        preflight: (() -> Bool)?
    ) -> AutoSendResult {
        let flags: CGEventFlags
        switch key {
        case .none: return .commandNotPosted
        case .enter: flags = []
        case .shiftEnter: flags = .maskShift
        case .commandEnter: flags = .maskCommand
        }
        // Extraction of the one accepted global HID Return. No artificial hold,
        // retry, app classifier or process targeting is introduced by this helper.
        switch ForegroundKeyboardSequence.returnKey(flags: flags, canPost: { preflight?() != false }) {
        case .posted:
            logger.info("Issued immediate foreground CGEvent auto-send key=\(key.rawValue, privacy: .public)")
            return .commandPosted
        case .actionGuardRefused: return .actionGuardRefused
        case .unavailable, .clipboardLeaseLost: return .commandNotPosted
        }
    }
}
