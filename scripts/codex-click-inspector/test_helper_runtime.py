"""No live AX reads: pure queues/locks and the inspector's own lifecycle only."""
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import Mock, patch
from types import SimpleNamespace
from Foundation import NSNotification

from helper_runtime import LatestResult, SingleInstance
from launch_agent import configuration
import inspector


class ResultTests(unittest.TestCase):
    def test_no_idle_wakeup(self):
        wake = Mock()
        results = LatestResult(wake)
        self.assertIsNone(results.take())
        wake.assert_not_called()

    def test_completed_results_coalesce_without_growth(self):
        wake = Mock()
        results = LatestResult(wake)
        for number in range(10000):
            results.put(number)
        wake.assert_called_once_with()
        self.assertEqual(results.take(), 9999)
        self.assertIsNone(results.take())
        results.put("next")
        self.assertEqual(wake.call_count, 2)
        self.assertEqual(results.take(), "next")


class InstanceTests(unittest.TestCase):
    def test_second_instance_cannot_become_another_writer(self):
        with tempfile.TemporaryDirectory() as directory:
            first, second = SingleInstance(directory), SingleInstance(directory)
            self.assertTrue(first.acquire())
            self.assertFalse(second.acquire())
            first.publish(True, False)
            self.assertEqual(second.wait_ready(), {"pid": os.getpid(), "ready": True, "visible": False,
                                                   "accessibility": None, "request": None})
            first.close()
            self.assertTrue(second.acquire())
            second.close()

    def test_lock_inode_survives_close(self):
        with tempfile.TemporaryDirectory() as directory:
            instance = SingleInstance(directory)
            instance.acquire()
            inode = instance.path.stat().st_ino
            instance.close()
            self.assertEqual(instance.path.stat().st_ino, inode)
            self.assertFalse(instance.read()["ready"])

    def test_incomplete_start_has_bounded_command_wait(self):
        with tempfile.TemporaryDirectory() as directory:
            instance = SingleInstance(directory)
            self.assertEqual(instance.wait_ready(timeout=0), {})

    def test_demo_and_live_have_independent_locks(self):
        with tempfile.TemporaryDirectory() as directory:
            live, demo = SingleInstance(Path(directory) / "live"), SingleInstance(Path(directory) / "demo")
            self.assertTrue(live.acquire())
            self.assertTrue(demo.acquire())
            live.close()
            demo.close()

    def test_command_reply_has_fresh_service_permission_not_sender_permission(self):
        with tempfile.TemporaryDirectory() as directory:
            instance = SingleInstance(directory)
            instance.acquire()
            instance.publish(True, False, False, "old")
            self.assertEqual(instance.wait_reply("new", timeout=0), {})
            instance.publish(True, False, True, "new")
            self.assertTrue(instance.wait_reply("new")["accessibility"])
            instance.close()


class LifecycleTests(unittest.TestCase):
    def test_only_explicit_command_requests_service_permission(self):
        owner = inspector.Inspector.alloc().init()
        owner.window, owner.reader = None, Mock()
        notification = Mock()
        with patch.object(inspector, "INSTANCE", Mock()):
            notification.userInfo.return_value = {"command": "status", "request": "a"}
            owner.control_(notification)
            owner.reader.request_accessibility.assert_not_called()
            notification.userInfo.return_value = {"command": "request-accessibility", "request": "b"}
            owner.control_(notification)
            owner.reader.request_accessibility.assert_called_once_with()

    def test_close_only_hides_window_and_leaves_worker_running(self):
        owner = inspector.Inspector.alloc().init()
        owner.window, owner.reader = Mock(), None
        owner.window.isVisible.return_value = False
        with patch.object(inspector, "INSTANCE", Mock()) as instance:
            self.assertFalse(owner.windowShouldClose_(owner.window))
            owner.window.orderOut_.assert_called_once_with(None)
            instance.publish.assert_called_once_with(True, False, None, None, runtime=None)

    def test_reconnect_replaces_monitors_and_keeps_claude_disabled(self):
        owner = inspector.Inspector.alloc().init()
        owner.sequence, owner.event_source_revision = 4, 1
        owner.reader, owner.claude_focuser = Mock(), None
        old, first, second, center = Mock(), Mock(), Mock(), Mock()
        owner.monitor, owner.down_monitor = old, None
        with patch.object(inspector, "MouseMonitor", side_effect=[first, second]), \
                patch.object(inspector, "NSDistributedNotificationCenter", Mock(defaultCenter=Mock(return_value=center))), \
                patch.object(inspector, "OPTIONS", SimpleNamespace(demo=False)):
            owner.reconnect_event_sources("wake")
            owner.reconnect_event_sources("session active")
        self.assertEqual(owner.sequence, 6)
        self.assertEqual(owner.event_source_revision, 3)
        self.assertEqual(owner.last_reconnect_reason, "session active")
        self.assertIs(owner.monitor, second)
        self.assertIsNone(owner.down_monitor)
        old.close.assert_called_once()
        first.close.assert_called_once()
        second.close.assert_not_called()
        names = [c.args[1] for c in center.addObserver_selector_name_object_suspensionBehavior_.call_args_list]
        self.assertEqual(names, (["control:"] + ["agentFlowRecordingChanged:"] * 5 + ["typingBoxReturnChanged:"] * 2) * 2)
        owner.reader.create_app.assert_not_called()

    def test_agent_flow_state_turns_the_typing_box_flag_on_and_off(self):
        owner = inspector.Inspector.alloc().init()
        owner.agent_flow_epoch = 0
        owner.typingBoxReturnChanged_(Mock(name=Mock(), **{"name.return_value": inspector.TYPING_BOX_RETURN_ON}))
        self.assertTrue(owner.typing_box_returns_keyboard)
        owner.typingBoxReturnChanged_(Mock(name=Mock(), **{"name.return_value": inspector.TYPING_BOX_RETURN_OFF}))
        self.assertFalse(owner.typing_box_returns_keyboard)

    def test_recording_broadcasts_set_the_recording_flag_and_every_change_advances_the_epoch(self):
        owner = inspector.Inspector.alloc().init()
        owner.agent_flow_recording, owner.agent_flow_epoch, owner.typing_box_returns_keyboard = False, 0, False
        for name, recording in ((inspector.RECORDING_STARTED, True), (inspector.RECORDING_STOPPED, False),
                                (inspector.RECORDING_STARTED, True), (inspector.RECORDING_STOPPED_PRESERVING_PLAYBACK, False)):
            owner.agentFlowRecordingChanged_(Mock(**{"name.return_value": name}))
            self.assertEqual(owner.agent_flow_recording, recording)
        owner.typingBoxReturnChanged_(Mock(**{"name.return_value": inspector.TYPING_BOX_RETURN_ON}))
        self.assertEqual(owner.agent_flow_epoch, 5)

    def test_browser_playback_edges_do_not_change_focus_protection(self):
        owner = inspector.Inspector.alloc().init()
        owner.agent_flow_recording, owner.agent_flow_epoch = False, 0
        for name, marker, recording, epoch in (
            (inspector.RECORDING_STARTED, inspector.BROWSER_PLAYBACK_OBJECT, False, 0),
            (inspector.CAPTURE_STARTED, None, True, 1),
            (inspector.RECORDING_STOPPED, inspector.BROWSER_PLAYBACK_OBJECT, True, 1),
            (inspector.RECORDING_STOPPED_PRESERVING_PLAYBACK, inspector.BROWSER_PLAYBACK_OBJECT, True, 1),
            (inspector.CAPTURE_STOPPED, inspector.PRESERVE_PLAYBACK_OBJECT, False, 2),
        ):
            notification = NSNotification.notificationWithName_object_(name, marker)
            owner.agentFlowRecordingChanged_(notification)
            self.assertEqual(owner.agent_flow_recording, recording)
            self.assertEqual(owner.agent_flow_epoch, epoch)

    def test_agent_flow_launch_resets_the_typing_box_flag_without_reconnecting(self):
        owner = inspector.Inspector.alloc().init()
        owner.typing_box_returns_keyboard = owner.agent_flow_recording = True
        owner.agent_flow_epoch = 3
        launched = Mock()
        launched.name.return_value = inspector.K.NSWorkspaceDidLaunchApplicationNotification
        launched.userInfo.return_value = {inspector.K.NSWorkspaceApplicationKey: Mock(**{
            "bundleIdentifier.return_value": inspector.AGENT_FLOW_BUNDLE_ID})}
        with patch.object(inspector.Inspector, "reconnect_event_sources") as reconnect:
            owner.workspaceChanged_(launched)
        self.assertFalse(owner.typing_box_returns_keyboard)
        self.assertFalse(owner.agent_flow_recording)
        self.assertEqual(owner.agent_flow_epoch, 4)
        reconnect.assert_not_called()

    def test_workspace_wake_session_and_codex_launch_reconnect_only_own_sources(self):
        owner = inspector.Inspector.alloc().init()
        with patch.object(inspector.Inspector, "reconnect_event_sources") as reconnect, \
                patch.object(inspector.Inspector, "publish_state") as publish:
            for name in (inspector.K.NSWorkspaceDidWakeNotification,
                         inspector.K.NSWorkspaceSessionDidBecomeActiveNotification):
                note = Mock(); note.name.return_value = name
                owner.workspaceChanged_(note)
            self.assertEqual([c.args[0] for c in reconnect.call_args_list], ["wake", "session active"])
            note = Mock(); note.name.return_value = inspector.K.NSWorkspaceDidLaunchApplicationNotification
            app = Mock(); note.userInfo.return_value = {inspector.K.NSWorkspaceApplicationKey: app}
            app.bundleURL.return_value.path.return_value = "/Applications/Other.app"
            owner.workspaceChanged_(note)
            self.assertEqual(reconnect.call_count, 2)
            app.bundleURL.return_value.path.return_value = "/Applications/ChatGPT.app"
            owner.workspaceChanged_(note)
            reconnect.assert_called_with("Codex launched")
            self.assertEqual(publish.call_count, 3)

    def test_runtime_status_is_live_and_contains_no_pane_contents(self):
        owner = inspector.Inspector.alloc().init()
        owner.window, owner.reader, owner.thread = None, Mock(), Mock()
        owner.reader.trusted.return_value = True
        owner.thread.is_alive.return_value = True
        owner.monitor, owner.event_source_revision = Mock(), 7
        owner.monitor.enabled.return_value = True
        owner.last_reconnect_reason = "wake"
        owner.paused, owner.focus_inputs, owner.events_seen, owner.codex_clicks = False, True, 12, 4
        with patch.object(inspector, "INSTANCE", Mock()) as instance:
            owner.publish_state("test")
        runtime = instance.publish.call_args.kwargs["runtime"]
        self.assertEqual(runtime, {"event_source_revision": 7, "last_reconnect_reason": "wake",
                                  "monitor_active": True, "worker_alive": True, "paused": False,
                                  "focus_inputs": True, "codex_focus_enabled": True,
                                  "events_seen": 12, "codex_clicks": 4})

    def test_release_spanning_reconnect_never_becomes_a_plain_click(self):
        owner = inspector.Inspector.alloc().init()
        owner.paused, owner.events_seen, owner.sequence = False, 3, 9
        owner.mouse_down_point, owner.pending = None, Mock()
        with patch.object(inspector.K, "NSWorkspace") as workspace:
            owner.clicked(Mock())
        workspace.sharedWorkspace.assert_not_called()
        owner.pending.put_nowait.assert_not_called()
        self.assertEqual((owner.events_seen, owner.sequence), (4, 10))

    def test_claude_click_is_queued_for_the_worker_without_counting_as_codex(self):
        owner = inspector.Inspector.alloc().init()
        owner.paused, owner.events_seen, owner.sequence, owner.window, owner.codex_clicks = False, 0, 1, None, 0
        owner.focus_inputs, owner.claude_click_focuser, owner.pending = True, Mock(), Mock()
        owner.mouse_down_point = SimpleNamespace(x=100.0, y=200.0)
        app = Mock()
        app.bundleIdentifier.return_value, app.processIdentifier.return_value = inspector.CLAUDE_BUNDLE_ID, 7
        app.bundleURL.return_value.path.return_value = "/Applications/Claude.app"
        event = Mock()
        event.clickCount.return_value, event.modifierFlags.return_value = 1, 0
        with patch.object(inspector.K, "NSWorkspace") as workspace, \
                patch.object(inspector.Q, "CGEventGetLocation", return_value=SimpleNamespace(x=101.0, y=200.0)), \
                patch.object(inspector.Q, "CGEventSourceCounterForEventType", return_value=5):
            workspace.sharedWorkspace.return_value.frontmostApplication.return_value = app
            owner.clicked(event)
        request = owner.pending.put_nowait.call_args.args[0]
        self.assertEqual((request[0], request[3], request[5], request[8]), (2, 7, inspector.CLAUDE_BUNDLE_ID, 5))
        self.assertEqual((request[7].click_count, request[7].drag_points, request[7].modifier_held), (1, 1.0, False))
        self.assertEqual(owner.codex_clicks, 0)

    def test_each_click_advances_the_sequence_twice_so_only_the_previous_click_can_prove_the_input(self):
        # Guards the gap rule in process_request against a change in how clicks are counted.
        owner = inspector.Inspector.alloc().init()
        owner.paused, owner.sequence, owner.window, owner.pending, owner.last = False, 10, None, Mock(), None
        owner.events_seen, owner.codex_clicks, owner.focus_inputs, owner.claude_click_focuser = 0, 0, True, None
        codex, other = Mock(), Mock()
        codex.bundleURL.return_value.path.return_value = "/Applications/Codex.app"
        other.bundleURL.return_value.path.return_value = "/Applications/Notes.app"

        def click(app, count):
            event = Mock()
            event.clickCount.return_value, event.modifierFlags.return_value = count, 0
            with patch.object(inspector.K, "NSWorkspace") as workspace, patch.object(inspector, "NSBundle") as bundle, \
                    patch.object(inspector.Q, "CGEventGetLocation", return_value=SimpleNamespace(x=100.0, y=200.0)), \
                    patch.object(inspector.Q, "CGEventSourceCounterForEventType", return_value=0):
                bundle.bundleWithPath_.return_value.infoDictionary.return_value = {}
                workspace.sharedWorkspace.return_value.frontmostApplication.return_value = app
                owner.mouse_down(event)
                owner.clicked(event)
            return owner.sequence

        proof = click(codex, 1)  # The click whose focus proved the pane.
        first, second = click(codex, 1), click(codex, 2)  # A double click.
        self.assertEqual((first - proof, second - proof), (2, 4))
        self.assertEqual(owner.pending.put_nowait.call_args.args[0][0], second)
        self.assertGreaterEqual(proof, second - 2 * 2)  # Still the click just before the gesture.
        click(other, 1)
        drag_release = click(codex, 1)
        self.assertLess(second, drag_release - 2 * 1)  # A click in another app came in between.

    def test_startup_registers_event_driven_recovery_without_starting_claude(self):
        owner = inspector.Inspector.alloc().init()
        workspace_center = Mock()
        with patch.object(inspector, "OPTIONS", SimpleNamespace(demo=False, background=True, show_inspector=False, no_codex_focus=False)), \
                patch.object(inspector, "AXReader"), patch.object(inspector, "PaneInputFocuser"), \
                patch.object(inspector, "ClaudePromptFocuser"), \
                patch.object(inspector, "CLAUDE_FOCUS_ENABLED", False), \
                patch.object(inspector, "LatestResult"), patch.object(inspector.threading, "Thread"), \
                patch.object(inspector, "HealthLog"), \
                patch.object(inspector, "HelperPreferences", return_value=SimpleNamespace(paused=False, focus_inputs=True)), \
                patch.object(inspector, "INSTANCE", SimpleNamespace(directory=Path("/no-real-directory"))), \
                patch.object(inspector.Inspector, "reconnect_event_sources") as reconnect, \
                patch.object(inspector.Inspector, "publish_state"), \
                patch.object(inspector.K, "NSEvent"), \
                patch.object(inspector, "NSTimer"), patch.object(inspector, "NSRunLoop"), \
                patch.object(inspector, "NSProcessInfo"), \
                patch.object(inspector.K, "NSWorkspace") as workspace:
            workspace.sharedWorkspace.return_value.notificationCenter.return_value = workspace_center
            owner.applicationDidFinishLaunching_(None)
        reconnect.assert_called_once_with("startup")
        self.assertIsNone(owner.claude_focuser)
        self.assertIsNotNone(owner.claude_click_focuser)
        self.assertEqual([c.args[2] for c in workspace_center.addObserver_selector_name_object_.call_args_list],
                         [inspector.K.NSWorkspaceDidWakeNotification,
                          inspector.K.NSWorkspaceSessionDidBecomeActiveNotification,
                         inspector.K.NSWorkspaceDidLaunchApplicationNotification,
                         inspector.K.NSWorkspaceDidDeactivateApplicationNotification,
                         inspector.K.NSWorkspaceDidActivateApplicationNotification])

    def test_hidden_results_update_state_without_rendering(self):
        owner = inspector.Inspector.alloc().init()
        owner.window, owner.sequence, owner.paused = None, 4, False
        owner.model, owner.diagnostics = Mock(), Mock()
        owner.completed = LatestResult(Mock())
        result = object()
        owner.completed.put((4, result))
        owner.refresh_(None)
        self.assertIs(owner.last, result)
        owner.diagnostics.append.assert_called_once_with(result, owner.model)

    def test_stale_completion_cannot_overwrite_newer_click(self):
        owner = inspector.Inspector.alloc().init()
        owner.window, owner.sequence, owner.paused, owner.last = None, 5, False, None
        owner.model, owner.diagnostics = Mock(), Mock()
        owner.completed = LatestResult(Mock())
        owner.completed.put((4, object()))
        owner.refresh_(None)
        self.assertIsNone(owner.last)
        owner.diagnostics.append.assert_not_called()

    def test_no_repeating_ui_timer_or_unbounded_result_queue(self):
        source = Path(inspector.__file__).read_text()
        self.assertNotIn('"refresh:", None, True', source)
        self.assertIn('"refresh:", None, False', source)
        self.assertIn("self.pending.get()", source)
        self.assertNotIn("self.completed = queue.Queue", source)

    def test_stale_monitor_callback_cannot_dispatch_after_reconnect(self):
        owner = inspector.Inspector.alloc().init()
        owner.event_source_revision = 3
        with patch.object(inspector.K, "NSEvent") as events:
            owner.mouse_event(2, inspector.Q.kCGEventLeftMouseUp, Mock())
        events.eventWithCGEvent_.assert_not_called()

    def test_interrupted_or_nonleft_gesture_only_cancels_existing_work(self):
        owner = inspector.Inspector.alloc().init()
        owner.sequence, owner.event_source_revision, owner.mouse_down_point = 4, 2, object()
        with patch.object(inspector.K, "NSEvent") as events:
            for kind in (inspector.Q.kCGEventRightMouseDown, inspector.Q.kCGEventOtherMouseDown,
                         inspector.Q.kCGEventTapDisabledByTimeout, inspector.Q.kCGEventTapDisabledByUserInput):
                owner.mouse_event(2, kind, None)
        self.assertEqual(owner.sequence, 8)
        self.assertIsNone(owner.mouse_down_point)
        events.eventWithCGEvent_.assert_not_called()

    def test_disabled_monitor_is_enabled_without_spawning_a_worker(self):
        owner = inspector.Inspector.alloc().init()
        owner.sequence, owner.mouse_down_point = 4, object()
        owner.health = Mock(); owner.health.main_tick.return_value = (None, "health:1")
        owner.callback_error_streak, owner.monitor = 0, Mock()
        owner.monitor.tap = object()
        owner.monitor.clicks_stalled.return_value = False
        owner.monitor.enabled.side_effect = [False, True]
        with patch.object(inspector, "NSDistributedNotificationCenter", Mock()), \
                patch.object(inspector, "OPTIONS", SimpleNamespace(demo=False)), \
                patch.object(inspector.threading, "Thread") as thread:
            owner.healthTick_(None)
        thread.assert_not_called()
        owner.monitor.enable.assert_called_once()
        self.assertEqual(owner.sequence, 5)
        self.assertIsNone(owner.mouse_down_point)

    def test_silent_monitor_reconnects_through_existing_health_tick(self):
        owner = inspector.Inspector.alloc().init()
        owner.health = Mock(); owner.health.main_tick.return_value = (None, "health:1")
        owner.callback_error_streak, owner.monitor = 0, Mock()
        owner.monitor.tap = object()
        owner.monitor.enabled.return_value = True
        owner.monitor.clicks_stalled.return_value = True
        with patch.object(inspector, "NSDistributedNotificationCenter", Mock()), \
                patch.object(inspector, "OPTIONS", SimpleNamespace(demo=False)), \
                patch.object(inspector.Inspector, "reconnect_event_sources") as reconnect, \
                patch.object(inspector.threading, "Thread") as thread:
            owner.healthTick_(None)
        reconnect.assert_called_once_with("mouse clicks stopped arriving")
        thread.assert_not_called()

    def test_missing_monitor_obeys_retry_backoff(self):
        owner = inspector.Inspector.alloc().init()
        owner.health = Mock(); owner.health.main_tick.return_value = (None, "health:1")
        owner.callback_error_streak, owner.monitor, owner.monitor_retry_at = 0, Mock(), 30
        owner.monitor.tap = None
        with patch.object(inspector, "NSDistributedNotificationCenter", Mock()), \
                patch.object(inspector, "OPTIONS", SimpleNamespace(demo=False)), \
                patch.object(inspector.time, "monotonic", return_value=20), \
                patch.object(inspector.Inspector, "reconnect_event_sources") as reconnect:
            owner.healthTick_(None)
            reconnect.assert_not_called()
        with patch.object(inspector, "NSDistributedNotificationCenter", Mock()), \
                patch.object(inspector, "OPTIONS", SimpleNamespace(demo=False)), \
                patch.object(inspector.time, "monotonic", return_value=31), \
                patch.object(inspector.Inspector, "reconnect_event_sources") as reconnect:
            owner.healthTick_(None)
            reconnect.assert_called_once_with("mouse listener unavailable")

    def test_launch_agent_is_hidden_and_only_restarts_failures(self):
        config = configuration("/usr/bin/python3", "/tmp/helper", "/tmp/home")
        self.assertEqual(config["ProgramArguments"][-1], "--background")
        self.assertNotIn("--show-inspector", config["ProgramArguments"])
        self.assertTrue(config["RunAtLoad"])
        self.assertEqual(config["KeepAlive"], {"SuccessfulExit": False})

    def test_launch_agent_keeps_the_configured_runtime_symlink(self):
        with tempfile.TemporaryDirectory() as directory:
            target = Path(directory) / "versioned-python"
            target.touch()
            stable = Path(directory) / "python3"
            stable.symlink_to(target)
            self.assertEqual(configuration(stable, directory, directory)["ProgramArguments"][0], str(stable))

    def test_codex_cutover_is_explicit_in_the_launch_arguments(self):
        with tempfile.TemporaryDirectory() as directory:
            original = configuration("/usr/bin/python3", directory, directory)
            handed_over = configuration("/usr/bin/python3", directory, directory, codex_focus_enabled=False)
            self.assertNotIn("--no-codex-focus", original["ProgramArguments"])
            self.assertEqual(handed_over["ProgramArguments"],
                             original["ProgramArguments"] + ["--no-codex-focus"])
            self.assertEqual({k: v for k, v in original.items() if k != "ProgramArguments"},
                             {k: v for k, v in handed_over.items() if k != "ProgramArguments"})


class CodexOwnershipTests(unittest.TestCase):
    def owner(self):
        owner = inspector.Inspector.alloc().init()
        owner.codex_focus_enabled, owner.paused = False, False
        owner.focus_inputs, owner.sequence, owner.events_seen = True, 10, 0
        owner.mouse_down_point = SimpleNamespace(x=100.0, y=200.0)
        owner.pending, owner.reader, owner.focuser = Mock(), Mock(), Mock()
        return owner

    def test_disabled_codex_click_does_not_enqueue_or_sample_a_pane(self):
        owner = self.owner()
        app = Mock()
        app.bundleURL.return_value.path.return_value = "/Applications/ChatGPT.app"
        with patch.object(inspector.K, "NSWorkspace") as workspace:
            workspace.sharedWorkspace.return_value.frontmostApplication.return_value = app
            owner.clicked(Mock())
        owner.pending.put_nowait.assert_not_called()
        owner.reader.sample.assert_not_called()
        self.assertEqual(owner.sequence, 11)

    def test_disabled_codex_departure_and_return_do_not_enqueue_work(self):
        owner = self.owner()
        app = Mock()
        app.bundleURL.return_value.path.return_value = "/Applications/Codex.app"
        note = Mock()
        note.userInfo.return_value = {inspector.K.NSWorkspaceApplicationKey: app}
        for name in (inspector.K.NSWorkspaceDidDeactivateApplicationNotification,
                     inspector.K.NSWorkspaceDidActivateApplicationNotification):
            note.name.return_value = name
            owner.workspaceChanged_(note)
        owner.pending.put_nowait.assert_not_called()
        self.assertEqual(owner.sequence, 12)

    def test_disabled_codex_drops_already_queued_click_and_app_return(self):
        owner = self.owner()
        click = (10, 100, 200, 42, 0, "ChatGPT.app", "", None, 0)
        for request in (click, inspector.AppFocusRequest(True, 42, "ChatGPT.app", 10, 0),
                        inspector.AppFocusRequest(False, 42, "ChatGPT.app", 10, 0)):
            owner.process_request(request)
        owner.reader.sample.assert_not_called()
        owner.focuser.remember.assert_not_called()
        owner.focuser.restore.assert_not_called()


class AppReturnTests(unittest.TestCase):
    def setUp(self):
        self.buttons = patch.object(inspector.K, "NSEvent",
                                    SimpleNamespace(pressedMouseButtons=Mock(return_value=0)))
        self.buttons.start()
        self.addCleanup(self.buttons.stop)

    def owner(self):
        owner = inspector.Inspector.alloc().init()
        owner.sequence, owner.paused, owner.focus_inputs = 10, False, True
        owner.mouse_down_point = None
        owner.focuser = Mock()
        return owner

    def test_departure_and_return_events_are_queued_on_existing_worker(self):
        import queue
        owner = self.owner()
        owner.pending = queue.Queue(maxsize=2)
        app = Mock()
        app.bundleURL.return_value.path.return_value = "/Applications/ChatGPT.app"
        app.processIdentifier.return_value = 42
        note = Mock()
        note.userInfo.return_value = {inspector.K.NSWorkspaceApplicationKey: app}
        with patch.object(inspector.Inspector, "key_count", return_value=5):
            for name in (inspector.K.NSWorkspaceDidDeactivateApplicationNotification,
                         inspector.K.NSWorkspaceDidActivateApplicationNotification):
                note.name.return_value = name
                owner.workspaceChanged_(note)
            departure, arrival = owner.pending.get_nowait(), owner.pending.get_nowait()
            owner.process_request(departure)
            owner.process_request(arrival)
        owner.focuser.remember.assert_called_once_with(42, "ChatGPT.app")
        owner.focuser.restore.assert_called_once()
        self.assertEqual(arrival.sequence, 12)

    def test_new_click_key_or_pause_cancels_return_without_click_processing(self):
        for sequence, keys, paused in ((11, 5, False), (10, 6, False), (10, 5, True)):
            owner = self.owner()
            owner.sequence, owner.paused = sequence, paused
            with patch.object(inspector.Inspector, "key_count", return_value=keys):
                owner.process_request(inspector.AppFocusRequest(False, 42, "ChatGPT.app", 10, 5))
            owner.focuser.restore.assert_not_called()

    def test_paused_departure_forgets_memory_without_reading_accessibility(self):
        owner = self.owner()
        owner.paused = True
        owner.process_request(inspector.AppFocusRequest(True, 42, "ChatGPT.app", 10, 5))
        owner.focuser.remember.assert_not_called()
        owner.focuser.forget.assert_called_once()

    def test_mouse_activation_does_not_restore_the_previous_input_during_a_press(self):
        for pending_down, buttons in ((object(), 0), (None, 1), (None, 2), (None, 4), (None, 16)):
            with self.subTest(pending_down=pending_down is not None, buttons=buttons):
                owner = self.owner()
                owner.mouse_down_point = pending_down
                with patch.object(inspector.Inspector, "key_count", return_value=5), \
                     patch.object(inspector.K.NSEvent, "pressedMouseButtons", return_value=buttons):
                    owner.process_request(inspector.AppFocusRequest(False, 42, "ChatGPT.app", 10, 5))
                owner.focuser.restore.assert_not_called()
                owner.focuser.forget.assert_called_once()

    def test_press_during_restore_invalidates_its_existing_write_guard(self):
        owner = self.owner()
        checked = []
        def restore(pid, current):
            checked.append(current())
            owner.mouse_down_point = object()
            checked.append(current())
        owner.focuser.restore.side_effect = restore
        with patch.object(inspector.Inspector, "key_count", return_value=5):
            owner.process_request(inspector.AppFocusRequest(False, 42, "ChatGPT.app", 10, 5))
        self.assertEqual(checked, [True, False])

    def test_native_press_during_restore_invalidates_its_existing_write_guard(self):
        owner = self.owner()
        checked = []
        def restore(pid, current):
            checked.append(current())
            with patch.object(inspector.K.NSEvent, "pressedMouseButtons", return_value=1):
                checked.append(current())
        owner.focuser.restore.side_effect = restore
        with patch.object(inspector.Inspector, "key_count", return_value=5):
            owner.process_request(inspector.AppFocusRequest(False, 42, "ChatGPT.app", 10, 5))
        self.assertEqual(checked, [True, False])

if __name__ == "__main__":
    unittest.main()
