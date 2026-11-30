"""Fake Quartz checks; never creates an actual event tap."""
import unittest
from unittest.mock import Mock
from mouse_monitor import MouseMonitor


class MouseMonitorTests(unittest.TestCase):
    def setUp(self):
        self.q = Mock()
        names = ("kCGEventLeftMouseDown", "kCGEventLeftMouseUp", "kCGSessionEventTap",
                 "kCGTailAppendEventTap", "kCGEventTapOptionListenOnly", "kCFRunLoopCommonModes",
                 "kCGEventTapDisabledByTimeout", "kCGEventTapDisabledByUserInput",
                 "kCGEventRightMouseDown", "kCGEventOtherMouseDown")
        for i, name in enumerate(names):
            setattr(self.q, name, i + 1)
        self.q.CGEventTapCreate.return_value = "tap"
        self.q.CFMachPortCreateRunLoopSource.return_value = "source"
        self.q.CGEventTapIsEnabled.return_value = True
        self.q.CFMachPortIsValid.return_value = True
        self.q.CGEventSourceCounterForEventType.return_value = 100
        self.on_event = Mock()
        self.monitor = MouseMonitor(self.on_event, self.q)

    def test_one_listen_only_mouse_tap_and_balanced_cleanup(self):
        self.assertTrue(self.monitor.start())
        args = self.q.CGEventTapCreate.call_args.args
        self.assertEqual(args[2], self.q.kCGEventTapOptionListenOnly)
        self.assertEqual(args[3], sum(1 << k for k in (self.q.kCGEventLeftMouseDown, self.q.kCGEventLeftMouseUp,
                                                      self.q.kCGEventRightMouseDown, self.q.kCGEventOtherMouseDown)))
        self.monitor.close(); self.monitor.close()
        self.q.CFMachPortInvalidate.assert_called_once_with("tap")
        self.q.CFRunLoopRemoveSource.assert_called_once()

    def test_disabled_listener_is_reenabled_without_input_or_focus(self):
        self.monitor.start()
        for kind in (self.q.kCGEventTapDisabledByTimeout, self.q.kCGEventTapDisabledByUserInput):
            self.assertEqual(self.monitor.callback(None, kind, "event", None), "event")
        self.assertEqual(self.monitor.disabled_count, 2)
        self.assertEqual(self.q.CGEventTapEnable.call_count, 3)
        self.assertEqual(self.on_event.call_count, 2)  # Invalidation only, never a click.

    def test_closed_listener_queued_callback_never_dispatches(self):
        self.monitor.start(); self.monitor.close()
        self.monitor.callback(None, self.q.kCGEventLeftMouseUp, "event", None)
        self.on_event.assert_not_called()

    def test_failed_creation_never_prompts_or_installs_another_listener(self):
        self.q.CGEventTapCreate.return_value = None
        self.assertFalse(self.monitor.start())
        self.assertFalse(self.monitor.enabled())
        self.q.CFRunLoopAddSource.assert_not_called()
        self.q.CGEventTapCreate.assert_called_once()

    def test_enabled_but_silent_listener_is_stalled_after_next_health_check(self):
        self.monitor.start()
        self.q.CGEventSourceCounterForEventType.return_value = 101
        self.assertFalse(self.monitor.clicks_stalled())
        self.assertTrue(self.monitor.clicks_stalled())
        self.on_event.assert_not_called()
        self.q.CGEventSourceCounterForEventType.assert_called_with(
            self.q.kCGEventSourceStateHIDSystemState, self.q.kCGEventLeftMouseDown)

    def test_idle_without_system_clicks_is_not_a_stall(self):
        self.monitor.start()
        for _ in range(10):
            self.assertFalse(self.monitor.clicks_stalled())

    def test_delayed_callback_cancels_suspected_stall(self):
        self.monitor.start()
        self.q.CGEventSourceCounterForEventType.return_value = 101
        self.assertFalse(self.monitor.clicks_stalled())
        self.monitor.callback(None, self.q.kCGEventLeftMouseDown, "event", None)
        self.assertFalse(self.monitor.clicks_stalled())
        self.assertFalse(self.monitor.clicks_stalled())
        self.on_event.assert_called_once_with(self.q.kCGEventLeftMouseDown, "event")

    def test_normal_callbacks_keep_monitor_healthy(self):
        self.monitor.start()
        for counter in (101, 105, 110):
            self.q.CGEventSourceCounterForEventType.return_value = counter
            self.monitor.callback(None, self.q.kCGEventLeftMouseDown, "event", None)
            self.assertFalse(self.monitor.clicks_stalled())

    def test_system_counter_reset_does_not_reconnect(self):
        self.monitor.start()
        self.q.CGEventSourceCounterForEventType.return_value = 101
        self.assertFalse(self.monitor.clicks_stalled())
        self.q.CGEventSourceCounterForEventType.return_value = 0
        self.assertFalse(self.monitor.clicks_stalled())
        self.assertFalse(self.monitor.clicks_stalled())

    def test_restart_forgets_pending_click_from_old_monitor(self):
        self.monitor.start()
        self.q.CGEventSourceCounterForEventType.return_value = 101
        self.assertFalse(self.monitor.clicks_stalled())
        self.assertTrue(self.monitor.start())
        self.assertFalse(self.monitor.clicks_stalled())

    def test_reenable_forgets_clicks_missed_while_disabled(self):
        self.monitor.start()
        self.q.CGEventSourceCounterForEventType.return_value = 101
        self.assertFalse(self.monitor.clicks_stalled())
        self.monitor.enable()
        self.assertFalse(self.monitor.clicks_stalled())
        self.assertFalse(self.monitor.clicks_stalled())

    def test_invalid_native_port_is_unhealthy_even_if_tap_claims_enabled(self):
        self.monitor.start()
        self.q.CFMachPortIsValid.return_value = False
        self.assertFalse(self.monitor.enabled())

    def test_failed_enable_closes_monitor_so_existing_backoff_can_retry(self):
        self.q.CGEventTapIsEnabled.return_value = False
        self.assertFalse(self.monitor.start())
        self.assertIsNone(self.monitor.tap)
        self.assertIsNone(self.monitor.source)


if __name__ == "__main__":
    unittest.main()
