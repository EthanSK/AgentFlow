"""One observable, listen-only mouse tap. Never posts or consumes input.

Inspector's existing health timer checks this listener against macOS click counts
so a silent disconnect can rearm the same helper. — GPT-6.1 Sol
"""
import Quartz as Q
from typing import Optional


class MouseMonitor:
    def __init__(self, on_event, quartz=Q):
        self.q, self.on_event = quartz, on_event
        self.tap = self.source = None
        self.disabled_count = 0
        self.received_mouse_down_count = self.last_received_mouse_down_count = 0
        self.last_system_mouse_down_count: Optional[int] = None
        self.awaiting_mouse_callback = False

    def start(self) -> bool:
        """Install one listener, leaving failed starts closed for retry. — GPT-6.1 Sol"""
        self.close()
        q = self.q
        mask = sum(1 << kind for kind in (q.kCGEventLeftMouseDown, q.kCGEventLeftMouseUp,
                                         q.kCGEventRightMouseDown, q.kCGEventOtherMouseDown))
        self.tap = q.CGEventTapCreate(q.kCGSessionEventTap, q.kCGTailAppendEventTap,
                                     q.kCGEventTapOptionListenOnly, mask, self.callback, None)
        if self.tap is None:
            return False  # Never prompt for permissions or run a second observer.
        self.source = q.CFMachPortCreateRunLoopSource(None, self.tap, 0)
        if self.source is None:
            self.close()
            return False
        q.CFRunLoopAddSource(q.CFRunLoopGetMain(), self.source, q.kCFRunLoopCommonModes)
        self.enable()
        if not self.enabled():
            self.close()  # A retained failed tap bypassed the existing missing-listener retry backoff. Found and fixed by GPT-6.1 Sol.
            return False
        return True

    def callback(self, proxy, kind, event, context):
        q = self.q
        if self.tap is None:
            return event
        if kind in (q.kCGEventTapDisabledByTimeout, q.kCGEventTapDisabledByUserInput):
            self.disabled_count += 1
            self.on_event(kind, event)  # Cancel work that may have missed input.
            self.enable()
        elif kind in (q.kCGEventLeftMouseDown, q.kCGEventLeftMouseUp,
                      q.kCGEventRightMouseDown, q.kCGEventOtherMouseDown):
            if kind == q.kCGEventLeftMouseDown:
                self.received_mouse_down_count += 1
            self.on_event(kind, event)
        return event  # Listen-only; even a disabled/error case never swallows it.

    def enabled(self) -> bool:
        """Require a valid native connection as well as the enabled flag. — GPT-6.1 Sol"""
        return (self.tap is not None and bool(self.q.CFMachPortIsValid(self.tap))
                and bool(self.q.CGEventTapIsEnabled(self.tap)))

    def clicks_stalled(self) -> bool:
        """Detect missed physical clicks across existing health ticks. — GPT-6.1 Sol"""
        if not self.enabled() or self.last_system_mouse_down_count is None:
            return False
        system_mouse_down_count = self.q.CGEventSourceCounterForEventType(
            self.q.kCGEventSourceStateHIDSystemState, self.q.kCGEventLeftMouseDown)
        callbacks_arrived = self.received_mouse_down_count != self.last_received_mouse_down_count
        counter_reset = system_mouse_down_count < self.last_system_mouse_down_count
        stalled = self.awaiting_mouse_callback and not callbacks_arrived and not counter_reset
        self.awaiting_mouse_callback = (system_mouse_down_count > self.last_system_mouse_down_count
                                        and not callbacks_arrived)  # Confirm on the next health tick so an already-queued callback can arrive. Found and fixed by GPT-6.1 Sol.
        self.last_system_mouse_down_count = system_mouse_down_count
        self.last_received_mouse_down_count = self.received_mouse_down_count
        return stalled

    def enable(self) -> None:
        """Re-enable the tap and begin fresh click-health evidence. — GPT-6.1 Sol"""
        if self.tap is not None and self.q.CFMachPortIsValid(self.tap):
            self.q.CGEventTapEnable(self.tap, True)
            self.last_system_mouse_down_count = self.q.CGEventSourceCounterForEventType(
                self.q.kCGEventSourceStateHIDSystemState, self.q.kCGEventLeftMouseDown)  # Hardware state avoids counting app-targeted synthetic clicks outside the session tap. — GPT-6.1 Sol
            self.last_received_mouse_down_count = self.received_mouse_down_count
            self.awaiting_mouse_callback = False  # Clicks missed before this re-enable cannot diagnose the new connection. Found and fixed by GPT-6.1 Sol.

    def close(self) -> None:
        q = self.q
        if self.source is not None:
            q.CFRunLoopRemoveSource(q.CFRunLoopGetMain(), self.source, q.kCFRunLoopCommonModes)
        if self.tap is not None:
            q.CFMachPortInvalidate(self.tap)
        self.tap = self.source = None
        self.last_system_mouse_down_count = None
        self.awaiting_mouse_callback = False
