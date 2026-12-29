import AppKit
import Foundation
import SwiftUI
import SwiftData
import Testing
@testable import VoiceInkPlusPlus

struct RecorderTypedInputTests {
    @Test @MainActor func shortcutStartExplainsRefusalsWithoutInvertingARecording() async {
        typealias Reason = RecorderUIManager.ShortcutRefusal
        let recording = NewChatRecordingCapture.voice(UUID())
        for toggle in [false, true] {
            let recorder = RecorderUIManager()
            do {
                try await recorder.requestShortcutRecording(toggle: toggle)
                Issue.record("Unconfigured recorder accepted a shortcut")
            } catch { #expect(error as? Reason == .launching) }
            #expect(Reason.check(ready: false, state: .idle, capture: .idle, toggle: toggle, followUp: false) == .launching)
            #expect(Reason.check(ready: true, state: .idle, capture: .idle, toggle: toggle, followUp: false) == nil)
            #expect(Reason.check(ready: true, state: .idle, capture: .unavailable, toggle: toggle, followUp: false) == .busy)
            #expect(Reason.check(ready: true, state: .busy, capture: .unavailable, toggle: toggle, followUp: false) == .busy)
            for (state, reason) in [(RecordingState.starting, Reason.starting), (.recording, .recording), (.paused, .paused)] {
                let block = Reason.check(ready: true, state: state, capture: recording, toggle: toggle, followUp: false)
                #expect(block == (toggle ? nil : reason))
            }
        }
        #expect(Reason.check(ready: true, state: .idle, capture: .unavailable, toggle: true, followUp: true) == nil)
    }

    @Test @MainActor func sendAgentFlowPipelineCannotLeakIntoNewFocusOrReplay() async throws {
        let schema = Schema([Transcription.self, WordReplacement.self, SessionMetric.self])
        let container = try ModelContainer(for: schema,
            configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        let context = ModelContext(container)
        let registry = TranscriptionServiceRegistry(modelProvider: TypingTestModelProvider(),
            modelsDirectory: URL(fileURLWithPath: "/tmp"), modelContext: context)
        let target = CodexRecordingTarget(id: UUID(), name: "Pinned", executable: URL(fileURLWithPath: "/unused"))
        let send = RecordingCodexSend(currentID: target.id)
        let id = UUID()
        let output = TypingTestDelivery()
        var attempts: [CodexRecordingRoute] = [], copies: [String] = []
        let pipeline = TranscriptionPipeline(modelContext: context, serviceRegistry: registry,
            enhancementService: nil, delivery: output, archivePrompt: { _, _ in
                .init(url: URL(fileURLWithPath: "/tmp/fixture-only.html"), rainbowStartIndex: 0)
            }, currentPromptRecipient: {
                .init(bundleID: "com.apple.TextEdit", bundleURL: nil)
            }, copyCompletedText: { copies.append($0); return true })
        for scenario in ["current", "repeat", "new", "raw", "suppressed", "clipboard", "note"] {
            let audio = TypingTestAudioSession()
            audio.completedText = scenario == "note" ? "Note to self, fixture" : "Fixture words"
            let record = Transcription(text: "", duration: 0)
            context.insert(record)
            let url = URL(fileURLWithPath: "/tmp/fixture-\(UUID()).wav")
            let model = NativeAppleModel(name: "unused", displayName: "Unused audio provider",
                description: "Test only", isMultilingualModel: false, supportedLanguages: [:])
            let request: RecordingCodexSend
            switch scenario {
            case "current", "repeat": request = send
            case "new": request = RecordingCodexSend(newChatID: id)
            default: request = RecordingCodexSend(currentID: target.id)
            }
            await pipeline.run(transcription: record, audioURL: url,
                transcriptionConfiguration: .init(mode: nil, model: model, language: "en",
                    isRealtimeEnabled: false, requestContext: .init(language: "en", prompt: nil)),
                jobIdentity: .init(generation: 1, enqueueSequence: 1, recordingSessionID: UUID(),
                    transcriptionID: record.id, audioURL: url),
                formattingConfiguration: { .init(mode: nil, isTextFormattingEnabled: false) },
                session: audio, triggerWordModeSelection: { _ in Issue.record("Mode changed"); return nil },
                enhancementConfiguration: { nil },
                pasteTarget: { .init(destination: .primaryCurrentInput, focusedInput: nil) },
                codexRoute: { scenario == "new" ? .newChat(id) : .chat(target) },
                explicitCodexSend: request,
                deliverCodex: { route, prompt, copy in
                    attempts.append(route)
                    return (copy(prompt), true)
                },
                outputConfiguration: { .init(mode: nil, outputMode: .paste, autoSendKey: .none, customCommand: nil) },
                skipPostProcessing: { scenario == "raw" },
                completionPolicy: { .init(completionDisposition: scenario == "clipboard" ? .clipboardOnly : .normalDelivery,
                                          autoSendDisposition: scenario == "suppressed" ? .suppressOnce : .configured) },
                onStateChange: { _ in }, shouldCancel: { false }, isDeliveryAuthorized: { true },
                onCancel: {}, onDismiss: {}, onTranscriptionFailure: { _ in Issue.record("Unexpected failure") })
            #expect(output.messages.isEmpty)
        }
        #expect(attempts == [.chat(target), .newChat(id)])
        #expect(copies.count == 6)
    }

    @Test @MainActor func contextColorsWaitForRecognizedSpeechNotTypingOrCaptureIntent() throws {
        let session = RecordingSession()
        session.showsRealtimeTranscriptHUD = true
        #expect(session.dimsContextUntilSpeechArrives)
        session.liveRecordingState = .starting
        #expect(session.dimsContextUntilSpeechArrives)
        session.liveRecordingState = .recording
        session.recordLiveSelection(try #require(LiveSelectionReference("Selected context is not speech")))
        session.recordLiveSelection(try #require(LiveSelectionReference(
            screenshotURL: URL(fileURLWithPath: "/tmp/Screenshot-test.png"))))
        session.updateTypedInput("Typed context is not speech")
        session.endTypingRun()
        session.partialTranscript = " \n\t "
        #expect(session.dimsContextUntilSpeechArrives)
        let preserved = session.liveSelectionReferences
        session.partialTranscript = "Recognized speech has arrived"
        #expect(!session.dimsContextUntilSpeechArrives)
        #expect(session.liveSelectionReferences == preserved)
        // A disabled/incomplete realtime stream cannot claim live health from
        // words retained before the complete-WAV fallback took over.
        session.showsRealtimeTranscriptHUD = false
        #expect(session.dimsContextUntilSpeechArrives)
    }

    @Test @MainActor func contextDimmingIsSessionLocalAndDoesNotDimTypingOnlyOrFinishedCards() {
        let waiting = RecordingSession()
        waiting.showsRealtimeTranscriptHUD = true
        let recognized = RecordingSession()
        recognized.showsRealtimeTranscriptHUD = true
        recognized.partialTranscript = "Words from this session only"
        #expect(waiting.dimsContextUntilSpeechArrives)
        #expect(!recognized.dimsContextUntilSpeechArrives)
        waiting.microphoneOff = true
        #expect(!waiting.dimsContextUntilSpeechArrives)
        waiting.microphoneOff = false
        #expect(waiting.dimsContextUntilSpeechArrives)
        for state in [RecordingState.paused, .transcribing, .enhancing, .busy, .idle] {
            waiting.liveRecordingState = state
            #expect(!waiting.dimsContextUntilSpeechArrives)
        }
    }

    @Test @MainActor func bothFloatingLayoutsUseSessionRecognitionContextColors() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        for name in ["MiniRecorderView", "NotchRecorderView"] {
            let source = try String(contentsOf: root.appendingPathComponent("VoiceInk/Views/Recorder/\(name).swift"), encoding: .utf8)
            #expect(source.contains("dimsContextUntilSpeechArrives: stateProvider.dimsContextUntilSpeechArrives"))
        }
    }

    @Test @MainActor func renderedContextChangesFromDimGrayToCyanAndPinkWithoutChangingText() throws {
        let parts: [LiveSelectionReference.PreviewPart] = [
            .selection("ChatGPT — selected context"), .screenshot("Screenshot-test.png")
        ]
        let directory = URL(fileURLWithPath: "/tmp/AgentFlow-422-context-colors", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for waiting in [true, false] {
            let host = NSHostingView(rootView: LiveTranscriptView(text: "",
                dimsContextUntilSpeechArrives: waiting, selectionReferences: [],
                cachedPreviewParts: parts, height: 90, width: 640)
                .frame(width: 640, height: 90).background(Color.black))
            host.frame = NSRect(x: 0, y: 0, width: 640, height: 90)
            host.layoutSubtreeIfNeeded()
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            var colored = 0
            var visible = 0
            var maximumBrightness: CGFloat = 0
            for y in 0..<bitmap.pixelsHigh {
                for x in 0..<bitmap.pixelsWide {
                    guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                    let channels = [color.redComponent, color.greenComponent, color.blueComponent]
                    let high = channels.max()!, low = channels.min()!
                    if high > 0.15 { visible += 1; maximumBrightness = max(maximumBrightness, high) }
                    if high - low > 0.2 { colored += 1 }
                }
            }
            #expect(visible > 100)
            if waiting {
                #expect(colored == 0)
                #expect(maximumBrightness < 0.7)
            } else {
                #expect(colored > 100)
            }
            let image = try #require(bitmap.representation(using: .png, properties: [:]))
            try image.write(to: directory.appendingPathComponent(waiting ? "waiting.png" : "recognized.png"))
        }
    }

    @Test @MainActor func committedTypingUndoPreservesContextAndRedoOrder() {
        let session = RecordingSession()
        session.updateTypedInput("first run")
        session.endTypingRun()
        let first = session.liveSelectionReferences
        let context = LiveSelectionReference("selection remains unchanged")!
        session.recordLiveSelection(context)
        let firstAndContext = session.liveSelectionReferences
        let preservedContext = Array(firstAndContext.dropFirst(first.count))
        session.partialTranscript = "spoken words stay untouched"
        session.updateTypedInput("second run")
        session.endTypingRun()
        let both = session.liveSelectionReferences
        #expect(session.undoCommittedTyping())
        #expect(session.liveSelectionReferences == firstAndContext)
        #expect(session.undoCommittedTyping())
        #expect(session.liveSelectionReferences == preservedContext)
        #expect(session.redoCommittedTyping())
        #expect(session.liveSelectionReferences == firstAndContext)
        #expect(session.redoCommittedTyping())
        #expect(session.liveSelectionReferences == both)
        #expect(session.partialTranscript == "spoken words stay untouched")
        #expect(session.undoCommittedTyping())
        session.updateTypedInput("new edit invalidates redo")
        #expect(!session.redoCommittedTyping())
        #expect(session.liveSelectionReferences == firstAndContext)
        session.phase = .transcribing
        #expect(!session.undoCommittedTyping())
    }

    @Test @MainActor func hostedHUDUndoSurvivesLiveBindingAndNativeEventDispatch() async throws {
        struct HostedDraft: View {
            @ObservedObject var session: RecordingSession
            let recorder: Recorder
            @ObservedObject var assistant: AssistantSession
            var body: some View {
                let height = MiniRecorderLayoutMetrics.contextHeight(
                    parts: session.liveContextPreviewParts, typedText: session.typedInput,
                    width: 640, maxHeight: 300)
                MiniRecorderView(stateProvider: session, liveTranscriptHeight: height,
                    liveTranscriptWidth: 640, maximumContextHeight: 300, recorder: recorder,
                    assistantSession: assistant, onRecordButtonTapped: {}, onCloseTapped: {},
                    onCancelTapped: {}, onAssistantFollowUp: { _ in })
                    .background(RecorderPanelHeightSync(desiredHeight: height + 41,
                        edge: .bottom, scale: 0.85))
            }
        }
        func findEditor(_ view: NSView) -> RecorderTypingTextView? {
            if let editor = view as? RecorderTypingTextView { return editor }
            return view.subviews.lazy.compactMap(findEditor).first
        }
        let session = RecordingSession()
        let panel = MiniRecorderPanel(contentRect: NSRect(x: 100, y: 100, width: 544, height: 102))
        let host = ScaledRecorderHostingView(rootView: AnyView(HostedDraft(session: session,
            recorder: Recorder(), assistant: AssistantSession())), scale: 0.85)
        panel.contentView = host
        panel.orderFrontRegardless()
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(100))
        let editor = try #require(findEditor(host))
        panel.makeKey()
        panel.makeFirstResponder(editor)
        defer { panel.orderOut(nil); panel.close() }
        func key(_ value: String, flags: NSEvent.ModifierFlags = [], code: UInt16 = 0) throws -> NSEvent {
            try #require(NSEvent.keyEvent(with: .keyDown, location: .zero,
                modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: panel.windowNumber, context: nil, characters: value,
                charactersIgnoringModifiers: value.lowercased(), isARepeat: false, keyCode: code))
        }
        let typed = String(repeating: "hello world ", count: 12)
        for letter in typed {
            NSApp.sendEvent(try key(String(letter)))
            try await Task.sleep(for: .milliseconds(15))
        }
        #expect(session.typedInput == typed)
        #expect(findEditor(host) === editor)
        #expect(panel.firstResponder === editor && panel.isKeyWindow)
        #expect(editor.undoManager?.canUndo == true)
        session.partialTranscript = "speech updates must not discard typed history"
        try await Task.sleep(for: .milliseconds(50))
        let before = editor.string
        NSApp.sendEvent(try key("z", flags: .command, code: 6))
        try await Task.sleep(for: .milliseconds(50))
        #expect(editor.string != before)
        #expect(session.typedInput == editor.string)
        NSApp.sendEvent(try key("Z", flags: [.command, .shift], code: 6))
        try await Task.sleep(for: .milliseconds(50))
        #expect(editor.string == before && session.typedInput == before)
        // Bare Enter commits at this point, but remains undoable until delivery.
        NSApp.sendEvent(try key("\r", code: 36))
        try await Task.sleep(for: .milliseconds(50))
        #expect(editor.string.isEmpty && session.typedInput.isEmpty)
        let committed = session.liveSelectionReferences
        #expect(committed.filter(\.isTypedText).count == 1)
        NSApp.sendEvent(try key("z", flags: .command, code: 6))
        try await Task.sleep(for: .milliseconds(50))
        #expect(session.liveSelectionReferences.filter(\.isTypedText).isEmpty)
        NSApp.sendEvent(try key("Z", flags: [.command, .shift], code: 6))
        try await Task.sleep(for: .milliseconds(50))
        #expect(session.liveSelectionReferences == committed)
        #expect(editor.string.isEmpty && session.typedInput.isEmpty)
    }

    @Test @MainActor func floatingPanelsRouteUndoBeforeHostingKeyEquivalents() throws {
        final class ShortcutEatingHost: NSView {
            var calls = 0
            override func performKeyEquivalent(with event: NSEvent) -> Bool {
                calls += 1
                return true
            }
        }
        for panel: NSPanel in [MiniRecorderPanel(contentRect: NSRect(x: 100, y: 100, width: 400, height: 100)),
                              NotchRecorderPanel(contentRect: NSRect(x: 100, y: 100, width: 400, height: 100))] {
            let host = ShortcutEatingHost(frame: panel.contentView!.bounds)
            let editor = RecorderTypingTextView(frame: host.bounds)
            editor.allowsUndo = true
            host.addSubview(editor)
            panel.contentView = host
            panel.orderFrontRegardless()
            panel.makeKey()
            panel.makeFirstResponder(editor)
            defer { panel.orderOut(nil); panel.close() }
            editor.undoManager?.groupsByEvent = false
            editor.undoManager?.beginUndoGrouping()
            editor.insertText("one owned edit", replacementRange: editor.selectedRange())
            editor.undoManager?.endUndoGrouping()
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero,
                modifierFlags: .command, timestamp: 1, windowNumber: panel.windowNumber,
                context: nil, characters: "z", charactersIgnoringModifiers: "z", isARepeat: false, keyCode: 6))
            #expect(panel.performKeyEquivalent(with: event))
            #expect(editor.string.isEmpty && host.calls == 0)
        }
    }

    @Test @MainActor func focusedHUDUndoRedoUsesNativeTypingGroupsAndUpdatesDraft() throws {
        let session = RecordingSession()
        let input = RecorderTypedInput(text: Binding(
            get: { session.typedInput }, set: { session.updateTypedInput($0) }),
            focusRequest: UUID(), onEndEditing: { session.endTypingRun() })
        let coordinator = input.makeCoordinator()
        let panel = MiniRecorderPanel(contentRect: NSRect(x: 100, y: 100, width: 400, height: 80))
        let editor = RecorderTypingTextView(frame: panel.contentView!.bounds)
        editor.isRichText = false
        editor.allowsUndo = true
        editor.delegate = coordinator
        editor.onEndEditing = input.onEndEditing
        var submits = 0
        editor.onSubmit = { submits += 1 }
        panel.contentView = editor
        panel.orderFrontRegardless()
        panel.makeKey()
        panel.makeFirstResponder(editor)
        defer { panel.orderOut(nil); panel.close(); _ = coordinator }
        func key(_ flags: NSEvent.ModifierFlags) throws -> NSEvent {
            try #require(NSEvent.keyEvent(with: .keyDown, location: .zero,
                modifierFlags: flags, timestamp: 1, windowNumber: panel.windowNumber,
                context: nil, characters: flags.contains(.shift) ? "Z" : "z",
                charactersIgnoringModifiers: "z", isARepeat: false, keyCode: 6))
        }
        let undo = try key(.command)
        let redo = try key([.command, .shift])
        let manager = try #require(editor.undoManager)
        // Swift Testing keeps this synchronous fixture in one AppKit event.
        // Supply deterministic event groups here; TextKit still coalesces the
        // individual insertions and registers every real editing operation.
        manager.groupsByEvent = false
        func editGroup(_ edit: () -> Void) {
            manager.beginUndoGrouping()
            edit()
            manager.endUndoGrouping()
        }
        // Native typing coalescing: multiple character edits undo together, not
        // one custom snapshot per keystroke. A separated next word is another
        // edit group, as when moving the caret or using an editing command.
        editGroup {
            for character in "first" { editor.insertText(String(character), replacementRange: editor.selectedRange()) }
        }
        editor.breakUndoCoalescing()
        editGroup {
            for character in " second" { editor.insertText(String(character), replacementRange: editor.selectedRange()) }
        }
        #expect(session.typedInput == "first second")
        #expect(editor.performKeyEquivalent(with: undo))
        #expect(editor.string == "first")
        #expect(session.typedInput == "first")
        editor.keyDown(with: undo) // direct editor dispatch also uses the same route
        #expect(editor.string.isEmpty && session.typedInput.isEmpty)
        #expect(editor.performKeyEquivalent(with: redo))
        #expect(editor.string == "first" && session.typedInput == "first")
        #expect(editor.performKeyEquivalent(with: redo))
        #expect(editor.string == "first second" && session.typedInput == "first second")
        // Also exercise AppKit's real window/key-equivalent dispatch, not just
        // calling the editor hook directly.
        NSApp.sendEvent(undo)
        #expect(editor.string == "first" && session.typedInput == "first")
        NSApp.sendEvent(redo)
        #expect(editor.string == "first second" && session.typedInput == "first second")
        // Selection replacement and deletion must use native ranges/caret too.
        editor.breakUndoCoalescing()
        editor.setSelectedRange(NSRange(location: 6, length: 6))
        editGroup { editor.insertText("changed", replacementRange: editor.selectedRange()) }
        #expect(editor.performKeyEquivalent(with: undo))
        #expect(editor.string == "first second" && session.typedInput == "first second")
        #expect(editor.performKeyEquivalent(with: redo))
        #expect(editor.string == "first changed")
        editor.breakUndoCoalescing()
        editGroup { editor.deleteBackward(nil) }
        #expect(editor.performKeyEquivalent(with: undo))
        #expect(editor.string == "first changed")
        // A new edit after Undo invalidates Redo, like a standard macOS editor.
        editGroup { editor.insertText("!", replacementRange: editor.selectedRange()) }
        let edited = editor.string
        #expect(editor.performKeyEquivalent(with: redo) && editor.string == edited)
        #expect(submits == 0 && session.liveSelectionReferences.isEmpty)
        #expect(session.phase == .recording && panel.firstResponder === editor)
        let mirror = RecorderTypingTextView()
        #expect(mirror.undoManager !== editor.undoManager)
        #expect(mirror.undoManager?.canUndo == false)
        #expect(!mirror.performKeyEquivalent(with: undo))
        for flags: NSEvent.ModifierFlags in [.option, [.command, .option], [.command, .control]] {
            #expect(!editor.performKeyEquivalent(with: try key(flags)))
        }
    }

    @Test @MainActor func committedHUDRunCannotBeResurrectedByUndoOrRedo() throws {
        let session = RecordingSession()
        let input = RecorderTypedInput(text: Binding(
            get: { session.typedInput }, set: { session.updateTypedInput($0) }),
            focusRequest: UUID(), onEndEditing: { session.endTypingRun() })
        let coordinator = input.makeCoordinator()
        let panel = MiniRecorderPanel(contentRect: NSRect(x: 100, y: 100, width: 400, height: 80))
        let editor = RecorderTypingTextView(frame: panel.contentView!.bounds)
        editor.isRichText = false
        editor.allowsUndo = true
        editor.delegate = coordinator
        editor.onEndEditing = input.onEndEditing
        panel.contentView = editor
        panel.orderFrontRegardless()
        panel.makeKey()
        panel.makeFirstResponder(editor)
        defer { panel.orderOut(nil); panel.close(); _ = coordinator }
        editor.insertText("committed once", replacementRange: editor.selectedRange())
        let enter = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero,
            modifierFlags: [], timestamp: 1, windowNumber: panel.windowNumber,
            context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
        editor.keyDown(with: enter)
        #expect(session.liveSelectionReferences.filter(\.isTypedText).count == 1)
        #expect(editor.undoManager?.canUndo == false && editor.undoManager?.canRedo == false)
        editor.insertText("new draft", replacementRange: editor.selectedRange())
        editor.breakUndoCoalescing()
        editor.undoManager?.undo()
        #expect(editor.string.isEmpty && session.typedInput.isEmpty)
        #expect(session.liveSelectionReferences.filter(\.isTypedText).count == 1)
    }

    @Test @MainActor func transcriptDragMovesPanelWithoutBreakingClickOrScroll() async throws {
        @MainActor func dragView(in view: NSView) -> RecorderPanelDragView? {
            if let drag = view as? RecorderPanelDragView { return drag }
            for child in view.subviews {
                if let drag = dragView(in: child) { return drag }
            }
            return nil
        }
        for scale: CGFloat in [0.5, 0.85, 1] {
            let panel = MiniRecorderPanel(contentRect: NSRect(x: 100, y: 100,
                width: 320 * scale, height: 140 * scale))
            let beforePresentationKeyWindow = NSApp.keyWindow
            defer { panel.close() }
            let host = ScaledRecorderHostingView(rootView: AnyView(LiveTranscriptView(
                text: String(repeating: "Long read-only transcript context.\n", count: 100),
                selectionReferences: [], height: 140, width: 320, dragsWindow: true
            ).frame(width: 320, height: 140)), scale: scale)
            panel.contentView = host
            panel.orderFrontRegardless()
            host.layoutSubtreeIfNeeded()
            #expect(NSApp.keyWindow === beforePresentationKeyWindow)
            try await waitForCompletion {
                guard let drag = dragView(in: host), let scroll = drag.enclosingScrollView else { return false }
                return (scroll.documentView?.frame.height ?? 0) > scroll.contentSize.height
            }
            host.layoutSubtreeIfNeeded()
            let originalKeyWindow = NSApp.keyWindow
            let drag = try #require(dragView(in: host))
            let scroll = try #require(drag.enclosingScrollView)
            let point = NSPoint(x: 100 * scale, y: 70 * scale)
            #expect(host.hitTest(point) === drag)
            var clicks = 0
            drag.onClick = { clicks += 1 }
            func mouse(_ type: NSEvent.EventType, offset: CGFloat = 0, count: Int = 1) throws -> NSEvent {
                try #require(NSEvent.mouseEvent(with: type,
                    location: NSPoint(x: point.x + offset, y: point.y), modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                    context: nil, eventNumber: 1, clickCount: count, pressure: 1))
            }
            NSApp.sendEvent(try mouse(.leftMouseDown))
            NSApp.sendEvent(try mouse(.leftMouseUp))
            #expect(clicks == 1 && panel.frame.origin.x == 100)
            NSApp.sendEvent(try mouse(.leftMouseDown))
            NSApp.sendEvent(try mouse(.leftMouseDragged, offset: 30))
            NSApp.sendEvent(try mouse(.leftMouseUp))
            #expect(clicks == 1 && panel.frame.origin.x == 130 && panel.wasDraggedByUser)
            #expect(NSApp.keyWindow === originalKeyWindow)

            // Start in the middle so either wheel direction can prove that the
            // real enclosing preview scroll view received the forwarded event.
            scroll.contentView.scroll(to: NSPoint(x: 0, y: 200))
            scroll.reflectScrolledClipView(scroll.contentView)
            let before = scroll.contentView.bounds.origin.y
            // Begin with AppKit's public window-associated event factory. A fresh
            // CG wheel has windowNumber=0, unlike the events this view receives.
            let wheel = try #require(try mouse(.mouseMoved).cgEvent)
            wheel.type = .scrollWheel
            wheel.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
            wheel.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: 80)
            wheel.setIntegerValueField(.scrollWheelEventFixedPtDeltaAxis1, value: 80 << 16)
            wheel.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: 80)
            let event = try #require(NSEvent(cgEvent: wheel))
            try #require(event.windowNumber == panel.windowNumber)
            // Pump this owned event through AppKit's queue, as a physical wheel
            // arrives, so dispatch has this wheel as the application's current event.
            NSApp.postEvent(event, atStart: true)
            let queued = try #require(NSApp.nextEvent(matching: .scrollWheel,
                until: Date().addingTimeInterval(1), inMode: .default, dequeue: true))
            try #require(queued.windowNumber == panel.windowNumber)
            try #require(NSApp.currentEvent === queued)
            // Exercise the actual hit-tested production receiver's forwarding.
            // Application-level routing of a fabricated wheel is a separate
            // AppKit integration boundary; it was intermittent in the hosted
            // full suite despite the correct window/current-event identity.
            // Do not bypass this override by calling the scroll view directly.
            drag.scrollWheel(with: queued)
            try await waitForCompletion { scroll.contentView.bounds.origin.y != before }
            #expect(scroll.contentView.bounds.origin.y != before,
                "scale=\(scale) window=\(event.windowNumber) location=\(event.locationInWindow) scrollFrame=\(scroll.convert(scroll.bounds, to: nil)) flags=\(event.modifierFlags.rawValue) deltaY=\(event.scrollingDeltaY) deltaX=\(event.scrollingDeltaX) phase=\(event.phase.rawValue) documentHeight=\(scroll.documentView?.frame.height ?? 0)")
            #expect(panel.frame.origin.x == 130 && clicks == 1)

            // Keep the native double click local to the very same read-only
            // area. Neither a drag followed by a click nor a double-click
            // drag may clear a saved position. — GPT-6.3 Astra
            let bounds = CGRect(x: 0, y: 0, width: 1600, height: 950)
            let placement = MiniRecorderPlacement(screenFrame: bounds, visibleFrame: bounds, display: nil)
            panel.placement = placement
            placement.panel = panel
            placement.move(to: panel.frame.origin)
            func press(_ count: Int, moving: Bool = false) throws {
                NSApp.sendEvent(try mouse(.leftMouseDown, count: count))
                if moving { NSApp.sendEvent(try mouse(.leftMouseDragged, offset: 14, count: count)) }
                NSApp.sendEvent(try mouse(.leftMouseUp, count: count))
            }
            try press(2)
            #expect(placement.choice != nil)
            try press(1)
            try press(2, moving: true)
            #expect(placement.choice != nil)
            try press(1)
            #expect(placement.choice != nil)
            let beforeReset = clicks
            try press(2)
            #expect(placement.choice == nil)
            #expect(clicks == beforeReset)
            #expect(NSApp.keyWindow === originalKeyWindow)

            // A tall panel with one short line still has a draggable, resettable
            // read-only area below that line. — GPT-6.3 Astra
            panel.setFrame(NSRect(x: 100, y: 100, width: 320 * scale, height: 140 * scale), display: true)
            let short = ScaledRecorderHostingView(rootView: AnyView(LiveTranscriptView(
                text: "Short preview.", selectionReferences: [], height: 140, width: 320, dragsWindow: true
            ).frame(width: 320, height: 140)), scale: scale)
            panel.contentView = short
            short.layoutSubtreeIfNeeded()
            try await waitForCompletion {
                guard let area = dragView(in: short) else { return false }
                return short.hitTest(point) === area
            }
            let area = try #require(dragView(in: short))
            #expect(short.hitTest(point) === area)
            placement.move(to: panel.frame.origin)
            try press(1)
            #expect(placement.choice != nil)
            try press(2)
            #expect(placement.choice == nil)
            #expect(NSApp.keyWindow === originalKeyWindow)
        }
    }

    @Test @MainActor func widerContextRemainsWithinQuarterScreenAtEveryScale() {
        let long = String(repeating: "A long line of typed or spoken context.\n", count: 200)
        for screen in [CGSize(width: 1024, height: 600), CGSize(width: 1512, height: 900),
                       CGSize(width: 2560, height: 1440)] {
            for scale: CGFloat in [0.5, 0.85, 1] {
                let width = MiniRecorderLayoutMetrics.contextWidth(screenWidth: screen.width, scale: scale)
                #expect((width + 32) * scale <= screen.width)
                #expect(width > 688)
                for controls: CGFloat in [40, 43] {
                    let cap = MiniRecorderLayoutMetrics.contextHeightLimit(
                        screenHeight: screen.height, scale: scale, controlsHeight: controls)
                    for typed in [nil, "", long] as [String?] {
                        let height = MiniRecorderLayoutMetrics.contextHeight(
                            parts: [.speech(long)], typedText: typed, width: width, maxHeight: cap)
                        #expect((height + controls + 1) * scale <= screen.height * 0.25 + 0.01)
                        #expect(height <= cap)
                    }
                }
            }
        }
        #expect(MiniRecorderLayoutMetrics.liveTranscriptFontSize == 18)
    }

    @Test @MainActor func commandEnterSubmitIsOwnedByFocusedEditorAndFlushesText() throws {
        let session = RecordingSession()
        let input = RecorderTypedInput(
            text: Binding(get: { session.typedInput }, set: { session.updateTypedInput($0) }),
            focusRequest: UUID(), onEndEditing: { session.endTypingRun() })
        let coordinator = input.makeCoordinator()
        let panel = MiniRecorderPanel(contentRect: NSRect(x: 100, y: 100, width: 400, height: 80))
        let editor = RecorderTypingTextView(frame: panel.contentView!.bounds)
        editor.isRichText = false
        editor.delegate = coordinator
        editor.onEndEditing = input.onEndEditing
        var submitted: [String] = []
        editor.onSubmit = { submitted.append(session.typedInput) }
        panel.contentView = editor
        panel.orderFrontRegardless()
        panel.makeKey()
        panel.makeFirstResponder(editor)
        defer { panel.orderOut(nil); panel.close() }
        #expect(panel.isKeyWindow && panel.firstResponder === editor)
        func key(_ code: UInt16, flags: NSEvent.ModifierFlags, repeatKey: Bool = false) throws -> NSEvent {
            try #require(NSEvent.keyEvent(with: .keyDown, location: .zero,
                modifierFlags: flags, timestamp: 1, windowNumber: panel.windowNumber,
                context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
                isARepeat: repeatKey, keyCode: code))
        }
        editor.string = "Latest uncommitted edit"
        #expect(editor.performKeyEquivalent(with: try key(36, flags: .command)))
        #expect(submitted == ["Latest uncommitted edit"])
        #expect(editor.performKeyEquivalent(with: try key(36, flags: .command, repeatKey: true)))
        #expect(submitted.count == 1 && !editor.string.contains("\n"))
        editor.keyDown(with: try key(76, flags: [.command, .numericPad]))
        #expect(submitted.count == 2)
        for flags: NSEvent.ModifierFlags in [[], .shift, [.command, .shift], [.command, .option], [.command, .control]] {
            #expect(!RecorderTypingTextView.isSubmitGesture(try key(36, flags: flags)))
        }
        // Command+Return remains finish/send/steer only; it is never a run commit
        // or line break, and neither of those gestures can submit the session.
        for code: UInt16 in [36, 76] {
            #expect(RecorderTypingTextView.isRunCommitGesture(try key(code, flags: [])))
            #expect(RecorderTypingTextView.isRunCommitGesture(try key(code, flags: .numericPad)))
            #expect(RecorderTypingTextView.isLineBreakGesture(try key(code, flags: .shift)))
            for flags: NSEvent.ModifierFlags in [.command, [.command, .shift], .option, .control] {
                #expect(!RecorderTypingTextView.isRunCommitGesture(try key(code, flags: flags)))
                #expect(!RecorderTypingTextView.isLineBreakGesture(try key(code, flags: flags)))
            }
        }
        // Shift+Return keeps one multiline run; nothing is committed or submitted.
        editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
        editor.keyDown(with: try key(36, flags: .shift))
        #expect(editor.string == "Latest uncommitted edit\n" && submitted.count == 2)
        #expect(session.typedInput == "Latest uncommitted edit\n")
        #expect(session.liveSelectionReferences.isEmpty)
        editor.insertText("second line", replacementRange: editor.selectedRange())
        // Bare Return commits this run while recording continues and the editor
        // keeps keyboard focus for the next run.
        editor.keyDown(with: try key(36, flags: []))
        #expect(editor.string.isEmpty && session.typedInput.isEmpty && submitted.count == 2)
        #expect(panel.firstResponder === editor && session.phase == .recording)
        #expect(LiveSelectionReference.interleaving(session.liveSelectionReferences, with: "")
            == "Latest uncommitted edit\nsecond line")
        // Held/repeated Return and a later blur find no run left to commit.
        editor.keyDown(with: try key(36, flags: [], repeatKey: true))
        panel.makeFirstResponder(nil)
        #expect(session.liveSelectionReferences.count == 1)
        _ = editor.performKeyEquivalent(with: try key(36, flags: .command))
        #expect(submitted.count == 2)
    }

    @Test @MainActor func escapeFinishesOnlyTheFocusedHUDEditorAndFlushesLatestTyping() throws {
        let session = RecordingSession()
        let provider: any RecorderStateProvider = session
        let input = RecorderTypedInput(
            text: Binding(get: { session.typedInput }, set: { session.updateTypedInput($0) }),
            focusRequest: UUID(), onEndEditing: { session.endTypingRun() })
        let coordinator = input.makeCoordinator()
        let window = TypingFocusProbeWindow()
        let editor = RecorderTypingTextView()
        window.contentView = editor
        editor.delegate = coordinator
        editor.onFinishWithoutPasting = { provider.finishTypedInputWithoutPasting() }
        var retained: [String] = []
        session.onTypingFinishWithoutPasting = { retained.append(session.typedInput) }
        session.onTypingSubmit = { Issue.record("Esc must never use Command-Enter submission") }
        func key(_ code: UInt16 = 53, flags: NSEvent.ModifierFlags = [], repeatKey: Bool = false) throws -> NSEvent {
            try #require(NSEvent.keyEvent(with: .keyDown, location: .zero,
                modifierFlags: flags, timestamp: 1, windowNumber: window.windowNumber,
                context: nil, characters: code == 49 ? " " : "\u{1b}",
                charactersIgnoringModifiers: code == 49 ? " " : "\u{1b}",
                isARepeat: repeatKey, keyCode: code))
        }
        editor.string = "Keep my last uncommitted words"
        #expect(!RecorderTypingTextView.handleOwnedShortcut(try key(), in: window))
        window.makeKey()
        #expect(window.makeFirstResponder(editor))
        #expect(RecorderTypingTextView.handleOwnedShortcut(try key(), in: window))
        #expect(retained == ["Keep my last uncommitted words"])
        #expect(session.completionDisposition == .clipboardOnly && !session.shouldCancel)
        #expect(session.typingFinishWithoutPastingRequested)
        #expect(editor.performKeyEquivalent(with: try key(repeatKey: true)))
        editor.keyDown(with: try key())
        #expect(retained.count == 1)
        for flags: NSEvent.ModifierFlags in [.command, .option, .control, .shift] {
            #expect(!RecorderTypingTextView.isFinishWithoutPastingGesture(try key(flags: flags)))
        }
        // The space bar remains ordinary typing; it is not the requested Esc.
        #expect(!RecorderTypingTextView.isFinishWithoutPastingGesture(try key(49)))
        #expect(!RecorderTypingTextView.handleOwnedShortcut(try key(49), in: window))
        #expect(window.makeFirstResponder(NSTextView()))
        #expect(!RecorderTypingTextView.handleOwnedShortcut(try key(), in: window))
        #expect(retained.count == 1)
    }

    @Test @MainActor func escapeKeepsIMECompositionAndUnconfiguredEditorsUntouched() throws {
        let window = TypingFocusProbeWindow()
        let editor = RecorderTypingTextView()
        editor.isRichText = false
        window.contentView = editor
        window.makeKey()
        #expect(window.makeFirstResponder(editor))
        let escape = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero,
            modifierFlags: [], timestamp: 1, windowNumber: window.windowNumber,
            context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
            isARepeat: false, keyCode: 53))
        var finishes = 0
        editor.onFinishWithoutPasting = { finishes += 1 }
        editor.setMarkedText("candidate", selectedRange: NSRange(location: 0, length: 9),
            replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(editor.hasMarkedText())
        #expect(!RecorderTypingTextView.handleOwnedShortcut(escape, in: window))
        #expect(finishes == 0) // Esc still belongs to the IME's candidate UI.
        editor.unmarkText()
        #expect(RecorderTypingTextView.handleOwnedShortcut(escape, in: window))
        #expect(finishes == 1)
        editor.onFinishWithoutPasting = nil
        #expect(!RecorderTypingTextView.handleOwnedShortcut(escape, in: window))
        #expect(finishes == 1)
    }

    @Test @MainActor func escapeClipboardFinishWaitsForStartupAndCannotRepeatOrCrossSessions() {
        for state: RecordingState in [.starting, .recording, .paused] {
            let session = RecordingSession()
            session.microphoneOff = true
            session.liveRecordingState = state
            session.updateTypedInput("Preserve this run")
            var finishes = 0
            session.onTypingFinishWithoutPasting = { finishes += 1 }
            session.onTypingSubmit = { Issue.record("Esc must not submit") }
            let provider: any RecorderStateProvider = session
            provider.finishTypedInputWithoutPasting()
            provider.finishTypedInputWithoutPasting()
            #expect(session.completionDisposition == .clipboardOnly)
            #expect(!session.shouldCancel && session.typedInput == "Preserve this run")
            #expect(finishes == (state == .starting ? 0 : 1))
            session.liveRecordingState = .recording
            session.dispatchPendingTypingSubmit()
            session.dispatchPendingTypingSubmit()
            provider.submitTypedInput()
            #expect(finishes == 1)
            let next = RecordingSession()
            next.onTypingFinishWithoutPasting = { finishes += 1 }
            next.dispatchPendingTypingSubmit()
            #expect(!next.typingFinishWithoutPastingRequested && finishes == 1)
        }
        let cancelled = RecordingSession()
        cancelled.microphoneOff = true
        cancelled.liveRecordingState = .starting
        cancelled.onTypingFinishWithoutPasting = { Issue.record("Canceled startup cannot finish later") }
        cancelled.finishTypedInputWithoutPasting()
        cancelled.shouldCancel = true
        cancelled.liveRecordingState = .recording
        cancelled.dispatchPendingTypingSubmit()
    }

    @Test @MainActor func bothFloatingLayoutsWireEscapeToTheSameSessionClipboardFinish() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        for name in ["MiniRecorderView", "NotchRecorderView"] {
            let source = try String(contentsOf: root.appendingPathComponent("VoiceInk/Views/Recorder/\(name).swift"), encoding: .utf8)
            #expect(source.contains("onFinishTypingWithoutPasting: { stateProvider.finishTypedInputWithoutPasting() }"))
        }
        let engine = try String(contentsOf: root.appendingPathComponent("VoiceInk/Transcription/Engine/VoiceInkEngine.swift"), encoding: .utf8)
        #expect(engine.contains("activeRecordingSession === session"))
        #expect(engine.contains("completionDisposition: withoutPasting ? .clipboardOnly : .normalDelivery"))
        #expect(engine.contains("autoSendDisposition: withoutPasting ? .configured : .commandEnterOnce"))
    }

    @Test @MainActor func typingSubmitWaitsForStartupAndCannotRepeatOrCrossSessions() {
        let session = RecordingSession()
        session.microphoneOff = true
        session.liveRecordingState = .starting
        session.updateTypedInput("Fast typing")
        var finishes = 0
        session.onTypingSubmit = { finishes += 1 }
        let provider: any RecorderStateProvider = session
        provider.submitTypedInput()
        provider.submitTypedInput()
        #expect(session.typingSubmitRequested && finishes == 0)
        #expect(session.typedInput == "Fast typing")
        session.liveRecordingState = .recording
        session.dispatchPendingTypingSubmit()
        session.dispatchPendingTypingSubmit()
        provider.submitTypedInput()
        #expect(finishes == 1)
        let next = RecordingSession()
        next.onTypingSubmit = { finishes += 1 }
        next.dispatchPendingTypingSubmit()
        #expect(!next.typingSubmitRequested && finishes == 1)
        let cancelled = RecordingSession()
        cancelled.microphoneOff = true
        cancelled.liveRecordingState = .starting
        cancelled.onTypingSubmit = { finishes += 1 }
        cancelled.submitTypedInput()
        cancelled.shouldCancel = true
        cancelled.liveRecordingState = .recording
        cancelled.dispatchPendingTypingSubmit()
        #expect(finishes == 1)
        let paused = RecordingSession()
        paused.liveRecordingState = .paused
        paused.onTypingSubmit = { finishes += 1 }
        paused.submitTypedInput()
        #expect(finishes == 2)
    }

    @Test func typingSubmitOverridesOnlyPrimaryAutoSend() {
        for route: RecordingPasteDestination in [.primaryCurrentInput, .recordingStart, .focusedDuringTranscription] {
            for key: AutoSendKey in [.none, .enter, .shiftEnter, .commandEnter] {
                #expect(RecordingAutoSendDisposition.commandEnterOnce.resolvedKey(
                    destination: route, configuredKey: key) == (route == .primaryCurrentInput ? .commandEnter : key))
                #expect(RecordingAutoSendDisposition.suppressOnce.resolvedKey(destination: route, configuredKey: key) == .none)
                #expect(RecordingAutoSendDisposition.configured.resolvedKey(destination: route, configuredKey: key) == key)
            }
        }
    }

    @Test @MainActor func voiceToggleAliasWaitsForCleanReleaseInEveryOrder() async throws {
        let recording = ShortcutMonitor()
        let panel = ShortcutMonitor()
        let modes = ShortcutMonitor()
        defer { recording.stop(); panel.stop(); modes.stop() }
        var downs = 0
        var ups = 0
        recording.start(shortcuts: [.secondaryRecording: .modifierOnly(keyCode: nil,
            modifierFlags: [.shift, .option, .command])],
            deferredModifierToggleActions: [.secondaryRecording],
            onKeyDown: { action, _ in #expect(action == .primaryRecording); downs += 1 },
            onKeyUp: { action, _ in #expect(action == .primaryRecording); ups += 1 },
            installSystemEventTap: false)
        panel.start(shortcuts: RecorderPanelShortcutPolicy.shortcuts(
            explicitCancelShortcut: nil, canUseModeShortcuts: true),
            onKeyDown: { _, _ in Issue.record("Panel stole voice") },
            onKeyUp: { _, _ in Issue.record("Panel stole voice") }, installSystemEventTap: false)
        modes.start(shortcuts: [.mode(UUID()): .key(keyCode: 18, modifierFlags: [.control])],
            onKeyDown: { _, _ in Issue.record("Mode stole voice") },
            onKeyUp: { _, _ in Issue.record("Mode stole voice") }, installSystemEventTap: false)
        let orders = [[0,1,2], [0,2,1], [1,0,2], [1,2,0], [2,0,1], [2,1,0]]
        for command: (UInt16, UInt64) in [(55, 0x08), (54, 0x10)] {
            for option: (UInt16, UInt64) in [(58, 0x20), (61, 0x40)] {
                for shift: (UInt16, UInt64) in [(56, 0x02), (60, 0x04)] {
                    let keys = [command, option, shift]
                    for pressOrder in orders {
                        for releaseOrder in orders {
                            let before = downs
                            var held: UInt64 = 0
                            for (index, bit) in (pressOrder + releaseOrder).enumerated() {
                                if index == 3 {
                                    try await Task.sleep(nanoseconds: 1_000_000)
                                    #expect(downs == before) // No prefix dispatch.
                                }
                                let (key, rawBit) = keys[bit]
                                if index < 3 { held |= rawBit } else { held &= ~rawBit }
                                var flags = held
                                if held & 0x18 != 0 { flags |= CGEventFlags.maskCommand.rawValue }
                                if held & 0x60 != 0 { flags |= CGEventFlags.maskAlternate.rawValue }
                                if held & 0x06 != 0 { flags |= CGEventFlags.maskShift.rawValue }
                                let event = try #require(CGEvent(keyboardEventSource: nil,
                                    virtualKey: key, keyDown: true))
                                event.type = .flagsChanged; event.flags = CGEventFlags(rawValue: flags)
                                var consumed = false
                                for monitor in [panel, modes, recording] {
                                    if monitor.handleCGEvent(type: .flagsChanged, event: event) {
                                        #expect(monitor === recording)
                                        consumed = true; break
                                    }
                                }
                                #expect(consumed == (index == 2))
                            }
                            try await Task.sleep(nanoseconds: 1_000_000)
                            #expect(downs == before + 1 && ups == downs)
                        }
                    }
                }
            }
        }
    }

    @Test @MainActor func voiceToggleAliasRejectsTypingPrefixesKeysClicksAndStaleState() async throws {
        let monitor = ShortcutMonitor()
        defer { monitor.stop() }
        var voice = 0
        var typing: [Bool] = []
        func start() {
            monitor.start(shortcuts: [.secondaryRecording: .modifierOnly(keyCode: nil,
                modifierFlags: [.shift, .option, .command])],
                deferredModifierToggleActions: [.secondaryRecording],
                onKeyDown: { _, _ in voice += 1 }, onKeyUp: { _, _ in },
                onTypingStart: { typing.append($0) }, installSystemEventTap: false)
        }
        start()
        func send(_ key: UInt16, _ held: UInt64, type: CGEventType = .flagsChanged) throws {
            var flags = held
            if held & 0x18 != 0 { flags |= CGEventFlags.maskCommand.rawValue }
            if held & 0x60 != 0 { flags |= CGEventFlags.maskAlternate.rawValue }
            if held & 0x06 != 0 { flags |= CGEventFlags.maskShift.rawValue }
            if held & 0x01 != 0 { flags |= CGEventFlags.maskControl.rawValue }
            let event = try #require(CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: true))
            event.type = type; event.flags = CGEventFlags(rawValue: flags)
            let consumed = monitor.handleCGEvent(type: type, event: event)
            if held == 0 || type == .leftMouseDown { #expect(!consumed) }
        }
        let four: [(UInt16, UInt64)] = [(55,0x08),(58,0x20),(54,0x10),(61,0x40)]
        var orders: [[Int]] = []
        for a in 0..<4 { for b in 0..<4 where b != a {
            for c in 0..<4 where c != a && c != b {
                for d in 0..<4 where d != a && d != b && d != c {
                    orders.append([a,b,c,d])
                }
            }
        } }
        for order in orders {
            var held: UInt64 = 0x02
            try send(56, held)
            for index in order { let (key, bit) = four[index]; held |= bit; try send(key, held) }
            for index in order { let (key, bit) = four[index]; held &= ~bit; try send(key, held) }
            try send(56, 0)
            try await Task.sleep(nanoseconds: 1_000_000)
            #expect(voice == 0)
        }
        #expect(typing == Array(repeating: true, count: orders.count))
        for interruption: CGEventType in [.keyDown, .leftMouseDown] {
            try send(55, 0x08); try send(58, 0x28); try send(56, 0x2a)
            try send(0, 0x2a, type: interruption)
            try send(56, 0x28); try send(58, 0x08); try send(55, 0)
        }
        try send(55, 0x08); try send(58, 0x28); try send(56, 0x2a)
        // A refresh/reset cannot commit an old partially held gesture.
        start()
        try send(56, 0x28); try send(58, 0x08); try send(55, 0)
        try await Task.sleep(nanoseconds: 1_000_000)
        #expect(voice == 0)
        // A normal click with no modifiers must not poison the next clean tap.
        try send(0, 0, type: .leftMouseDown)
        try send(55, 0x08); try send(58, 0x28); try send(56, 0x2a)
        try send(56, 0x28); try send(58, 0x08); try send(55, 0)
        try await Task.sleep(nanoseconds: 1_000_000)
        #expect(voice == 1)
    }

    @Test @MainActor func voiceToggleAliasUsesPrimaryLifecycleAfterTypingAndVoiceStarts() async throws {
        let monitor = ShortcutMonitor()
        defer { monitor.stop() }
        var state: RecordingState = .recording // A session begun by another control.
        var starts = 0
        var finishes: [RecordingPasteDestination] = []
        let handler = RecordingShortcutModeHandler(
            canHandleShortcutAction: { true }, isRecorderVisible: { state != .idle },
            recordingState: { state },
            toggleRecorderPanel: { _, route in finishes.append(route); state = .idle },
            cancelRecording: {}, reserveRecordingStart: { UUID() },
            startReservedRecording: { _, _ in starts += 1; state = .recording }
        )
        defer { handler.reset() }
        monitor.start(shortcuts: [.secondaryRecording: .modifierOnly(keyCode: nil,
            modifierFlags: [.shift, .option, .command])],
            deferredModifierToggleActions: [.secondaryRecording],
            onKeyDown: { action, time in
                Task { @MainActor in await handler.handleKeyDown(action: action,
                    eventTime: time, mode: .toggle) }
            }, onKeyUp: { action, time in
                Task { @MainActor in await handler.handleKeyUp(action: action,
                    eventTime: time, mode: .toggle) }
            }, installSystemEventTap: false)
        func tap() throws {
            for (key, raw): (UInt16, UInt64) in [(55,0x100008),(58,0x180028),
                (56,0x1a002a),(56,0x180028),(58,0x100008),(55,0)] {
                let event = try #require(CGEvent(keyboardEventSource: nil,
                    virtualKey: key, keyDown: true))
                event.type = .flagsChanged; event.flags = CGEventFlags(rawValue: raw)
                _ = monitor.handleCGEvent(type: .flagsChanged, event: event)
            }
        }
        try tap()
        try await waitForCompletion { state == .idle && finishes.count == 1 }
        #expect(state == .idle && finishes == [.primaryCurrentInput])
        try tap()
        try await waitForCompletion { state == .recording && starts == 1 }
        #expect(state == .recording && starts == 1)
        // The original Primary can finish the alias-started session too.
        // Keep this distinct test press outside the real 90 ms duplicate window
        // without making fixture correctness depend on scheduler wall time.
        let now = ProcessInfo.processInfo.systemUptime + 0.1
        await handler.handleKeyDown(action: .primaryRecording, eventTime: now, mode: .toggle)
        await handler.handleKeyUp(action: .primaryRecording, eventTime: now, mode: .toggle)
        try await waitForCompletion { state == .idle && finishes.count == 2 }
        #expect(state == .idle && finishes == [.primaryCurrentInput, .primaryCurrentInput])
    }

    @Test @MainActor func typingChordFinishesThroughVisiblePanelAndModeMonitors() async throws {
        // Replay real CGEvents through the production tap handler, in the same
        // head-insert order as macOS. Build 355's panel monitor swallowed the
        // second chord before the recording monitor's callback could run.
        let recording = ShortcutMonitor()
        let panel = ShortcutMonitor()
        let modes = ShortcutMonitor()
        defer { recording.stop(); panel.stop(); modes.stop() }
        var state: RecordingState = .idle
        var starts = 0
        var finishes: [RecordingPasteDestination] = []
        var clipboardFinishes = 0
        var callbacks = 0
        var completedCallbacks = 0
        let handler = RecordingShortcutModeHandler(
            canHandleShortcutAction: { true }, isRecorderVisible: { state != .idle },
            recordingState: { state },
            toggleRecorderPanel: { _, route in finishes.append(route); state = .idle },
            finishRecordingToClipboard: { _ in clipboardFinishes += 1; state = .idle; return true },
            cancelRecording: {}, reserveRecordingStart: { UUID() },
            startReservedRecording: { _, _ in starts += 1; state = .recording }
        )
        recording.start(shortcuts: [.primaryRecording: .modifierOnly(keyCode: nil,
            modifierFlags: [.shift, .control, .option])],
            onKeyDown: { _, _ in }, onKeyUp: { _, _ in },
            onTypingStart: { clipboardOnly in
                callbacks += 1
                Task { @MainActor in
                    await handler.handleTypingToggle(clipboardOnly: clipboardOnly) { _ in }
                    completedCallbacks += 1
                }
            }, installSystemEventTap: false)
        panel.start(shortcuts: RecorderPanelShortcutPolicy.shortcuts(
            explicitCancelShortcut: nil, canUseModeShortcuts: true),
            onKeyDown: { _, _ in }, onKeyUp: { _, _ in }, installSystemEventTap: false)
        modes.start(shortcuts: [.mode(UUID()): .key(keyCode: 18, modifierFlags: [.control])],
            onKeyDown: { _, _ in }, onKeyUp: { _, _ in }, installSystemEventTap: false)
        func chord(through monitors: [ShortcutMonitor], rightFirst: Bool = false,
                   shift: Bool = false) async throws {
            let expectedCompletion = completedCallbacks + 1
            let keys: [(UInt16, UInt64)] = rightFirst
                ? [(54, 0x10), (61, 0x40), (55, 0x08), (58, 0x20)]
                : [(55, 0x08), (58, 0x20), (54, 0x10), (61, 0x40)]
            var held: UInt64 = 0
            for (index, keyAndBit) in (keys + keys).enumerated() {
                let (key, bit) = keyAndBit
                if index < 4 { held |= bit } else { held &= ~bit }
                var flags = held
                if held & 0x18 != 0 { flags |= CGEventFlags.maskCommand.rawValue }
                if held & 0x60 != 0 { flags |= CGEventFlags.maskAlternate.rawValue }
                if shift { flags |= CGEventFlags.maskShift.rawValue }
                let shouldConsume = index == 3
                let event = try #require(CGEvent(keyboardEventSource: nil,
                    virtualKey: key, keyDown: true))
                event.type = .flagsChanged
                event.flags = CGEventFlags(rawValue: flags)
                var consumed = false
                for monitor in monitors {
                    if monitor.handleCGEvent(type: .flagsChanged, event: event) {
                        #expect(monitor === recording)
                        consumed = true
                        break
                    }
                }
                #expect(consumed == shouldConsume)
            }
            // Drain the actual tap-to-main-queue-to-handler handoff.
            try await waitForCompletion { completedCallbacks == expectedCompletion }
        }
        try await chord(through: [modes, recording])
        #expect(state == .recording && starts == 1 && callbacks == 1)
        try await chord(through: [panel, modes, recording])
        #expect(state == .idle && finishes == [.primaryCurrentInput] && callbacks == 2)
        try await chord(through: [modes, recording], rightFirst: true)
        state = .paused
        try await chord(through: [panel, modes, recording], rightFirst: true)
        #expect(starts == 2 && finishes == [.primaryCurrentInput, .primaryCurrentInput])
        #expect(callbacks == 4)
        for active: RecordingState in [.recording, .paused] {
            state = active
            try await chord(through: [panel, modes, recording], shift: true)
            #expect(state == .idle)
        }
        #expect(clipboardFinishes == 2 && finishes.count == 2 && starts == 2)
        try await chord(through: [panel, modes, recording], shift: true)
        #expect(state == .idle && clipboardFinishes == 2 && starts == 2)
        handler.reset()
    }

    @Test @MainActor func scaledHUDControlsReceiveClicksAtEverySupportedSize() async throws {
        // Use the real controls and actual AppKit event dispatch, not AXPress or
        // action closures called by the test. The old ancestor-bounds transform
        // painted the buttons at these points but clicks missed at 0.5 and 0.85.
        for scale: CGFloat in [0.5, 0.85, 1] {
            var stopped = 0
            var cancelled = 0
            var micStates: [Bool] = []
            var pauseStates: [RecordingState] = []
            let session = RecordingSession()
            session.partialTranscript = "Keep every spoken word"
            session.updateTypedInput("Keep keyboard words too")
            let sessionID = session.id
            session.onPauseToggle = {
                session.liveRecordingState = session.liveRecordingState == .paused ? .recording : .paused
                pauseStates.append(session.liveRecordingState)
            }
            session.microphoneOff = true
            session.onMicrophoneToggle = {
                session.microphoneOff.toggle()
                micStates.append(session.microphoneOff)
            }
            // The old fifth Unfocus control was removed at Ethan's request.
            // Keep real click regression coverage for all remaining controls.
            let panel = MiniRecorderPanel(contentRect: NSRect(x: 100, y: 100,
                width: 320 * scale, height: 100 * scale))
            let originalKeyWindow = NSApp.keyWindow
            defer { panel.close(); session.onMicrophoneToggle = nil; session.onPauseToggle = nil }
            let host = ScaledRecorderHostingView(rootView: AnyView(
                HStack(spacing: 0) {
                    RecorderRecordButton(recordingState: .recording, action: { stopped += 1 })
                        .frame(width: 80, height: 40)
                    RecorderCancelButton(action: { cancelled += 1 }).frame(width: 80, height: 40)
                    RecorderMicrophoneButton(stateProvider: session).frame(width: 80, height: 40)
                    RecorderPauseButton(stateProvider: session).frame(width: 80, height: 40)
                }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            ), scale: scale)
            panel.contentView = host
            panel.orderFrontRegardless()
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(150))
            host.layoutSubtreeIfNeeded()
            @MainActor func click(_ x: CGFloat) async throws {
                let point = NSPoint(x: x * scale, y: 20 * scale)
                let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: point,
                    modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
                let up = try #require(NSEvent.mouseEvent(with: .leftMouseUp, location: point,
                    modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime + 0.05,
                    windowNumber: panel.windowNumber, context: nil, eventNumber: 2, clickCount: 1, pressure: 0))
                #expect(host.hitTest(point)?.acceptsFirstMouse(for: down) == true)
                // Match the Stop edge fixture below. Queue exactly one release,
                // then yield to AppKit within the existing 100 ms click budget.
                NSApp.postEvent(up, atStart: false)
                NSApp.sendEvent(down)
                try await Task.sleep(for: .milliseconds(100))
            }
            try await click(40); try await click(120); try await click(200)
            #expect(micStates == [false], "First microphone click at scale \(scale)")
            try await click(200)
            #expect(stopped == 1 && cancelled == 1)
            #expect(micStates == [false, true], "Second microphone click at scale \(scale)")
            #expect(RecorderPauseButton(stateProvider: session).symbolName == "pause.fill")
            try await click(280)
            #expect(RecorderPauseButton(stateProvider: session).symbolName == "play.fill")
            #expect(RecorderPauseButton(stateProvider: session).actionTitle == String(localized: "Resume recording"))
            try await click(280)
            #expect(RecorderPauseButton(stateProvider: session).symbolName == "pause.fill")
            #expect(pauseStates == [.paused, .recording])
            #expect(session.id == sessionID && session.phase == .recording)
            #expect(session.partialTranscript == "Keep every spoken word")
            #expect(session.typedInput == "Keep keyboard words too")
            #expect(NSApp.keyWindow === originalKeyWindow)
            #expect(host.bounds.size == host.frame.size)
        }
    }

    @Test @MainActor func stopControlAcceptsEdgeClicksAtEveryHUDScaleWithoutTakingCancelClicks() async throws {
        // Dispatch real mouse events around Stop's small painted face, including
        // after the host resizes. No microphone or recorder lifecycle is started.
        // A larger click target must retain the gap and Cancel's own action. — GPT-6.1 Sol
        for scale: CGFloat in [0.5, 0.85, 1] {
            let cases: [(RecordingState, Bool, Bool)] = [
                (.recording, false, false), (.paused, false, false),
                (.recording, true, false), (.paused, true, false),
                (.starting, false, false), (.starting, false, true), (.starting, true, true),
                (.transcribing, false, false), (.enhancing, false, false), (.busy, false, false)
            ]
            for (state, finishRequested, canStopDuringStartup) in cases {
                var stopped = 0
                var cancelled = 0
                let acceptsStop = (state.isRecordingOrPaused || canStopDuringStartup) && !finishRequested
                let originalKeyWindow = NSApp.keyWindow
                let panel = MiniRecorderPanel(contentRect: NSRect(x: 100, y: 100,
                    width: 90 * scale, height: 40 * scale))
                defer { panel.close() }
                let host = ScaledRecorderHostingView(rootView: AnyView(
                    HStack(spacing: 6) {
                        RecorderRecordButton(recordingState: state, action: { stopped += 1 },
                            finishRequested: finishRequested, canStopDuringStartup: canStopDuringStartup)
                            .frame(width: 31, height: 40)
                        RecorderCancelButton(action: { cancelled += 1 })
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                ), scale: scale)
                panel.contentView = host
                panel.orderFrontRegardless()
                host.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .milliseconds(150))
                host.layoutSubtreeIfNeeded()
                func click(_ point: NSPoint) async throws {
                    let location = NSPoint(x: point.x * scale, y: point.y * scale)
                    let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: location,
                        modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
                    let up = try #require(NSEvent.mouseEvent(with: .leftMouseUp, location: location,
                        modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime + 0.05,
                        windowNumber: panel.windowNumber, context: nil, eventNumber: 2, clickCount: 1, pressure: 0))
                    // One queued release lets AppKit finish synchronous tracking. A real
                    // main-actor yield then delivers events and the resized SwiftUI frame;
                    // do not dispatch that same mouse-up twice. Same100ms fixture budget.
                    // This changes no live Stop handling or app timing. — GPT-6.1 Sol
                    NSApp.postEvent(up, atStart: false)
                    NSApp.sendEvent(down)
                    try await Task.sleep(for: .milliseconds(100))
                }
                let offsets: [NSPoint] = [
                    .zero, NSPoint(x: -14, y: 0), NSPoint(x: 14, y: 0),
                    NSPoint(x: 0, y: -14), NSPoint(x: 0, y: 14),
                    NSPoint(x: -14, y: -14), NSPoint(x: -14, y: 14),
                    NSPoint(x: 14, y: -14), NSPoint(x: 14, y: 14)
                ]
                let testedOffsets = acceptsStop ? offsets : [offsets[0], offsets[8]]
                for (index, offset) in testedOffsets.enumerated() {
                    if index == 4 {
                        panel.setContentSize(NSSize(width: 110 * scale, height: 100 * scale))
                        host.layoutSubtreeIfNeeded()
                        try await Task.sleep(for: .milliseconds(50))
                    }
                    let previousStops = stopped
                    try await click(NSPoint(x: 15.5 + offset.x, y: 20 + offset.y))
                    #expect(stopped == previousStops + (acceptsStop ? 1 : 0),
                        "Stop missed offset \(offset), scale \(scale), state \(state)")
                    #expect(cancelled == 0)
                }
                try await click(NSPoint(x: 34, y: 20))
                #expect(stopped == (acceptsStop ? offsets.count : 0) && cancelled == 0)
                try await click(NSPoint(x: 47.5, y: 20))
                #expect(stopped == (acceptsStop ? offsets.count : 0) && cancelled == 1)
                #expect(NSApp.keyWindow === originalKeyWindow)
            }
        }
    }

    @Test @MainActor func bothHUDLayoutsRenderPauseAndResumeWithoutClipping() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("agentflow-hud-pause-405")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let recorder = Recorder()
        let assistant = AssistantSession()
        let presentations: [(name: String, state: RecordingState, finishRequested: Bool)] = [
            ("recording", .recording, false), ("paused", .paused, false),
            ("finishing", .recording, true), ("transcribing", .transcribing, true)
        ]
        for presentation in presentations {
            let paused = presentation.state == .paused
            let session = RecordingSession()
            session.liveRecordingState = presentation.state
            session.partialTranscript = "Every spoken word remains here while capture pauses and resumes."
            session.microphoneOff = true
            if presentation.finishRequested { session.acknowledgeCaptureFinish() }
            if presentation.state == .transcribing { session.phase = .transcribing }
            #expect(session.recordingState == presentation.state)
            for style in ["mini", "notch"] {
                let view: AnyView
                if style == "mini" {
                    view = AnyView(MiniRecorderView(stateProvider: session,
                        liveTranscriptHeight: 120, liveTranscriptWidth: 900, recorder: recorder,
                        assistantSession: assistant, onRecordButtonTapped: {}, onCloseTapped: {},
                        onCancelTapped: {}, onAssistantFollowUp: { _ in }))
                } else {
                    view = AnyView(NotchRecorderView(stateProvider: session, recorder: recorder,
                        assistantSession: assistant, notchWidth: 180, notchHeight: 32,
                        liveTranscriptHeight: 120, liveTranscriptWidth: 900,
                        onRecordButtonTapped: {}, onCloseTapped: {}, onCancelTapped: {},
                        onAssistantFollowUp: { _ in }))
                }
                let host = NSHostingView(rootView: view.frame(width: 940, height: 190).background(.black))
                host.frame = NSRect(x: 0, y: 0, width: 940, height: 190)
                host.layoutSubtreeIfNeeded()
                RunLoop.current.run(until: Date().addingTimeInterval(0.2))
                host.layoutSubtreeIfNeeded()
                let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: bitmap)
                let png = try #require(bitmap.representation(using: .png, properties: [:]))
                let path = directory.appendingPathComponent("\(style)-\(presentation.name).png")
                try png.write(to: path)
                print("HUD_LAYOUT_FIXTURE \(path.path)")
                #expect(RecorderPauseButton(stateProvider: session).symbolName == (paused ? "play.fill" : "pause.fill"))
            }
        }
    }

    @Test @MainActor func hudPauseRejectsTransitionCancelledAndFinishedCards() {
        let session = RecordingSession()
        let provider: any RecorderStateProvider = session
        var requests = 0
        session.onPauseToggle = { requests += 1 }
        provider.togglePause()
        session.liveRecordingState = .paused
        provider.togglePause()
        #expect(requests == 2)
        session.microphoneTransitionPending = true
        provider.togglePause()
        session.finishMicrophoneTransition()
        session.shouldCancel = true
        provider.togglePause()
        session.shouldCancel = false
        for phase: RecordingSession.Phase in [.transcribing, .delivering, .done] {
            session.phase = phase
            provider.togglePause()
        }
        session.phase = .recording
        session.liveRecordingState = .starting
        provider.togglePause()
        #expect(requests == 2)
    }

    @Test @MainActor func cachedHUDPreviewKeepsFullSelectionsAndRefreshesAfterEveryEdit() throws {
        let session = RecordingSession()
        session.partialTranscript = "first spoken words"
        let massiveSelection = "SELECTION START " + String(repeating: "private selected body ", count: 10_000) + "SELECTION END"
        session.recordLiveSelection(try #require(LiveSelectionReference(massiveSelection)))
        let provider: any RecorderStateProvider = session
        let first = provider.liveContextPreviewParts
        #expect(first == LiveSelectionReference.previewParts(provider.liveContextPreviewReferences,
                                                             with: session.partialTranscript))
        for _ in 0..<100 { #expect(provider.liveContextPreviewParts == first) }
        #expect(!first.contains { part in
            if case .selection(let text) = part { return text.contains("private selected body private selected body") }
            return false
        })
        let full = LiveSelectionReference.interleaving(session.liveSelectionReferencesForRecovery,
                                                       with: session.partialTranscript, includeTiming: true)
        #expect(full.contains(massiveSelection))
        session.partialTranscript += " and later speech"
        #expect(provider.liveContextPreviewParts != first)
        session.updateTypedInput("keyboard words stay in the editor")
        let whileTyping = provider.liveContextPreviewParts
        #expect(!whileTyping.contains(.speech("keyboard words stay in the editor")))
        session.endTypingRun()
        #expect(provider.liveContextPreviewParts.contains(.speech("keyboard words stay in the editor")))
        session.recordLiveSelection(try #require(LiveSelectionReference("new highlight")))
        #expect(provider.liveContextPreviewParts != whileTyping)
        #expect(session.liveSelectionReferencesForRecovery.filter(\.isSelection).count == 2)
        session.microphoneOff = false
        session.recordSpeechActivity("first spoken words and revised later speech", at: Date())
        session.partialTranscript = "first spoken words and revised later speech"
        let duringSpeech = provider.liveContextPreviewParts
        session.flushSpeechTiming()
        #expect(provider.liveContextPreviewParts == duringSpeech)
        let retry = RecordingSession()
        retry.phase = .transcribing
        _ = retry.liveContextPreviewParts
        retry.restoreLiveContextForRetry(session.liveSelectionReferencesForRecovery)
        #expect(!retry.liveContextPreviewReferences.isEmpty)
        #expect(LiveSelectionReference.interleaving(retry.liveSelectionReferencesForRecovery,
            with: session.partialTranscript, includeTiming: true).contains(massiveSelection))
    }

    @Test func bothHUDStylesPauseTheSameSessionAndCancelUndecidedStops() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        func source(_ path: String) throws -> String {
            try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
        }
        for style in ["Mini", "Notch"] {
            let view = try source("VoiceInk/Views/Recorder/\(style)RecorderView.swift")
            #expect(view.contains("if stateProvider.recordingState.isRecordingOrPaused && !stateProvider.captureFinishRequested {\n                        RecorderPauseButton(stateProvider: stateProvider)"))
        }
        let engine = try source("VoiceInk/Transcription/Engine/VoiceInkEngine.swift")
        let start = try #require(engine.range(of: "    func toggleRecordingPauseFromHUD("))
        let end = try #require(engine.range(of: "    /// Toggles capture", range: start.upperBound..<engine.endIndex))
        let body = engine[start.lowerBound..<end.lowerBound]
        #expect(body.contains("activeRecordingSession === session"))
        #expect(body.contains("session.phase == .recording"))
        #expect(body.contains("!session.microphoneTransitionPending"))
        #expect(body.contains("onHUDPauseRequested?()"))
        #expect(body.contains("await toggleRecordingPause()"))
        #expect(!body.contains("stopRecording") && !body.contains("toggleMicrophone") && !body.contains("deliver"))
        #expect(engine.contains("await self.toggleRecordingPauseFromHUD(session)"))
        let shortcuts = try source("VoiceInk/Shortcuts/RecordingShortcutManager.swift")
        #expect(shortcuts.contains("engine.onHUDPauseRequested = { [weak shortcutModeHandler] in\n            shortcutModeHandler?.cancelPendingPrimaryDecisions()"))
        let components = try source("VoiceInk/Views/Recorder/RecorderComponents.swift")
        let viewStart = try #require(components.range(of: "struct LiveTranscriptView:"))
        let viewEnd = try #require(components.range(of: "struct RecorderPauseButton", range: viewStart.upperBound..<components.endIndex))
        let transcriptView = String(components[viewStart.lowerBound..<viewEnd.lowerBound])
        #expect(transcriptView.components(separatedBy: "LiveSelectionReference.previewParts(").count == 2)
        #expect(transcriptView.contains("previewText(parts)") && transcriptView.contains(".onChange(of: parts)"))
        #expect(transcriptView.contains("cachedPreviewParts ?? LiveSelectionReference.previewParts"))
        for style in ["Mini", "Notch"] {
            #expect(try source("VoiceInk/Views/Recorder/\(style)RecorderView.swift")
                .contains("cachedPreviewParts: stateProvider.liveContextPreviewParts"))
        }
        #expect(try source("VoiceInk/Views/Recorder/RecorderStackView.swift")
            .components(separatedBy: "LiveSelectionReference.previewParts(").count == 1)
    }

    @Test @MainActor func protocolTypedInputWitnessRetainsTextAndTiming() {
        let session = RecordingSession()
        let provider: any RecorderStateProvider = session
        provider.updateTypedInput("Text through the production HUD interface")
        #expect(session.typedInput == "Text through the production HUD interface")
        // Still editable: no timeline position yet, but durably recoverable.
        #expect(session.liveSelectionReferences.isEmpty)
        let recovered = LiveSelectionReference.interleaving(session.liveSelectionReferencesForRecovery,
            with: "", includeTiming: true)
        #expect(recovered.contains("Text through the production HUD interface\n\n</typed_text>"))
        // The HUD's end callback commits through the same protocol witness.
        provider.endTypingRun()
        #expect(session.liveSelectionReferences.count == 1 && session.typedInput.isEmpty)
        let timed = LiveSelectionReference.interleaving(session.liveSelectionReferences,
            with: "", includeTiming: true)
        #expect(timed.contains("<typed_text start_at=\"") && timed.contains(" end_at=\""))
        #expect(timed.contains("Text through the production HUD interface\n\n</typed_text>"))
        session.endLiveSelectionCapture()
        #expect(session.liveSelectionReferences.count == 1)
    }

    @Test @MainActor func typedOnlyProductionPipelineCompletesWithoutCallingAudioAndDeliversOnce() async throws {
        for (text, raw, disposition) in [
            ("Typed words\nand another line", true, RecordingAutoSendDisposition.configured),
            ("", true, .configured),
            ("Submit typed words", false, .commandEnterOnce),
            ("Raw never submits", true, .commandEnterOnce),
            ("", false, .commandEnterOnce)
        ] {
            let schema = Schema([Transcription.self, WordReplacement.self, SessionMetric.self])
            let container = try ModelContainer(for: schema,
                configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
            let context = ModelContext(container)
            let modelProvider = TypingTestModelProvider()
            let registry = TranscriptionServiceRegistry(modelProvider: modelProvider,
                modelsDirectory: URL(fileURLWithPath: "/tmp"), modelContext: context)
            let output = TypingTestDelivery()
            let audio = TypingTestAudioSession()
            var archivedPrompts: [String] = []
            let pipeline = TranscriptionPipeline(modelContext: context, serviceRegistry: registry,
                enhancementService: nil, delivery: output, archivePrompt: { text, _ in
                    archivedPrompts.append(text)
                    return .init(url: URL(fileURLWithPath: "/tmp/test-prompt.md"), rainbowStartIndex: 0)
                }, currentPromptRecipient: {
                    .init(bundleID: "com.openai.codex", bundleURL: URL(fileURLWithPath: "/Applications/Codex.app"))
                })
            let recording = RecordingSession()
            let provider: any RecorderStateProvider = recording
            provider.updateTypedInput(text)
            recording.endLiveSelectionCapture()
            recording.autoSendDisposition = disposition
            let record = Transcription(text: "", duration: 0)
            context.insert(record)
            let url = URL(fileURLWithPath: "/tmp/agentflow-typed-only-\(UUID()).wav")
            let model = NativeAppleModel(name: "unused", displayName: "Unused audio provider",
                description: "Test only", isMultilingualModel: false, supportedLanguages: [:])
            var failures: [String] = []
            await pipeline.run(transcription: record, audioURL: url,
                transcriptionConfiguration: .init(mode: nil, model: model, language: "en",
                    isRealtimeEnabled: false, requestContext: .init(language: "en", prompt: nil)),
                jobIdentity: .init(generation: 1, enqueueSequence: 1, recordingSessionID: recording.id,
                    transcriptionID: record.id, audioURL: url),
                formattingConfiguration: { .init(mode: nil, isTextFormattingEnabled: false) },
                session: audio, hasCapturedAudio: false,
                enhancementConfiguration: { nil },
                liveSelectionReferences: { recording.liveSelectionReferences },
                pasteTarget: { .init(destination: .primaryCurrentInput, focusedInput: nil) },
                outputConfiguration: { .init(mode: nil, outputMode: .paste, autoSendKey: .none, customCommand: nil) },
                // Raw output makes this deterministic regardless of the test host's frontmost app.
                skipPostProcessing: { raw },
                completionPolicy: { .init(completionDisposition: .normalDelivery,
                    autoSendDisposition: recording.autoSendDisposition) },
                onStateChange: { _ in }, shouldCancel: { false }, isDeliveryAuthorized: { true },
                onCancel: {}, onDismiss: {}, onTranscriptionFailure: { failures.append($0) })
            #expect(audio.transcriptionCalls == 0)
            #expect(failures.isEmpty)
            #expect(record.transcriptionStatus == TranscriptionStatus.completed.rawValue)
            #expect(output.messages.count == (text.isEmpty ? 0 : 1))
            if raw { #expect(output.messages == (text.isEmpty ? [] : [text])) }
            #expect(output.keys == (text.isEmpty ? [] : [raw ? .none : .commandEnter]))
            #expect(output.capturedAudioFlags == (text.isEmpty ? [] : [false]))
            #expect(output.routes.allSatisfy { $0 == .primaryCurrentInput })
            #expect(archivedPrompts.count == (text.isEmpty ? 0 : 1))
            if !text.isEmpty { #expect(archivedPrompts[0].contains(text)) }
            if !raw && !text.isEmpty {
                #expect(output.messages[0].contains("[full prompt]("))
                #expect(output.messages[0] == "Submit typed words\n\n"
                    + AgentFlowPromptPreview.fullPromptPointer(target: "/tmp/test-prompt.md"))
                #expect(output.messages[0].contains("[\(AgentFlowPromptPreview.fullPromptLinkLabel)]"))
                #expect(!output.messages[0].contains("start_at"))
                #expect(record.text.contains("start_at"))
                #expect(!record.text.contains("[full prompt]"))
            }
            if raw { #expect(record.text == text) }
        }
    }
    @Test func personalNotePrefixIsAnchoredAndToleratesBoundedVariants() {
        for text in ["Note to self: remember this", "  NOTE-TO-SELF, next time", "Not to self remember",
                     "Notes two self", "Note too cell", "Note to myself", "Note to slef",
                     "Note to sefl", "Noat to shelf", "note2self: draft", "notetoself draft"] {
            #expect(NoteToSelfPrefix.matches(text))
        }
        for text in ["", "note", "note to", "I said note to self", "Please note to self",
                     "Note to seller", "Note to send", "Note to selfish people", "Note for self",
                     "Not to tell anyone", "This selection says note to self", "notetomyselfish"] {
            #expect(!NoteToSelfPrefix.matches(text))
        }
    }

    @Test func spokenBackspaceRemovesWordsInOrderAndPreservesOrdinaryText() {
        for (speech, expected) in [
            ("One two backspace three", "One three"),
            ("One two three BACKSPACE, backspace. four", "One four"),
            ("Backspace backspace hello", "hello"),
            ("One backspace backspace", ""),
            ("Hello café, backspace 世界!", "Hello 世界!"),
            ("Keep\nwrong backspace right.", "Keep\nright."),
            ("say literal backspace", "say backspace"),
            ("say literal backspace backspace", "say"),
            ("backspaces and backspace-like stay", "backspaces and backspace-like stay"),
            ("  untouched\nformatting  ", "  untouched\nformatting  ")
        ] {
            #expect(SpokenBackspace.apply(speech).text == expected)
        }
    }

    @Test func spokenBackspaceKeepsContextAmongSurvivingSpeech() throws {
        let selection = try #require(LiveSelectionReference("Quoted backspace stays literal"))
            .anchored(after: "One two")
        let typed = try #require(LiveSelectionReference(typedText: "Typed backspace stays literal"))
            .anchored(after: "One two backspace three")
        let edits = SpokenBackspace.apply("One two backspace three backspace four")
        let references = [selection, typed].map { $0.reanchored(after: edits) }
        #expect(edits.text == "One four")
        #expect(references.map(\.spokenWordCount) == [1, 1])
        let sections = LiveSelectionReference.compactPromptSections(references, with: edits.text)
        #expect(sections.map(\.tag) == ["speech", "selection", "typed_text", "speech"])
        #expect(sections.first?.text == "One" && sections.last?.text == "four")
        #expect(sections[1].text.contains("Quoted backspace stays literal"))
        #expect(sections[2].text == "Typed backspace stays literal")
    }

    @Test @MainActor func spokenBackspaceHUDRecomputesRevisionsWithoutMutatingProviderEvidence() {
        let recording = RecordingSession()
        recording.partialTranscript = "One two backspace"
        #expect(recording.liveContextPreviewParts == [.speech("One")])
        #expect(recording.partialTranscript == "One two backspace")
        recording.partialTranscript = "One two backspace three"
        #expect(recording.liveContextPreviewParts == [.speech("One three")])
        recording.partialTranscript = "One two three"
        #expect(recording.liveContextPreviewParts == [.speech("One two three")])
        recording.partialTranscript = "One two backspace"
        recording.skipPostProcessing = true
        #expect(recording.liveContextPreviewParts == [.speech("One two backspace")])
        recording.skipPostProcessing = false
        #expect(recording.liveContextPreviewParts == [.speech("One")])
    }

    @Test @MainActor func spokenBackspaceProductionPipelinePreservesRoutesRawModeAndTypedWords() async throws {
        for destination in [RecordingPasteDestination.primaryCurrentInput, .recordingStart, .focusedDuringTranscription] {
            for raw in [false, true] {
                for speech in ["One two backspace three", "backspace backspace"] {
                    let schema = Schema([Transcription.self, WordReplacement.self, SessionMetric.self])
                    let container = try ModelContainer(for: schema,
                        configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
                    let context = ModelContext(container)
                    let registry = TranscriptionServiceRegistry(modelProvider: TypingTestModelProvider(),
                        modelsDirectory: URL(fileURLWithPath: "/tmp"), modelContext: context)
                    let output = TypingTestDelivery()
                    let audio = TypingTestAudioSession()
                    audio.completedText = speech
                    let mode = ModeConfig(name: "Backspace fixture", isAIEnhancementEnabled: false,
                        isTextFormattingEnabled: false, outputMode: .paste, autoSendKey: .enter)
                    let typed = try #require(LiveSelectionReference(typedText: "Typed backspace"))
                        .anchored(after: "One two")
                    let references = speech.hasPrefix("One") ? [typed] : []
                    let expectedSpeech = raw ? speech : (speech.hasPrefix("One") ? "One three" : "")
                    let expectedReferences = references.isEmpty ? [] : [typed.anchored(after: raw ? "One two" : "One")]
                    let expected = LiveSelectionReference.interleaving(expectedReferences, with: expectedSpeech)
                    var archived: [String] = [], triggerInputs: [String] = [], failures: [String] = []
                    let pipeline = TranscriptionPipeline(modelContext: context, serviceRegistry: registry,
                        enhancementService: nil, delivery: output, archivePrompt: { text, _ in
                            archived.append(text)
                            return .init(url: URL(fileURLWithPath: "/tmp/backspace-test.md"), rainbowStartIndex: 0)
                        }, currentPromptRecipient: { .init(bundleID: "com.apple.TextEdit", bundleURL: nil) })
                    let record = Transcription(text: "", duration: 0)
                    context.insert(record)
                    let url = URL(fileURLWithPath: "/tmp/backspace-\(UUID()).wav")
                    let model = NativeAppleModel(name: "unused", displayName: "Test", description: "Fixture",
                        isMultilingualModel: false, supportedLanguages: [:])
                    await pipeline.run(transcription: record, audioURL: url,
                        transcriptionConfiguration: .init(mode: mode, model: model, language: "en",
                            isRealtimeEnabled: false, requestContext: .init(language: "en", prompt: nil)),
                        jobIdentity: .init(generation: 1, enqueueSequence: 1, recordingSessionID: UUID(),
                            transcriptionID: record.id, audioURL: url),
                        formattingConfiguration: { .init(mode: mode, isTextFormattingEnabled: false) },
                        session: audio, triggerWordModeSelection: { triggerInputs.append($0); return nil },
                        enhancementConfiguration: { nil }, liveSelectionReferences: { references },
                        pasteTarget: { .init(destination: destination, focusedInput: nil, mode: mode) },
                        outputConfiguration: { .init(mode: mode, outputMode: .paste, autoSendKey: .enter, customCommand: nil) },
                        skipPostProcessing: { raw }, onStateChange: { _ in }, shouldCancel: { false },
                        isDeliveryAuthorized: { true }, onCancel: {}, onDismiss: {},
                        onTranscriptionFailure: { failures.append($0) })
                    #expect(failures.isEmpty)
                    #expect(output.messages == (expected.isEmpty ? [] : [expected]))
                    #expect(output.routes == (expected.isEmpty ? [] : [destination]))
                    #expect(output.keys == (expected.isEmpty ? [] : [raw ? .none : .enter]))
                    #expect(triggerInputs == (raw ? [] : [expectedSpeech]))
                    #expect(archived.allSatisfy { !$0.contains("two backspace three") || raw })
                }
            }
        }
    }

    @Test @MainActor func personalNoteProductionPipelineUsesRawNoSendAcrossRoutesAndModes() async throws {
        for destination in [RecordingPasteDestination.primaryCurrentInput, .recordingStart, .focusedDuringTranscription] {
            for outputMode in [ModeOutputMode.paste, .respond, .customCommand] {
                let schema = Schema([Transcription.self, WordReplacement.self, SessionMetric.self])
                let container = try ModelContainer(for: schema,
                    configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
                let context = ModelContext(container)
                let registry = TranscriptionServiceRegistry(modelProvider: TypingTestModelProvider(),
                    modelsDirectory: URL(fileURLWithPath: "/tmp"), modelContext: context)
                let output = TypingTestDelivery()
                let enhancement = TypingTestEnhancement(modelContext: context, result: "must never replace the note")
                let audio = TypingTestAudioSession()
                let speech = "Note to self: keep this draft.\nDo not send it."
                audio.completedText = speech
                let mode = ModeConfig(name: "Note fixture", isAIEnhancementEnabled: true,
                    isTextFormattingEnabled: true, outputMode: outputMode, autoSendKey: .enter,
                    isStyledContextEnabled: true)
                let typed = try #require(LiveSelectionReference(typedText: "Additional typed words"))
                    .anchored(after: speech)
                let references = [try #require(LiveSelectionReference("Selected context must not be pasted")), typed,
                    try #require(LiveSelectionReference(screenshotURL: URL(fileURLWithPath: "/tmp/note-fixture.png")))]
                let expected = LiveSelectionReference.interleaving([typed], with: speech,
                    includeTiming: false, includeReadablePreview: false)
                var archived: [String] = [], triggers = 0, noteDetections = 0
                let pipeline = TranscriptionPipeline(modelContext: context, serviceRegistry: registry,
                    enhancementService: enhancement, delivery: output, archivePrompt: { text, _ in
                        archived.append(text); return .init(url: URL(fileURLWithPath: "/tmp/note-test.md"), rainbowStartIndex: 0)
                    }, currentPromptRecipient: {
                        .init(bundleID: "com.openai.codex", bundleURL: URL(fileURLWithPath: "/Applications/Codex.app"))
                    })
                let record = Transcription(text: "", duration: 0)
                context.insert(record)
                let url = URL(fileURLWithPath: "/tmp/note-\(UUID()).wav")
                let model = NativeAppleModel(name: "unused", displayName: "Test", description: "Fixture",
                    isMultilingualModel: false, supportedLanguages: [:])
                await pipeline.run(transcription: record, audioURL: url,
                    transcriptionConfiguration: .init(mode: mode, model: model, language: "en",
                        isRealtimeEnabled: false, requestContext: .init(language: "en", prompt: nil)),
                    jobIdentity: .init(generation: 1, enqueueSequence: 1, recordingSessionID: UUID(),
                        transcriptionID: record.id, audioURL: url),
                    formattingConfiguration: { .init(mode: mode, isTextFormattingEnabled: true) },
                    session: audio, triggerWordModeSelection: { _ in triggers += 1; return "must not run" },
                    enhancementConfiguration: { .init(mode: mode, isEnabled: true, prompt: nil,
                        provider: nil, modelName: nil) },
                    liveSelectionReferences: { references },
                    pasteTarget: { .init(destination: destination, focusedInput: nil, mode: mode) },
                    outputConfiguration: { .init(mode: mode, outputMode: outputMode, autoSendKey: .enter, customCommand: nil) },
                    onPersonalNoteDetected: { noteDetections += 1 },
                    completionPolicy: { .init(completionDisposition: .normalDelivery, autoSendDisposition: .commandEnterOnce) },
                    onStateChange: { _ in }, shouldCancel: { false }, isDeliveryAuthorized: { true },
                    onCancel: {}, onDismiss: {}, onTranscriptionFailure: { Issue.record("Unexpected failure: \($0)") })
                #expect(triggers == 0 && enhancement.inputs.isEmpty)
                #expect(noteDetections == 1)
                #expect(output.messages == [expected] && output.keys == [.none])
                #expect(output.outputModes == [.paste] && output.skipFlags == [true])
                #expect(output.routes == [destination])
                #expect(record.text == expected && record.enhancedText == nil && archived == [expected])
            }
        }
    }

    @Test @MainActor func productionPipelineArchivesTypedRunsWhereTheyWereCommitted() async throws {
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        let recording = RecordingSession()
        let provider: any RecorderStateProvider = recording
        func hear(_ text: String, _ offset: TimeInterval) {
            recording.recordSpeechActivity(text, at: t.addingTimeInterval(offset))
            recording.partialTranscript = text
        }
        hear("Speech before typing", 0)
        recording.updateTypedInput("typed during speech", at: t.addingTimeInterval(1))
        hear("Speech before typing and while typing", 2)
        provider.endTypingRun() // Enter commits here, after speech already shown
        hear("Speech before typing and while typing then after Enter", 3)
        recording.updateTypedInput("left open at stop", at: t.addingTimeInterval(4))
        recording.endLiveSelectionCapture(at: t.addingTimeInterval(5))

        let schema = Schema([Transcription.self, WordReplacement.self, SessionMetric.self])
        let container = try ModelContainer(for: schema,
            configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        let context = ModelContext(container)
        let registry = TranscriptionServiceRegistry(modelProvider: TypingTestModelProvider(),
            modelsDirectory: URL(fileURLWithPath: "/tmp"), modelContext: context)
        let output = TypingTestDelivery()
        let audio = TypingTestAudioSession()
        // The provider's final result is longer than the last live partial.
        audio.completedText = "Speech before typing and while typing then after Enter plus unstreamed tail"
        var archivedPrompts: [String] = []
        let pipeline = TranscriptionPipeline(modelContext: context, serviceRegistry: registry,
            enhancementService: nil, delivery: output, archivePrompt: { text, _ in
                archivedPrompts.append(text)
                return .init(url: URL(fileURLWithPath: "/tmp/test-prompt.md"), rainbowStartIndex: 0)
            }, currentPromptRecipient: {
                .init(bundleID: "com.openai.codex", bundleURL: URL(fileURLWithPath: "/Applications/Codex.app"))
            })
        let record = Transcription(text: "", duration: 0)
        context.insert(record)
        let url = URL(fileURLWithPath: "/tmp/agentflow-typed-chronology-\(UUID()).wav")
        let model = NativeAppleModel(name: "unused", displayName: "Unused audio provider",
            description: "Test only", isMultilingualModel: false, supportedLanguages: [:])
        await pipeline.run(transcription: record, audioURL: url,
            transcriptionConfiguration: .init(mode: nil, model: model, language: "en",
                isRealtimeEnabled: false, requestContext: .init(language: "en", prompt: nil)),
            jobIdentity: .init(generation: 1, enqueueSequence: 1, recordingSessionID: recording.id,
                transcriptionID: record.id, audioURL: url),
            formattingConfiguration: { .init(mode: nil, isTextFormattingEnabled: false) },
            session: audio, hasCapturedAudio: true,
            enhancementConfiguration: { nil },
            liveSelectionReferences: { recording.liveSelectionReferencesForDelivery },
            pasteTarget: { .init(destination: .primaryCurrentInput, focusedInput: nil) },
            outputConfiguration: { .init(mode: nil, outputMode: .paste, autoSendKey: .none, customCommand: nil) },
            skipPostProcessing: { false },
            completionPolicy: { .normal },
            onStateChange: { _ in }, shouldCancel: { false }, isDeliveryAuthorized: { true },
            onCancel: {}, onDismiss: {}, onTranscriptionFailure: { Issue.record("Unexpected failure: \($0)") })
        #expect(audio.transcriptionCalls == 1 && output.messages.count == 1)
        #expect(output.capturedAudioFlags == [true])
        let archive = try #require(archivedPrompts.first)
        let ordered = [
            "<speech start_at=\"1800000000.000\" end_at=\"1800000002.000\" timing_basis=\"transcript_updates\" timing=\"approximate\">\n\nSpeech before typing and while typing\n\n</speech>",
            "<typed_text start_at=\"1800000001.000\" end_at=\"1800000001.000\">\n\ntyped during speech\n\n</typed_text>",
            "<speech start_at=\"1800000003.000\" end_at=\"1800000003.000\" timing_basis=\"transcript_updates\" timing=\"approximate\">\n\nthen after Enter\n\n</speech>",
            "<speech start_at=\"1800000000.000\" end_at=\"1800000003.000\" timing_basis=\"run_fallback\" timing=\"approximate\">\n\nplus unstreamed tail\n\n</speech>",
            "<typed_text start_at=\"1800000004.000\" end_at=\"1800000004.000\">\n\nleft open at stop\n\n</typed_text>"
        ]
        let positions = try ordered.map { try #require(archive.range(of: $0)).lowerBound }
        #expect(zip(positions, positions.dropFirst()).allSatisfy { $0 < $1 })
        #expect(archive.hasSuffix("left open at stop\n\n</typed_text>"))
        let opening = try #require(output.messages.first?.components(separatedBy: "\n\n").first)
        let authored = ["Speech before typing and while typing", "typed during speech",
                        "then after Enter", "plus unstreamed tail", "left open at stop"]
        let openingPositions = try authored.map { try #require(opening.range(of: $0)).lowerBound }
        #expect(zip(openingPositions, openingPositions.dropFirst()).allSatisfy { $0 < $1 })
        for words in authored {
            #expect(opening.components(separatedBy: words).count == 2)
        }
    }

    @Test @MainActor func lateShiftClipboardCompletionRetainsFormattedPromptAndHistory() async throws {
        let typed = "Every typed word survives the late Shift choice"
        let speech = "Speech before selection and after it"
        let result = try await clipboardPipelineFixture(typed: typed, speech: speech, lateShift: true)
        #expect(result.message.contains("[full prompt]("))
        #expect(result.message.contains("[\(AgentFlowPromptPreview.fullPromptLinkLabel)]"))
        #expect(result.message.contains(typed) && result.archive.contains(typed))
        #expect(result.archive.contains("Selected exact content &amp; metadata"))
        // History stores the styled canonical message, whose adjacent LaTeX
        // chunks can split a word. Verify the actual History renderer's lossless
        // text projection rather than treating formatting bytes as missing prose.
        let readableHistory = HistoryContextPresentation.document(result.history).plainText
        #expect(readableHistory.contains(typed) && readableHistory.contains("Speech before"))
        #expect(readableHistory.contains("<typed_text start_at=\"98.000\" end_at=\"99.000\">"))
    }

    @Test @MainActor func clipboardOnlyMatchesNormalCompactPromptAndRetainsEveryWord() async throws {
        for styled in [false, true] {
            for speech in ["", "Speech before selection and after it"] {
                let typed = "Typed first\n" + String(repeating: "complete keyboard content 😀 ", count: 350)
                let normal = try await clipboardPipelineFixture(clipboardOnly: false, typed: typed, speech: speech, styled: styled)
                let copied = try await clipboardPipelineFixture(typed: typed, speech: speech, styled: styled)
                // Each session has its own immutable filename. The remaining
                // editable serialized message must be the same.
                func normalized(_ result: ClipboardPipelineResult) -> String {
                    result.message.replacingOccurrences(of: result.link, with: "PROMPT")
                }
                #expect(normalized(normal) == normalized(copied))
                #expect(!copied.message.contains("…"))
                #expect(copied.message.contains("[\(AgentFlowPromptPreview.fullPromptLinkLabel)]"))
                #expect(!copied.message.contains("start_at") && !copied.message.contains("Selected exact content"))
                #expect(copied.archive == normal.archive)
                #expect(copied.archive.contains(typed) && copied.history.count >= typed.count)
                #expect(copied.archive.contains("Selected exact content &amp; metadata"))
                #expect(copied.archive.contains("captured_at=\"100.000\"") && copied.archive.contains("start_at="))
                #expect(!copied.history.contains("[full prompt]"))
                #expect(!copied.message.components(separatedBy: "\n\n")[0].contains("\\color{"))
                #expect(copied.message.contains("`<selection>`"))
            }
        }
    }

    @Test @MainActor func updatedUnifiedCodexHostAlwaysRequiresItsCompletePromptFile() async throws {
        for (version, build) in [("26.928.20755", "12246"), ("26.928.31416", "12553"),
                                 ("future-host-version", "future-build")] {
            try await assertUnifiedCodexInlinePrompt(version: version, build: build)
        }
    }

    @MainActor private func assertUnifiedCodexInlinePrompt(version: String, build: String) async throws {
        let host = AgentFlowPromptPreview.Recipient(bundleID: "com.openai.codex",
            bundleURL: URL(fileURLWithPath: "/Applications/ChatGPT.app"),
            version: version, build: build)
        let result = try await clipboardPipelineFixture(clipboardOnly: false,
            typed: "Editable typed words", speech: "Speech before selection and after it",
            styled: true, recipientOverride: host)
        #expect(result.message.contains("[full prompt]("))
        let opening = result.message.components(separatedBy: "\n\n")[0]
        #expect(opening.contains("Editable typed words") && opening.contains("Speech before"))
        #expect(opening.contains("`<selection>`") && opening.contains("`<screenshot>`"))
        #expect(!opening.contains("<codex_selection") && !opening.contains("<speech "))
        #expect(result.message.hasSuffix(AgentFlowPromptPreview.fullPromptPointer(target: result.link)))
        #expect(!result.message.contains(AgentFlowPromptArchive.interpretationReminder))
        #expect(result.message.utf16.count < 5_000)
        #expect(result.message.contains("[full prompt]"))
        #expect(!result.message.contains("\\color{#67e8f9}"))
        let readable = HistoryContextPresentation.document(result.message).plainText
        #expect(!readable.contains("start_at=") && !readable.contains("Selected exact content &amp; metadata"))
        #expect(!readable.contains("<codex_selection") && !readable.contains("<local_screenshot"))
        #expect(result.archive.contains("start_at=") && result.archive.contains("Selected exact content &amp; metadata"))
        #expect(result.archive.contains("<codex_selection") && result.archive.contains("<local_screenshot"))
        let copied = try await clipboardPipelineFixture(typed: "Editable typed words",
            speech: "Speech before selection and after it", styled: true, recipientOverride: host)
        #expect(HistoryContextPresentation.document(result.message).plainText.replacingOccurrences(of: result.link, with: "PROMPT")
            == HistoryContextPresentation.document(copied.message).plainText.replacingOccurrences(of: copied.link, with: "PROMPT"))
        #expect(result.archive == copied.archive)
    }

    @Test @MainActor func ordinaryAutomaticPasteContainsOnlyAuthoredWordsWhileAgentContextSurvives() async throws {
        let typed = "Every typed word\nand its line break"
        let speech = "Spoken context survives"
        for bundleID in ["com.google.Chrome", "com.apple.Safari", "com.microsoft.VSCode", "com.apple.Terminal", "unknown",
                         "com.openai.chat",
                         "com.tinyspeck.slackmacgap", "com.hnc.Discord"] {
            for styled in [true, false] {
                let host = AgentFlowPromptPreview.Recipient(bundleID: bundleID, bundleURL: nil)
                let result = try await clipboardPipelineFixture(clipboardOnly: false,
                    typed: typed, speech: speech, styled: styled, recipientOverride: host)
                let withoutContext = try await clipboardPipelineFixture(clipboardOnly: false,
                    typed: typed, speech: speech, styled: styled, includeContext: false, recipientOverride: host)
                #expect(result.message == withoutContext.message)
                #expect(result.message.contains(typed) && result.message.contains(speech))
                for forbidden in ["[↗]", "full prompt", "<selection>", "<screenshot>", "<speech", "<typed_text", "Selected exact content", "\\(", "captured_at="] {
                    #expect(!result.message.contains(forbidden))
                }
                #expect(result.archive.contains("Selected exact content") && result.archive.contains("start_at="))
                let archivedSpeech = AgentFlowPromptViewer.events(result.archive)
                    .filter { $0.tag == "speech" }
                    .flatMap { $0.text.split(whereSeparator: \.isWhitespace) }.joined(separator: " ")
                #expect(result.archive.contains(typed) && archivedSpeech == speech)
            }
        }
        for bundleID in ["com.openai.codex", "ru.keepcoder.Telegram", "org.telegram.desktop",
                         "com.anthropic.claudefordesktop"] {
            let host = AgentFlowPromptPreview.Recipient(bundleID: bundleID,
                bundleURL: URL(fileURLWithPath: "/Applications/ChatGPT.app"),
                version: "future-host-version", build: "future-build")
            let result = try await clipboardPipelineFixture(clipboardOnly: false,
                typed: typed, speech: speech, styled: true, recipientOverride: host)
            let compact = bundleID == "com.openai.codex"
            #expect(result.message.contains("[full prompt]") == compact)
            #expect(result.message.contains("[full prompt](") == compact)
            if compact {
                let opening = result.message.components(separatedBy: "\n\n")[0]
                #expect(opening.contains("Every typed word") && !opening.contains("<typed_text "))
                #expect(result.message.hasSuffix(AgentFlowPromptPreview.fullPromptPointer(target: result.link)))
                #expect(!result.message.contains(AgentFlowPromptArchive.interpretationReminder))
            } else {
                #expect(HistoryContextPresentation.document(result.message).plainText.contains("Selected exact content"))
            }
            #expect(result.archive.contains(typed) && result.archive.contains("Selected exact content"))
            let readableHistory = HistoryContextPresentation.document(result.history).plainText
            #expect(readableHistory.contains("Every typed word"))
            if AgentFlowPromptPreview.telegramRecipientBundleIdentifiers.contains(bundleID) {
                // Without the duplicate opening, authored speech is correctly
                // separated by the selections/typing it surrounded. Verify all
                // its words in order instead of requiring a second contiguous copy.
                let events = AgentFlowPromptViewer.events(readableHistory)
                let spoken = events.filter { $0.tag == "speech" }
                    .flatMap { $0.text.split(whereSeparator: \.isWhitespace) }.joined(separator: " ")
                #expect(spoken == speech)
                #expect(!events.contains { $0.tag == "opening" })
            } else {
                #expect(readableHistory.contains(speech))
            }
        }
        let raw = try await clipboardPipelineFixture(clipboardOnly: false,
            typed: "Raw stays verbatim", raw: true)
        #expect(raw.message == "Raw stays verbatim" && raw.history == raw.message)
    }

    @Test @MainActor func claudeDesktopPasteKeepsCompleteXMLAndRespectsModeStyling() async throws {
        let host = AgentFlowPromptPreview.Recipient(
            bundleID: "com.anthropic.claudefordesktop",
            bundleURL: URL(fileURLWithPath: "/Applications/Claude.app"))
        for styled in [false, true] {
            let result = try await clipboardPipelineFixture(clipboardOnly: false,
                typed: "Claude typed words", speech: "Claude spoken words", styled: styled,
                recipientOverride: host)
            let readable = HistoryContextPresentation.document(result.message).plainText
            for required in ["Claude typed words", "Claude spoken words", "Selected exact content &amp; metadata",
                             "<codex_selection", "<local_screenshot", "<typed_text", "<speech ", "start_at="] {
                #expect(readable.contains(required))
            }
            // Claude is an explicit inline-context recipient, not proof that its
            // current Chat/Code session can read a local archive. No link-only
            // preview, assumed terminal identity, or delivery mechanism is added.
            #expect(!result.message.contains("[↗](") && !result.message.contains("[full prompt]"))
            #expect(result.message.contains("\\color{") == styled)
            #expect(result.archive.contains("Claude typed words") && result.archive.contains("Selected exact content"))
        }
        let raw = try await clipboardPipelineFixture(clipboardOnly: false,
            typed: "Raw Claude words", raw: true, recipientOverride: host)
        #expect(raw.message == "Raw Claude words")
    }

    @Test @MainActor func confirmedLocalClaudeCodeGetsTheSamePlainFullPromptHandoffAsCodex() async throws {
        let host = AgentFlowPromptPreview.Recipient(bundleID: "com.anthropic.claudefordesktop",
            bundleURL: URL(fileURLWithPath: "/Applications/Claude.app"))
        for styled in [false, true] {
            for typed in ["Short Claude prompt", String(repeating: "All Claude words survive. ", count: 100)] {
                let result = try await clipboardPipelineFixture(clipboardOnly: false, typed: typed,
                    speech: "Speech before selection and after it", styled: styled,
                    recipientOverride: host, localClaudeCode: true)
                #expect(result.message.contains("[full prompt]("))
                #expect(result.message.contains(typed))
                #expect(result.message.contains("`<selection>`") && result.message.contains("`<screenshot>`"))
                #expect(result.message.hasSuffix(AgentFlowPromptPreview.fullPromptPointer(target: result.link)))
                #expect(!result.message.contains("\\color{") && !result.message.contains("start_at="))
                #expect(!result.message.contains("Selected exact content"))
                #expect(result.archive.contains("Selected exact content &amp; metadata"))
                #expect(result.archive.contains("<local_screenshot") && result.archive.contains(typed))
            }
        }
        let raw = try await clipboardPipelineFixture(clipboardOnly: false, typed: "Raw Claude remains raw",
            raw: true, recipientOverride: host, localClaudeCode: true)
        #expect(raw.message == "Raw Claude remains raw")
    }

    @Test @MainActor func clipboardOnlyArchiveFailureRawAndOtherRecipientsRetainFullText() async throws {
        let typed = "Keep every typed word\nand second line"
        let failed = try await clipboardPipelineFixture(typed: typed, speech: "spoken words", archiveFails: true)
        #expect(failed.message == failed.archive)
        #expect(failed.message.contains(typed) && failed.message.contains("Selected exact content &amp; metadata"))
        #expect(!failed.message.contains("[full prompt]") && !failed.message.contains("\\color{"))
        let raw = try await clipboardPipelineFixture(typed: typed, raw: true)
        #expect(raw.message == typed && raw.history == typed && raw.archive == typed)
        for outputMode in [ModeOutputMode.respond, .customCommand] {
            let other = try await clipboardPipelineFixture(typed: typed, outputMode: outputMode)
            // These older direct-recipient messages retain their queue-readable
            // opening; the durable source no longer duplicates its timed text.
            #expect(other.message.hasSuffix(other.archive))
            #expect(other.archive.hasPrefix("<typed_text "))
            #expect(!other.message.contains("[full prompt]"))
        }
    }

    @Test @MainActor func clipboardPromptDoesNotDependOnTheAppFocusedAtFinish() async throws {
        // Won't paste has no recipient yet. The recorder, source app or a different
        // workspace may be focused now; manual Cmd-V happens later in Codex.
        for recipient in ["com.ethansk.VoiceInkPlusPlus", "com.microsoft.VSCode",
                          "com.google.Chrome", "org.telegram.desktop", "unknown"] {
            for speech in ["", "spoken before source app switch"] {
                let copied = try await clipboardPipelineFixture(typed: "typed after source app switch",
                    speech: speech, recipient: recipient)
                #expect(copied.message.contains("[\(AgentFlowPromptPreview.fullPromptLinkLabel)]"))
                // Clipboard-only must reuse the same editable Codex preview,
                // even if another app owns focus when the session finishes.
                #expect(!copied.message.components(separatedBy: "\n\n")[0].contains("\\color{"))
                #expect(!copied.message.contains("\\color{#67e8f9}"))
                #expect(copied.message.contains("typed after source app switch"))
                #expect(copied.archive.contains("typed after source app switch"))
                let opening = copied.message.components(separatedBy: "\n\n")[0]
                #expect(opening.contains("typed after source app switch"))
                #expect(opening.contains("`<selection>`") && opening.contains("`<screenshot>`"))
                #expect(copied.message.hasSuffix(AgentFlowPromptPreview.fullPromptPointer(target: copied.link)))
                #expect(!copied.message.contains(AgentFlowPromptArchive.interpretationReminder))
            }
        }
    }

    @Test @MainActor func emptyClipboardOnlySessionLeavesExistingClipboardUntouched() async throws {
        let result = try await clipboardPipelineFixture(typed: "", includeContext: false)
        #expect(result.message == "previous clipboard")
        #expect(result.archive.isEmpty && result.history.isEmpty)
    }

    private struct ClipboardPipelineResult {
        var message: String
        var history: String
        var archive: String
        var link: String
    }

    @Test @MainActor func lateShiftSurvivesProviderFreezeArchiveAndDeliveryQueue() async throws {
        for stage in ["afterPolicy", "archive", "lease"] {
            for speech in ["", "Spoken context survives"] {
                let result = try await clipboardPipelineFixture(typed: "Every editable typed word",
                    speech: speech, lateShift: true, lateShiftStage: stage)
                #expect(result.message.contains("Every editable typed word"))
                #expect(result.message.contains("[full prompt]"))
                #expect(result.archive.contains("Selected exact content"))
                #expect(result.archive.contains("start_at=") && !result.link.isEmpty)
                #expect(HistoryContextPresentation.document(result.history).plainText.contains("Every editable typed word"))
            }
        }
    }

    @Test @MainActor func typingStopGraceKeepsFastResultsSelectableAndSealsBeforeEffects() async throws {
        let stopped = RecordingSession()
        stopped.armTypingClipboardOnlyCompletion()
        stopped.phase = .transcribing
        #expect(await stopped.freezeCompletionPolicy() == .normal)
        #expect(!stopped.acceptsCompletionDispositionChanges)
        // Hold genuine preparation explicitly. Sleeping inside a 60 ms fixture
        // deadline raced the irreversible boundary under the full hosted suite.
        let (preparation, completion) = AsyncStream<Void>.makeStream()
        var preparing = false
        let commit = Task { @MainActor in
            preparing = true
            for await _ in preparation { }
            return await stopped.commitTypingCompletion()
        }
        defer { completion.finish() }
        try await waitForCompletion { preparing }
        #expect(stopped.acceptsTypingClipboardOnlyCompletion)
        #expect(stopped.selectTypingClipboardOnlyCompletion())
        completion.finish()
        #expect(await commit.value)
        #expect(!stopped.acceptsTypingClipboardOnlyCompletion)
        #expect(!stopped.selectTypingClipboardOnlyCompletion())

        let ordinary = RecordingSession()
        // The real finish has no added reaction interval. Genuine preparation
        // still accepts Shift, as covered by the injected wait fixture above.
        ordinary.armTypingClipboardOnlyCompletion()
        ordinary.phase = .transcribing
        #expect(!(await ordinary.commitTypingCompletion()))
        #expect(!ordinary.acceptsTypingClipboardOnlyCompletion)
    }

    @Test @MainActor func lateShiftSuppressesRespondAndCustomCommandOutput() async throws {
        for output in [ModeOutputMode.respond, .customCommand] {
            let result = try await clipboardPipelineFixture(typed: "Keep the request, run no output action",
                outputMode: output, lateShift: true, lateShiftStage: "afterPolicy")
            #expect(result.archive.contains("Keep the request, run no output action"))
            #expect(result.message.hasSuffix(result.archive))
        }
    }

    @MainActor private func clipboardPipelineFixture(
        clipboardOnly: Bool = true, typed: String, speech: String = "", styled: Bool = true,
        raw: Bool = false, recipient: String = "com.openai.codex", archiveFails: Bool = false,
        includeContext: Bool = true, outputMode: ModeOutputMode = .paste,
        recipientOverride: AgentFlowPromptPreview.Recipient? = nil, localClaudeCode: Bool = false,
        lateShift: Bool = false,
        lateShiftStage: String = "beforePolicy", providerFails: Bool = false,
        canceled: Bool = false, authorized: Bool = true, emptyProvider: Bool = false,
        realRecoveryGate: Bool = false, hudRecovery: String = "", enhancementResult: String? = nil,
        finishWithEscape: Bool = false, usesOpenAIAudio: Bool = false,
        sourceReferences: [LiveSelectionReference]? = nil
    ) async throws -> ClipboardPipelineResult {
        let schema = Schema([Transcription.self, WordReplacement.self, SessionMetric.self])
        let container = try ModelContainer(for: schema,
            configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        let context = ModelContext(container)
        let enhancement = enhancementResult.map { result in
            TypingTestEnhancement(modelContext: context, result: result)
        }
        let registry = TranscriptionServiceRegistry(modelProvider: TypingTestModelProvider(),
            modelsDirectory: URL(fileURLWithPath: "/tmp"), modelContext: context)
        let output = TypingTestDelivery()
        let realDelivery = TranscriptionDelivery(recoveryPasteOverride: { request, actions in
            #expect(request.allowsTypedRecoveryPaste)
            await output.deliver(request, actions: actions)
        })
        let audio = TypingTestAudioSession()
        audio.completedText = providerFails && !emptyProvider ? nil : speech
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        #expect(ClipboardManager.setClipboard("previous clipboard", on: board))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ClipboardPrompt-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        var archived = "", link = ""
        var copies = 0, targets = 0, leases = 0, outputReads = 0, recipientReads = 0
        var onArchive: (() async -> Void)?
        let pipeline = TranscriptionPipeline(modelContext: context, serviceRegistry: registry,
            enhancementService: enhancement, delivery: realRecoveryGate ? realDelivery : output, archivePrompt: { text, id in
                archived = text
                if archiveFails { throw CocoaError(.fileWriteNoPermission) }
                let file = try AgentFlowPromptArchive.write(text, recordID: id, directory: directory)
                try AgentFlowPromptArchive.writeViewer(text, for: file)
                #expect(try String(contentsOf: file, encoding: .utf8) == AgentFlowPromptArchive.interpretationReminder + text)
                let viewer = try #require(AgentFlowPromptArchive.viewerURL(for: file))
                #expect(FileManager.default.fileExists(atPath: viewer.path))
                link = viewer.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? ""
                await onArchive?()
                return .init(url: file, rainbowStartIndex: 0)
            }, currentPromptRecipient: {
                recipientReads += 1
                return recipientOverride ?? .init(bundleID: recipient, bundleURL: URL(fileURLWithPath: "/Applications/Codex.app"))
            }, localClaudePrompt: { _, target in
                #expect(target.destination == .primaryCurrentInput && target.focusedInput == nil)
                return localClaudeCode
            }, copyCompletedText: { text in
                copies += 1
                return ClipboardManager.setClipboard(text, transient: false, on: board)
            })
        var failureCopy = "", failureCount = 0
        var references: [LiveSelectionReference] = []
        if let entry = LiveSelectionReference(typedText: typed) {
            references.append(entry.timed(at: Date(timeIntervalSince1970: 99), startedAt: Date(timeIntervalSince1970: 98)))
        }
        if let sourceReferences {
            references.append(contentsOf: sourceReferences)
        } else if includeContext {
            references.append(try #require(LiveSelectionReference("Selected exact content & metadata"))
                .anchored(after: "Speech before").timed(at: Date(timeIntervalSince1970: 100)))
            references.append(try #require(LiveSelectionReference(screenshotURL: URL(fileURLWithPath: "/tmp/no-private-image.png")))
                .anchored(after: "Speech before selection").timed(at: Date(timeIntervalSince1970: 101)))
        }
        if !speech.isEmpty {
            references.append(.speechTiming(after: speech, startedAt: Date(timeIntervalSince1970: 97), endedAt: Date(timeIntervalSince1970: 102)))
        }
        let frozenReferences = references
        let record = Transcription(text: "", duration: 0)
        context.insert(record)
        let url = directory.appendingPathComponent("unused.wav")
        let model: any TranscriptionModel = usesOpenAIAudio ? OpenAIProvider().models[0]
            : NativeAppleModel(name: "unused", displayName: "Unused", description: "Test", isMultilingualModel: false, supportedLanguages: [:])
        let mode = ModeConfig(name: "Test", isAIEnhancementEnabled: false, outputMode: outputMode,
            autoSendKey: .enter, isStyledContextEnabled: styled)
        let stoppedSession = RecordingSession()
        var state: RecordingState = .recording
        let handler = RecordingShortcutModeHandler(
            canHandleShortcutAction: { true }, isRecorderVisible: { true },
            recordingState: { state },
            toggleRecorderPanel: { _, _ in state = .idle; stoppedSession.phase = .transcribing },
            pendingClipboardOnlySessionID: { stoppedSession.acceptsCompletionDispositionChanges ? stoppedSession.id : nil },
            activeRecordingSessionID: { stoppedSession.id },
            selectPendingClipboardOnlyCompletion: { id in
                id == stoppedSession.id && stoppedSession.selectPendingClipboardOnlyCompletion()
            }, armTypingClipboardOnlyCompletion: { id in
                #expect(id == stoppedSession.id)
                stoppedSession.armTypingClipboardOnlyCompletion(minimumInterval: 0.01)
            }, pendingTypingClipboardOnlySessionID: {
                stoppedSession.acceptsTypingClipboardOnlyCompletion ? stoppedSession.id : nil
            }, selectTypingClipboardOnlyCompletion: { id in
                id == stoppedSession.id && stoppedSession.selectTypingClipboardOnlyCompletion()
            }, cancelRecording: {})
        defer { handler.reset() }
        if finishWithEscape {
            stoppedSession.onTypingFinishWithoutPasting = {
                state = .idle
                stoppedSession.phase = .transcribing
            }
            let provider: any RecorderStateProvider = stoppedSession
            provider.finishTypedInputWithoutPasting()
            #expect(stoppedSession.typingFinishWithoutPastingRequested)
            #expect(stoppedSession.completionDisposition == .clipboardOnly)
        }
        if lateShift {
            await handler.handleTypingToggle { _ in Issue.record("Finish must not start typing") }
            if lateShiftStage == "beforePolicy" { #expect(handler.handleTypingStopSecondChanceShift()) }
            if lateShiftStage == "archive" {
                onArchive = {
                    await Task.yield()
                    #expect(!stoppedSession.acceptsCompletionDispositionChanges)
                    #expect(handler.handleTypingStopSecondChanceShift())
                }
            }
        }
        await pipeline.run(transcription: record, audioURL: url,
            transcriptionConfiguration: .init(mode: mode, model: model, language: "en", isRealtimeEnabled: false,
                requestContext: .init(language: "en", prompt: nil)),
            jobIdentity: .init(generation: 1, enqueueSequence: 1, recordingSessionID: UUID(), transcriptionID: record.id, audioURL: url),
            formattingConfiguration: { .init(mode: mode, isTextFormattingEnabled: false) },
            session: audio, hasCapturedAudio: usesOpenAIAudio || providerFails || !speech.isEmpty,
            enhancementConfiguration: {
                enhancement == nil ? nil : .init(mode: mode, isEnabled: true, prompt: nil,
                    provider: nil, modelName: nil)
            }, liveSelectionReferences: { frozenReferences },
            pasteTarget: { targets += 1; return .init(destination: .primaryCurrentInput, focusedInput: nil) },
            outputConfiguration: { outputReads += 1; return .init(mode: mode, outputMode: outputMode, autoSendKey: .enter, customCommand: nil) },
            skipPostProcessing: { raw },
            completionPolicy: {
                if finishWithEscape { return await stoppedSession.freezeCompletionPolicy() }
                if lateShift {
                    let policy = await stoppedSession.freezeCompletionPolicy()
                    if lateShiftStage == "afterPolicy" { #expect(handler.handleTypingStopSecondChanceShift()) }
                    return policy
                }
                return .init(completionDisposition: clipboardOnly ? .clipboardOnly : .normalDelivery, autoSendDisposition: .configured)
            },
            pendingTypingClipboardOnly: { stoppedSession.typingClipboardOnlySelected },
            commitTypingCompletion: { await stoppedSession.commitTypingCompletion() },
            recoverablePartialTranscript: { hudRecovery },
            onStateChange: { _ in }, shouldCancel: { canceled }, isDeliveryAuthorized: { authorized },
            acquireDeliveryLease: { _ in
                leases += 1
                if lateShift && lateShiftStage == "lease" {
                    await Task.yield()
                    #expect(!stoppedSession.acceptsCompletionDispositionChanges)
                    #expect(handler.handleTypingStopSecondChanceShift())
                }
                return true
            }, onCancel: {}, onDismiss: {}, onTranscriptionFailure: { _ in failureCount += 1 },
            onFailureCopyText: { failureCopy = $0 })
        if usesOpenAIAudio && !providerFails && !canceled {
            #expect(audio.transcriptionCalls == 1)
            #expect(record.transcriptionStatus == TranscriptionStatus.completed.rawValue)
            #expect(record.preservesOriginalAudioForRecovery && failureCount == 0)
            let hasContent = !references.isEmpty || !typed.isEmpty
            #expect(output.messages.count == (hasContent && !clipboardOnly && !raw ? 1 : 0))
            #expect(output.keys.count == output.messages.count)
            if output.messages.isEmpty { #expect(output.keys.isEmpty) }
            else { #expect(output.keys == [.enter]) }
            return .init(message: clipboardOnly ? (board.string(forType: .string) ?? "") : (output.messages.first ?? ""),
                history: record.enhancedText ?? record.text, archive: archived, link: link)
        }
        if providerFails || canceled {
            #expect(record.preservesOriginalAudioForRecovery)
            #expect(output.keys.allSatisfy { $0 == .none })
            #expect(record.transcriptionStatus == (canceled
                ? TranscriptionStatus.canceledWithResult.rawValue : TranscriptionStatus.failed.rawValue))
            if clipboardOnly || canceled || !authorized {
                #expect(output.messages.isEmpty && targets == 0 && leases == 0)
            } else if !typed.isEmpty {
                #expect(output.messages.count == 1 && targets == 1 && leases == 1)
                #expect(failureCopy == output.messages.first)
            } else {
                #expect(output.messages.isEmpty && targets == 0 && leases == 0)
            }
            if clipboardOnly || canceled { #expect(failureCount == 0) }
            return .init(message: output.messages.first ?? (board.string(forType: .string) ?? ""),
                history: record.enhancedText ?? record.text, archive: archived, link: link)
        }
        if let enhancementResult {
            if outputMode == .respond {
                #expect(enhancement?.inputs.first?.contains(typed) == true)
                if !enhancementResult.isEmpty {
                    #expect(output.messages == [enhancementResult])
                    #expect(record.text.contains(typed))
                }
            }
            if enhancementResult.isEmpty {
                #expect(record.enhancedText == nil)
                // Inline context can legitimately divide a spoken sentence.
                // Require every authored word, not adjacent words across a marker.
                #expect(speech.split(separator: " ").allSatisfy {
                    output.messages.first?.contains(String($0)) == true
                })
            }
            return .init(message: output.messages.first ?? "", history: record.enhancedText ?? record.text,
                archive: archived, link: link)
        }
        #expect(record.transcriptionStatus == TranscriptionStatus.completed.rawValue)
        #expect(audio.transcriptionCalls == (speech.isEmpty ? 0 : 1))
        if speech.isEmpty { #expect(record.duration == 0) }
        if clipboardOnly {
            let reachedQueue = lateShift && lateShiftStage == "lease"
            #expect(targets == (reachedQueue ? 1 : 0) && leases == (reachedQueue ? 1 : 0))
            #expect(output.messages.isEmpty && output.keys.isEmpty)
            #expect(outputReads == (reachedQueue ? 2 : 1))
            #expect(recipientReads == 0)
            #expect(copies == (archived.isEmpty ? 0 : 1))
            #expect(board.data(forType: ClipboardManager.pasteSessionType) == nil)
            #expect(board.data(forType: .init("org.nspasteboard.TransientType")) == nil)
        } else {
            #expect(copies == 0 && targets == 1 && leases == 1 && output.messages.count == 1)
        }
        return .init(message: clipboardOnly ? (board.string(forType: .string) ?? "") : (output.messages.first ?? ""),
            history: record.enhancedText ?? record.text, archive: archived, link: link)
    }

    @Test @MainActor func spokenWebsitesNormalizeWithoutRewritingTypingOrSelection() async throws {
        let selected = try #require(LiveSelectionReference("Selected dot net stays literal"))
        for clipboardOnly in [false, true] {
            let result = try await clipboardPipelineFixture(clipboardOnly: clipboardOnly,
                typed: "Typed dot net stays literal", speech: "Please open speedtest dot net.",
                sourceReferences: [selected])
            let history = HistoryContextPresentation.document(result.history).plainText
            #expect(history.contains("Please open speedtest.net."))
            #expect(history.contains("Typed dot net stays literal"))
            #expect(history.contains("Selected dot net stays literal"))
            #expect(result.archive.contains("speedtest.net"))
            #expect(!result.archive.contains("speedtest dot net"))
        }
    }

    @Test @MainActor func rawSpeechAndTypingOnlyDoNotNormalizeSpokenWebsiteWords() async throws {
        let raw = try await clipboardPipelineFixture(clipboardOnly: false,
            typed: "Typed dot net stays literal", speech: "Please open speedtest dot net.",
            raw: true, includeContext: false)
        #expect(raw.message.contains("Please open speedtest dot net."))
        #expect(!raw.message.contains("speedtest.net"))
        let typed = try await clipboardPipelineFixture(clipboardOnly: false,
            typed: "Please open speedtest dot net.", includeContext: false)
        #expect(typed.message.contains("Please open speedtest dot net."))
        #expect(!typed.message.contains("speedtest.net"))
    }

    @Test @MainActor func escapeClipboardFinishKeepsFormattedPromptAndHistoryWithoutOutputEffects() async throws {
        for mode in [ModeOutputMode.paste, .respond, .customCommand] {
            let result = try await clipboardPipelineFixture(
                typed: "All typed words survive Esc", outputMode: mode, finishWithEscape: true)
            let existingClipboardFinish = try await clipboardPipelineFixture(
                typed: "All typed words survive Esc", outputMode: mode)
            #expect(result.archive.contains("All typed words survive Esc"))
            // Esc must reuse the current Won't paste format, not invent a
            // compact-link policy for Respond/custom-command Modes. Only paste
            // Mode owns that preview; the other Modes retain the full context.
            #expect(HistoryContextPresentation.document(result.message).plainText.replacingOccurrences(of: result.link, with: "PROMPT")
                == HistoryContextPresentation.document(existingClipboardFinish.message).plainText.replacingOccurrences(
                    of: existingClipboardFinish.link, with: "PROMPT"))
            if mode == .paste {
                #expect(result.message.contains(result.link) && !result.link.isEmpty)
            } else {
                #expect(result.message.contains("All typed words survive Esc"))
                #expect(result.message.contains("Selected exact content &amp; metadata"))
            }
            #expect(HistoryContextPresentation.document(result.history).plainText
                .contains("All typed words survive Esc"))
        }
    }

    @Test @MainActor func failedVoiceStillPastesTypedDraftWithoutSubmitOrModeEffects() async throws {
        for mode in [ModeOutputMode.paste, .respond, .customCommand] {
            for raw in [false, true] {
                let result = try await clipboardPipelineFixture(clipboardOnly: false,
                    typed: "Exact keyboard words\nwith another line", raw: raw,
                    outputMode: mode, providerFails: true)
                #expect(result.message.contains("Exact keyboard words"))
                #expect(result.archive.contains("with another line"))
                #expect(!result.message.contains("Transcription Failed:"))
                if !raw {
                    #expect(result.message.contains("[full prompt]("))
                    #expect(result.archive.contains("<typed_text start_at="))
                    #expect(result.archive.contains("Selected exact content &amp; metadata"))
                }
            }
        }
    }

    @Test @MainActor func failedVoiceUsesProductionRecoveryGateAndCopyPayload() async throws {
        let result = try await clipboardPipelineFixture(clipboardOnly: false,
            typed: "All independently authored keyboard words", outputMode: .respond,
            providerFails: true, realRecoveryGate: true)
        #expect(result.message.contains("All independently authored keyboard words"))
        #expect(result.message.contains(result.link))
    }

    @Test @MainActor func emptyProviderResultUsesSameTypedRecoveryWithoutReturn() async throws {
        let result = try await clipboardPipelineFixture(clipboardOnly: false,
            typed: "Never silently drop these", providerFails: true, emptyProvider: true,
            realRecoveryGate: true)
        #expect(result.message.contains("Never silently drop these"))
    }

    @Test @MainActor func successfulOpenAIEmptyRecognitionDeliversScreenshotWithoutWords() async throws {
        let screenshot = try #require(LiveSelectionReference(screenshotURL: URL(fileURLWithPath: "/tmp/screenshot-only.png")))
        for clipboardOnly in [false, true] {
            let result = try await clipboardPipelineFixture(clipboardOnly: clipboardOnly,
                typed: "", usesOpenAIAudio: true, sourceReferences: [screenshot])
            #expect(result.archive.contains("<local_screenshot path=\"/tmp/screenshot-only.png\""))
            #expect(!result.archive.contains("<speech") && !result.archive.contains("<typed_text"))
            #expect(!result.link.isEmpty)
            #expect(result.message.contains("screenshot-only.png") || result.message.contains(result.link))
            #expect(!result.message.contains("Transcription Failed:"))
        }
    }

    @Test @MainActor func successfulOpenAIEmptyRecognitionWithoutContextNeverPastesOrSends() async throws {
        let result = try await clipboardPipelineFixture(clipboardOnly: false, typed: "",
            includeContext: false, usesOpenAIAudio: true)
        #expect(result.message.isEmpty && result.archive.isEmpty && result.history.isEmpty)
    }

    @Test @MainActor func failedOpenAIRequestDoesNotSendScreenshotAsSuccessfulSpeech() async throws {
        let result = try await clipboardPipelineFixture(clipboardOnly: false, typed: "",
            providerFails: true, usesOpenAIAudio: true)
        #expect(result.archive.isEmpty)
    }

    @Test @MainActor func successfulOpenAIEmptyRecognitionStillHonorsRawSkipContextOptOut() async throws {
        let result = try await clipboardPipelineFixture(clipboardOnly: false, typed: "",
            raw: true, usesOpenAIAudio: true)
        #expect(result.message.isEmpty && result.archive.isEmpty)
    }

    @Test @MainActor func voiceOnlyFailureNeverAcquiresDestinationAndWontPasteStaysFailed() async throws {
        _ = try await clipboardPipelineFixture(clipboardOnly: false, typed: "", providerFails: true)
        let retained = try await clipboardPipelineFixture(typed: "", providerFails: true,
            hudRecovery: "Saved provisional speech")
        #expect(retained.message == "Saved provisional speech")
    }

    @Test @MainActor func productionRecoveryGateRejectsSubmitCommandResponseAndUnownedFailures() async {
        let record = Transcription(text: "Typed content", duration: 0, transcriptionStatus: .failed)
        var calls = 0, dismissals = 0
        let delivery = TranscriptionDelivery(recoveryPasteOverride: { _, _ in calls += 1 })
        let actions = TranscriptionDelivery.Actions(setState: { _ in }, dismiss: { dismissals += 1 },
            sendFollowUp: { _, _ in Issue.record("No follow-up") },
            showResponse: { _, _ in Issue.record("No response") }, failResponse: { _ in })
        for (mode, key, followUp, text) in [
            (ModeOutputMode.paste, AutoSendKey.enter, false, "typed"),
            (.respond, .none, false, "typed"), (.customCommand, .none, false, "typed"),
            (.paste, .none, true, "typed"), (.paste, .none, false, " ")
        ] {
            await delivery.deliver(.init(transcription: record, text: text,
                output: .init(mode: nil, outputMode: mode, autoSendKey: key, customCommand: nil),
                responseConfig: nil, responseError: nil, isAssistantFollowUp: followUp,
                pasteTarget: .init(destination: .primaryCurrentInput, focusedInput: nil),
                resolveQueuedPrimaryAutoSend: { .unchanged($0) }, onQueuedPrimaryAutoSendIssued: {},
                recoversTypedDraft: true), actions: actions)
        }
        #expect(calls == 0 && dismissals == 5)
    }

    @Test @MainActor func emptyEnhancementKeepsSpeechAndTypingInsteadOfDroppingSpeech() async throws {
        let result = try await clipboardPipelineFixture(clipboardOnly: false, typed: "Keyboard words",
            speech: "Speech which must not be lost", styled: false, enhancementResult: "")
        #expect(result.history.contains("Keyboard words"))
        #expect(result.history.contains("Speech which must not be lost"))
    }

    @Test @MainActor func respondModeUsesTypedAndMixedAuthoredInputButNeverSplicesItIntoAnswer() async throws {
        for speech in ["", "Spoken part"] {
            let result = try await clipboardPipelineFixture(clipboardOnly: false,
                typed: "Authored keyboard request", speech: speech, outputMode: .respond,
                enhancementResult: "Actual assistant answer")
            #expect(result.message == "Actual assistant answer")
            #expect(result.archive.contains("Authored keyboard request"))
        }
    }

    @Test @MainActor func failedVoiceClipboardOnlyRetainsFormattedTypedPrompt() async throws {
        let result = try await clipboardPipelineFixture(typed: "Keep these keyboard words",
            providerFails: true)
        #expect(result.message.contains("[full prompt]("))
        #expect(result.message.contains("Keep these keyboard words"))
        #expect(result.archive.contains("Keep these keyboard words"))
    }

    @Test @MainActor func canceledMixedSessionRetainsTypingWithoutProviderOrHUDText() async throws {
        let result = try await clipboardPipelineFixture(typed: "Retain independently authored typing",
            providerFails: true, canceled: true)
        #expect(result.message.contains("Retain independently authored typing"))
        #expect(result.history.contains("Retain independently authored typing"))
    }

    @Test @MainActor func staleFailedVoiceNeverResolvesOrPastesTypedDraft() async throws {
        let result = try await clipboardPipelineFixture(clipboardOnly: false,
            typed: "Keep this in History", providerFails: true, authorized: false)
        #expect(result.archive.contains("Keep this in History"))
        #expect(!result.message.contains("Keep this in History"))
    }

    @Test @MainActor func typingToggleStartsTypingThenFinishesRecordingAndPausedSessions() async {
        let requestID = UUID()
        var state: RecordingState = .idle
        var starts: [UUID] = []
        var focuses: [UUID] = []
        var finishes: [RecordingPasteDestination] = []
        var pauses = 0
        var cancels = 0
        let handler = RecordingShortcutModeHandler(
            canHandleShortcutAction: { true }, isRecorderVisible: { state != .idle },
            recordingState: { state },
            toggleRecorderPanel: { _, destination in finishes.append(destination); state = .transcribing },
            toggleRecordingPause: { pauses += 1; return true },
            cancelRecording: { cancels += 1 }, reserveRecordingStart: { requestID },
            startReservedRecording: { id, _ in starts.append(id); state = .recording }
        )
        await handler.handleTypingToggle { focuses.append($0) }
        #expect(starts == [requestID] && focuses == [requestID])
        await handler.handleTypingToggle { focuses.append($0) }
        #expect(finishes == [.primaryCurrentInput])
        state = .paused
        await handler.handleTypingToggle { focuses.append($0) }
        #expect(finishes == [.primaryCurrentInput, .primaryCurrentInput])
        for pending: RecordingState in [.starting, .transcribing, .enhancing, .busy] {
            state = pending
            await handler.handleTypingToggle { focuses.append($0) }
        }
        #expect(finishes.count == 2 && starts.count == 1 && focuses.count == 1)
        #expect(pauses == 0 && cancels == 0)
        handler.reset()
    }

    @Test @MainActor func typingToggleReservesMicrophoneOffBeforeStarting() async {
        let requestID = UUID()
        var calls: [String] = []
        let handler = RecordingShortcutModeHandler(
            canHandleShortcutAction: { true }, isRecorderVisible: { false },
            recordingState: { .idle }, toggleRecorderPanel: { _, _ in },
            cancelRecording: {},
            reserveRecordingStart: { calls.append("voice"); return nil },
            reserveTypingRecordingStart: { calls.append("typing"); return requestID },
            startReservedRecording: { id, _ in
                #expect(id == requestID); calls.append("start")
            }
        )
        await handler.handleTypingToggle { id in
            #expect(id == requestID); calls.append("focus")
        }
        #expect(calls == ["typing", "focus", "start"])
        handler.reset()
    }

    @Test @MainActor func typingChordFinishesWithoutRefocusingUnfocusedEditor() async throws {
        for active: RecordingState in [.recording, .paused] {
            var state = active
            var finishes: [RecordingPasteDestination] = []
            var dispositionWrites = 0
            var microphoneChanges = 0
            let window = TypingFocusProbeWindow()
            let editor = RecorderTypingTextView()
            window.contentView = editor
            let handler = RecordingShortcutModeHandler(
                canHandleShortcutAction: { true }, isRecorderVisible: { true },
                recordingState: { state },
                toggleRecorderPanel: { _, route in finishes.append(route); state = .transcribing },
                toggleRecordingPause: { microphoneChanges += 1; return true },
                setActiveRecordingCompletionDisposition: { _ in dispositionWrites += 1 },
                setActiveRecordingAutoSendDisposition: { _ in dispositionWrites += 1 },
                cancelRecording: {})
            await handler.handleTypingToggle { _ in
                Issue.record("Active finish must not request a new microphone-off start")
            }
            #expect(finishes == [.primaryCurrentInput] && state == .transcribing)
            #expect(window.focusRequests == 0 && !window.isKeyWindow)
            // Finishing clears any pending Primary gesture policy before the
            // ordinary current-input route; that reset is not a refocus or mic toggle.
            #expect(dispositionWrites == 2 && microphoneChanges == 0)
            handler.reset()
        }
    }

    @Test @MainActor func standaloneShiftTapObservesOnlyReleasedShiftWithoutSwallowingEvents() throws {
        let monitor = ShortcutMonitor()
        defer { monitor.stop() }
        var requests = 0
        monitor.start(shortcuts: [.primaryRecording: .modifierOnly(keyCode: nil,
            modifierFlags: [.shift, .control, .option])],
            onKeyDown: { _, _ in }, onKeyUp: { _, _ in },
            onStandaloneShift: { requests += 1 }, installSystemEventTap: false)
        func event(_ key: UInt16, _ flags: CGEventFlags, type: CGEventType = .flagsChanged) throws {
            let e = try #require(CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: true))
            e.type = type; e.flags = flags
            #expect(!monitor.handleCGEvent(type: type, event: e))
        }
        for key: UInt16 in [56, 60] {
            let before = requests
            try event(key, .maskShift)
            #expect(requests == before)
            try event(key, [])
            #expect(requests == before + 1)
        }
        // Capital-letter typing and a Shift-prefixed modifier chord are not
        // standalone taps. Their eventual Shift releases remain balanced too.
        try event(56, .maskShift)
        try event(0, .maskShift, type: .keyDown)
        try event(0, .maskShift, type: .keyUp)
        try event(56, [])
        try event(56, .maskShift)
        try event(59, [.maskShift, .maskControl])
        try event(59, .maskShift)
        try event(56, [])
        // Shift added before releasing the Command/Option stop is not a new tap.
        try event(56, [.maskCommand, .maskAlternate, .maskShift])
        try event(55, [.maskAlternate, .maskShift])
        try event(58, .maskShift)
        try event(56, [])
        #expect(requests == 2)
    }

    @Test @MainActor func typingStopSecondChanceShiftIsExactOneShotAndRejectsStaleResults() async {
        for rejection in ["none", "newer", "frozen", "active", "starting", "cancel", "reset", "shiftedStop", "otherStop"] {
            let stopped = RecordingSession(), replacement = RecordingSession()
            var state: RecordingState = .recording
            var pendingID: UUID? = stopped.id
            var selections: [UUID] = []
            var cancels = 0
            let handler = RecordingShortcutModeHandler(
                canHandleShortcutAction: { true }, isRecorderVisible: { true }, recordingState: { state },
                toggleRecorderPanel: { _, route in
                    #expect(route == .primaryCurrentInput)
                    stopped.phase = .transcribing; state = .idle
                }, finishRecordingToClipboard: { _ in state = .idle; return true },
                pendingClipboardOnlySessionID: { pendingID }, activeRecordingSessionID: { stopped.id },
                selectPendingClipboardOnlyCompletion: { id in
                    selections.append(id)
                    return stopped.selectPendingClipboardOnlyCompletion()
                }, armTypingClipboardOnlyCompletion: { _ in stopped.armTypingClipboardOnlyCompletion(minimumInterval: 0) },
                pendingTypingClipboardOnlySessionID: {
                    stopped.acceptsTypingClipboardOnlyCompletion ? pendingID : nil
                }, selectTypingClipboardOnlyCompletion: { id in
                    selections.append(id)
                    return stopped.selectTypingClipboardOnlyCompletion()
                }, cancelRecording: { cancels += 1 })
            if rejection != "otherStop" {
                await handler.handleTypingToggle(clipboardOnly: rejection == "shiftedStop") { _ in
                    Issue.record("Active finish must not start typing")
                }
            } else { state = .idle; stopped.phase = .transcribing }
            switch rejection {
            case "newer": pendingID = replacement.id
            case "frozen": _ = await stopped.commitTypingCompletion(); pendingID = nil
            case "active": state = .recording
            case "starting": state = .starting
            case "cancel": stopped.shouldCancel = true; pendingID = nil
            case "reset": handler.reset()
            default: break
            }
            #expect(handler.handleTypingStopSecondChanceShift() == (rejection == "none"))
            #expect(stopped.completionDisposition == (rejection == "none" ? .clipboardOnly : .normalDelivery))
            #expect(replacement.completionDisposition == .normalDelivery && cancels == 0)
            #expect(selections == (rejection == "none" ? [stopped.id] : []))
            #expect(!handler.handleTypingStopSecondChanceShift())
            handler.reset()
        }
    }

    @Test func typingToggleRequiresAllFourPhysicalKeysInEveryOrder() {
        let keys: [(UInt16, UInt)] = [(55, 0x08), (54, 0x10), (58, 0x20), (61, 0x40)]
        func orders(_ values: [(UInt16, UInt)]) -> [[(UInt16, UInt)]] {
            if values.isEmpty { return [[]] }
            return values.indices.flatMap { index in
                var rest = values; let first = rest.remove(at: index)
                return orders(rest).map { [first] + $0 }
            }
        }
        for (order, shiftHeld) in orders(keys).flatMap({ order in
            [false, true].map { (order, $0) }
        }) {
            var held: UInt = 0
            var down = false
            var actions = 0
            for (index, keyAndBit) in (order + order).enumerated() {
                let (key, bit) = keyAndBit
                if index < 4 { held |= bit } else { held &= ~bit }
                var flags = held | 0x100 // Real event's unrelated non-coalesced bit.
                if held & 0x18 != 0 { flags |= NSEvent.ModifierFlags.command.rawValue }
                if held & 0x60 != 0 { flags |= NSEvent.ModifierFlags.option.rawValue }
                if shiftHeld { flags |= NSEvent.ModifierFlags.shift.rawValue }
                let result = ShortcutMonitor.typingToggleTransition(wasDown: down,
                    keyCode: key, rawFlags: flags)
                #expect(result.dispatchKeyDown == (index == 3))
                #expect(result.suppressDownstream == (index == 3))
                if result.dispatchKeyDown { actions += 1 }
                if index == 3 {
                    #expect(!ShortcutMonitor.typingToggleTransition(wasDown: true,
                        keyCode: key, rawFlags: flags).dispatchKeyDown)
                }
                down = result.isDown
            }
            #expect(actions == 1 && !down)
        }
        let full = NSEvent.ModifierFlags([.command, .option]).rawValue | 0x78
        #expect(ShortcutMonitor.typingToggleTransition(wasDown: false, keyCode: 61,
            rawFlags: full | NSEvent.ModifierFlags.shift.rawValue).dispatchKeyDown)
        // Shift changes after the chord was consumed cannot turn one finish
        // into a second action; the four owned keys must be released first.
        for shiftFlags in [UInt(0), NSEvent.ModifierFlags.shift.rawValue] {
            let lateShift = ShortcutMonitor.typingToggleTransition(wasDown: true,
                keyCode: 56, rawFlags: full | shiftFlags)
            #expect(lateShift.isDown && !lateShift.dispatchKeyDown)
            #expect(!lateShift.suppressDownstream)
        }
        for extra in [NSEvent.ModifierFlags.control, .function] {
            #expect(!ShortcutMonitor.typingToggleTransition(wasDown: false, keyCode: 61,
                rawFlags: full | extra.rawValue).dispatchKeyDown)
        }
        // Neither both Command alone nor one Command+Option pair is ours anymore.
        for bits: UInt in [0x18, 0x28, 0x50] {
            #expect(!ShortcutMonitor.typingToggleTransition(wasDown: false, keyCode: 54,
                rawFlags: NSEvent.ModifierFlags([.command, .option]).rawValue | bits).dispatchKeyDown)
        }
    }

    @Test @MainActor func typingOffRemainsFinishableAndKeepsAuthoredText() {
        let session = RecordingSession()
        session.microphoneOff = true
        session.hasCapturedAudio = false
        #expect(session.liveRecordingState == .recording && session.canTypeInHUD)
        session.updateTypedInput("Only typed <text> & a newline\nkept")
        session.endLiveSelectionCapture()
        #expect(LiveSelectionReference.interleaving(session.liveSelectionReferences, with: "")
            == "Only typed <text> & a newline\nkept")
        #expect(!session.hasCapturedAudio)
    }

    @Test @MainActor func typingIsReadyDuringMicrophoneOffStartupWithoutRefocusingLater() async throws {
        let session = RecordingSession()
        session.liveRecordingState = .starting
        #expect(!session.canTypeInHUD)
        session.microphoneOff = true
        session.hasCapturedAudio = false
        #expect(session.canTypeInHUD)
        session.typingFocus.requestInitialFocus()
        // Exercise the real registration path: the request precedes mounting.
        let window = TypingFocusProbeWindow()
        let editor = RecorderTypingTextView()
        editor.typingFocus = session.typingFocus
        window.contentView = editor
        try await Task.sleep(nanoseconds: 20_000_000)
        #expect(window.focusRequests == 1 && !session.typingFocus.initialFocusPending)
        session.updateTypedInput("Typed before audio startup finishes")
        session.liveRecordingState = .recording
        session.typingFocus.register(editor)
        try await Task.sleep(nanoseconds: 20_000_000)
        #expect(window.focusRequests == 1)
        session.endLiveSelectionCapture()
        #expect(LiveSelectionReference.interleaving(session.liveSelectionReferences, with: "")
            == "Typed before audio startup finishes")
        #expect(!session.hasCapturedAudio)
    }

    @Test @MainActor func timingGroupsSpeechTypingAndSelectionWithoutChangingPlainPaste() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let session = RecordingSession()
        session.recordSpeechActivity("Speech first", at: start)
        session.partialTranscript = "Speech first"
        session.flushSpeechTiming()
        session.recordLiveSelection(try #require(LiveSelectionReference("a <source>")).timed(at: start.addingTimeInterval(2)))
        session.updateTypedInput("typed & exact", at: start.addingTimeInterval(3))
        session.endTypingRun()
        session.recordSpeechActivity("Speech first and later", at: start.addingTimeInterval(9))
        session.partialTranscript = "Speech first and later"
        session.endLiveSelectionCapture()
        let xml = LiveSelectionReference.interleaving(session.liveSelectionReferences,
            with: session.partialTranscript, includeTiming: true)
        #expect(xml.components(separatedBy: "<speech ").count == 3)
        #expect(xml.contains("timing=\"approximate\">\n\nSpeech first\n\n</speech>"))
        #expect(xml.contains("captured_at=\""))
        #expect(xml.contains("<typed_text start_at=\"") && xml.contains("typed &amp; exact\n\n</typed_text>"))
        #expect(!LiveSelectionReference.previewParts(session.liveSelectionReferences,
            with: session.partialTranscript).contains(.selection("timing")))
        let plain = LiveSelectionReference.interleaving(session.liveSelectionReferences.filter(\.isTypedText), with: "")
        #expect(plain == "typed & exact")
    }

    @Test @MainActor func splitSpeechUsesObservedUpdatesAcrossContextAndRecovery() throws {
        let session = RecordingSession()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        func hear(_ text: String, _ offset: TimeInterval) {
            session.recordSpeechActivity(text, at: start.addingTimeInterval(offset))
            session.partialTranscript = text
        }
        hear("first", 0)
        hear("first part", 0.5)
        let id = UUID()
        let drag = start.addingTimeInterval(1)
        let selected = try #require(LiveSelectionReference("A & <B>"))
        session.recordLiveSelection(selected.timed(at: drag).identifiedForCapture(id))
        hear("first part second", 1.5)
        session.updateTypedInput("typed", at: start.addingTimeInterval(1.6))
        session.endTypingRun()
        hear("first part second third", 2)
        let shot = try #require(LiveSelectionReference(screenshotURL: URL(fileURLWithPath: "/tmp/one & two.png")))
        session.recordLiveSelection(shot.timed(at: start.addingTimeInterval(2.5)))
        hear("first part second third fourth", 3)
        session.recordLiveSelection(selected.timed(at: start.addingTimeInterval(3.1)))
        session.recordLiveSelection(selected.timed(at: start.addingTimeInterval(3.2)))
        hear("first part second third fourth fifth", 4)
        let recovery = LiveSelectionReference.interleaving(session.liveSelectionReferencesForRecovery,
            with: session.partialTranscript, includeTiming: true)
        session.endLiveSelectionCapture(at: start.addingTimeInterval(5))
        let xml = LiveSelectionReference.interleaving(session.liveSelectionReferencesForDelivery,
            with: session.partialTranscript, includeTiming: true)
        #expect(xml == recovery)
        #expect(XMLParser(data: Data("<root>\(xml)</root>".utf8)).parse())
        let events = AgentFlowPromptViewer.events(xml)
        #expect(events.map(\.tag) == ["speech", "codex_selection", "speech",
            "typed_text", "speech", "local_screenshot", "speech", "codex_selection", "codex_selection", "speech"])
        let speech = events.filter { $0.tag == "speech" }
        #expect(speech.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) } == ["first part", "second", "third", "fourth", "fifth"])
        #expect(speech.map { $0.attributes["start_at"] } == ["1800000000.000", "1800000001.500",
                                                            "1800000002.000", "1800000003.000", "1800000004.000"])
        #expect(speech.map { $0.attributes["end_at"] } == ["1800000000.500", "1800000001.500",
                                                          "1800000002.000", "1800000003.000", "1800000004.000"])
        #expect(speech.allSatisfy { $0.attributes["timing_basis"] == "transcript_updates" })
        #expect(events[1].attributes["captured_at"] == "1800000001.000")
        #expect(!LiveSelectionReference.interleaving(session.liveSelectionReferencesForDelivery,
            with: session.partialTranscript).contains("timing_basis"))
    }

    @Test @MainActor func lateScreenshotUsesSaveTimeAcrossSpeechAndSelection() throws {
        let session = RecordingSession()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        session.recordSpeechActivity("before", at: start)
        session.partialTranscript = "before"
        session.recordSpeechActivity("before after", at: start.addingTimeInterval(2))
        session.partialTranscript = "before after"
        let selection = try #require(LiveSelectionReference("later"))
        session.recordLiveSelection(selection.timed(at: start.addingTimeInterval(3)))
        session.flushSpeechTiming()
        let shot = try #require(LiveSelectionReference(screenshotURL: URL(fileURLWithPath: "/tmp/earlier.png")))
        session.recordLiveSelection(shot.timed(at: start.addingTimeInterval(1)), spokenAnchor: "before after")
        session.endLiveSelectionCapture()
        let xml = LiveSelectionReference.interleaving(session.liveSelectionReferencesForDelivery,
            with: session.partialTranscript, includeTiming: true)
        let events = AgentFlowPromptViewer.events(xml)
        #expect(events.map(\.tag) == ["speech", "local_screenshot", "speech", "codex_selection"])
        #expect(events.filter { $0.tag == "speech" }.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) } == ["before", "after"])
        #expect(events.first?.attributes["end_at"] == "1800000000.000")
        #expect(events.last?.attributes["captured_at"] == "1800000003.000")
    }

    @Test @MainActor func delayedSelectionImageStaysAheadOfNewerScreenshot() throws {
        let session = RecordingSession()
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        let image = try #require(LiveSelectionReference(telegramSelectionImageURL: URL(fileURLWithPath: "/tmp/drag.png")))
        let shot = try #require(LiveSelectionReference(screenshotURL: URL(fileURLWithPath: "/tmp/shot.png")))
        session.recordSpeechActivity("first", at: t.addingTimeInterval(1.029))
        session.partialTranscript = "first"
        session.recordLiveSelection(shot.timed(at: t.addingTimeInterval(1.644)))
        session.recordLiveSelection(image.timed(at: t), spokenAnchor: "first")
        session.recordSpeechActivity("first next", at: t.addingTimeInterval(2))
        session.partialTranscript = "first next"
        session.endLiveSelectionCapture()
        let xml = LiveSelectionReference.interleaving(session.liveSelectionReferencesForDelivery,
            with: session.partialTranscript, includeTiming: true)
        let events = AgentFlowPromptViewer.events(xml)
        #expect(events.map { $0.tag } == ["app_selection_image", "speech", "local_screenshot", "speech"])
        #expect(events.first?.attributes["captured_at"] == "1800000000.000")
        #expect(events.last?.attributes["start_at"] == "1800000002.000")
    }

    @Test @MainActor func preStartContextAndLateTextKeepTheirCapturePositions() throws {
        let session = RecordingSession()
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        let shot = try #require(LiveSelectionReference(screenshotURL: URL(fileURLWithPath: "/tmp/shot.png")))
        let selected = try #require(LiveSelectionReference("quote"))
        session.recordSpeechActivity("one", at: t)
        session.partialTranscript = "one"
        session.recordLiveSelection(selected.timed(at: t.addingTimeInterval(-2)), precedesSpeech: true)
        session.recordLiveSelection(shot.timed(at: t.addingTimeInterval(-1)), precedesSpeech: true)
        let id = UUID()
        let drag = t.addingTimeInterval(1)
        session.recordSpeechActivity("one two", at: t.addingTimeInterval(2))
        session.partialTranscript = "one two"
        session.recordLiveSelection(selected.timed(at: drag).identifiedForCapture(id), spokenAnchor: "one two")
        session.endLiveSelectionCapture()
        let refs = session.liveSelectionReferencesForDelivery
        #expect(refs.map { $0.spokenWordCount } == [0, 0, 1, 2])
        let xml = LiveSelectionReference.interleaving(refs, with: session.partialTranscript, includeTiming: true)
        #expect(AgentFlowPromptViewer.events(xml).map { $0.tag } == [
            "codex_selection", "local_screenshot", "speech", "codex_selection", "speech"
        ])
    }

    @Test @MainActor func speechEditsRemapUpdateCountsAndKeepFinalTailBroad() throws {
        let session = RecordingSession()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        session.recordSpeechActivity("keep wrong", at: start)
        session.partialTranscript = "keep wrong"
        session.recordLiveSelection(try #require(LiveSelectionReference("quote")).timed(at: start.addingTimeInterval(1)))
        let last = "keep wrong backspace next"
        session.recordSpeechActivity(last, at: start.addingTimeInterval(2))
        session.partialTranscript = last
        session.endLiveSelectionCapture()
        let edits = SpokenBackspace.apply(last + " tail")
        let refs = session.liveSelectionReferencesForDelivery.map { $0.reanchored(after: edits) }
        let xml = LiveSelectionReference.interleaving(refs, with: edits.text, includeTiming: true)
        let speech = AgentFlowPromptViewer.events(xml).filter { $0.tag == "speech" }
        #expect(speech.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) } == ["keep", "next", "tail"])
        #expect(speech.first?.attributes["end_at"] == "1800000000.000")
        #expect(speech.last?.attributes["timing_basis"] == "run_fallback")
        #expect(speech.last?.attributes["end_at"] == "1800000002.000")
    }

    @Test @MainActor func timingFlushUsesLastActivityNotDebounceExpiryAndDoesNotDuplicate() {
        let session = RecordingSession()
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        session.recordSpeechActivity("hello", at: date)
        session.partialTranscript = "hello"
        session.recordSpeechActivity("hello", at: date.addingTimeInterval(30))
        session.flushSpeechTiming()
        session.flushSpeechTiming()
        #expect(session.liveSelectionReferences.count == 1)
        session.endLiveSelectionCapture()
        #expect(session.liveSelectionReferences.count == 1)
    }

    @Test func compactUnixTimestampsPreserveMillisecondsForEveryContextType() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000.123)
        let end = Date(timeIntervalSince1970: 1_800_000_002.987)
        let speech = LiveSelectionReference.speechTiming(after: "spoken", startedAt: start, endedAt: end)
        let typed = try #require(LiveSelectionReference(typedText: "typed"))
            .timed(at: end, startedAt: start).anchored(after: "spoken")
        let selection = try #require(LiveSelectionReference("selected"))
            .timed(at: start).anchored(after: "spoken")
        let screenshot = try #require(LiveSelectionReference(screenshotURL: URL(fileURLWithPath: "/Users/test/shot.png")))
            .timed(at: end).anchored(after: "spoken")
        let xml = LiveSelectionReference.interleaving([speech, typed, selection, screenshot],
            with: "spoken", includeTiming: true)
        #expect(xml.contains("<speech start_at=\"1800000000.123\" end_at=\"1800000002.987\" timing=\"approximate\">"))
        #expect(xml.contains("<typed_text start_at=\"1800000000.123\" end_at=\"1800000002.987\">"))
        #expect(xml.contains("captured_at=\"1800000000.123\""))
        #expect(xml.contains("captured_at=\"1800000002.987\""))
        #expect(!xml.contains("speech_segment"))
        #expect(!xml.contains("2027-"))
        #expect(xml.contains("spoken") && xml.contains("typed") && xml.contains("selected"))
    }

    @Test func finalSpeechGrowthStaysGroupedWithObservedTiming() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let end = start.addingTimeInterval(2)
        let marker = LiveSelectionReference.speechTiming(after: "first words", startedAt: start, endedAt: end)
        let selection = try #require(LiveSelectionReference("source")).anchored(after: "first words")
        let xml = LiveSelectionReference.interleaving([marker, selection],
            with: "first words and the final tail", includeTiming: true)
        #expect(xml.hasSuffix("\n\nand the final tail\n\n</speech>"))
        #expect(xml.components(separatedBy: "start_at=\"").count == 3)
        #expect(xml.components(separatedBy: "timing=\"approximate\"").count == 3)
        #expect(!xml.contains("observed_start_at") && !xml.contains("started_at"))
        let shortened = LiveSelectionReference.interleaving([marker], with: "revised", includeTiming: true)
        #expect(shortened.hasSuffix("\n\nrevised\n\n</speech>"))
        #expect(!shortened.contains("unavailable"))
        #expect(LiveSelectionReference.interleaving([marker], with: "first words and the final tail")
            == "first words\n\nand the final tail")
    }

    @Test @MainActor func shortSpeechWithoutCallbacksKeepsFrozenSessionTimestamps() {
        let session = RecordingSession()
        let finish = session.createdAt.addingTimeInterval(3)
        session.endLiveSelectionCapture(at: finish)
        let original = session.liveSelectionReferencesForDelivery
        session.endLiveSelectionCapture(at: finish.addingTimeInterval(40))
        #expect(session.liveSelectionReferencesForDelivery == original)
        #expect(session.liveSelectionReferences.isEmpty)
        let xml = LiveSelectionReference.interleaving(original, with: "Short speech", includeTiming: true)
        let stamp = { (date: Date) in String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), date.timeIntervalSince1970) }
        #expect(xml.contains("start_at=\"\(stamp(session.createdAt))\""))
        #expect(xml.contains("end_at=\"\(stamp(finish))\" timing=\"session_window\""))
        #expect(!xml.contains("unavailable"))
        #expect(LiveSelectionReference.interleaving(original, with: "Short speech") == "Short speech")
    }

    @Test @MainActor func liveSpeechTimingOutranksSessionWindowFallback() {
        let session = RecordingSession()
        session.recordSpeechActivity("Live speech", at: session.createdAt.addingTimeInterval(1))
        session.partialTranscript = "Live speech"
        session.endLiveSelectionCapture(at: session.createdAt.addingTimeInterval(3))
        #expect(session.liveSelectionReferencesForDelivery == session.liveSelectionReferences)
        let xml = LiveSelectionReference.interleaving(session.liveSelectionReferencesForDelivery,
            with: "Live speech", includeTiming: true)
        #expect(xml.contains("timing=\"approximate\""))
        #expect(!xml.contains("session_window"))
    }

    @Test @MainActor func typingOnlyNeverInventsSpeechWindow() {
        let session = RecordingSession()
        session.hasCapturedAudio = false
        session.microphoneOff = true
        session.updateTypedInput("Typed only")
        session.endLiveSelectionCapture()
        #expect(session.liveSelectionReferencesForDelivery == session.liveSelectionReferences)
        let xml = LiveSelectionReference.interleaving(session.liveSelectionReferencesForDelivery,
            with: "", includeTiming: true)
        #expect(xml.contains("<typed_text start_at="))
        #expect(!xml.contains("<speech") && !xml.contains("session_window"))
    }

    @Test @MainActor func retryPreservesOriginalSessionWindowWithoutNewDates() {
        let original = RecordingSession()
        original.endLiveSelectionCapture(at: original.createdAt.addingTimeInterval(2))
        let references = original.liveSelectionReferencesForDelivery
        let retry = RecordingSession(phase: .transcribing)
        retry.restoreLiveContextForRetry(references)
        retry.endLiveSelectionCapture(at: original.createdAt.addingTimeInterval(100))
        #expect(retry.liveSelectionReferencesForDelivery == references)
    }

    @Test func speechWithoutLiveTimingIsGroupedWithoutInventedDates() throws {
        for references in [[], [try #require(LiveSelectionReference("source"))]] {
            let xml = LiveSelectionReference.interleaving(references,
                with: "batch <speech> & text", includeTiming: true)
            #expect(xml.hasSuffix("<speech timing=\"unavailable\">\n\nbatch &lt;speech&gt; &amp; text\n\n</speech>"))
            #expect(!xml.contains("start_at=") && !xml.contains("end_at="))
        }
        #expect(LiveSelectionReference.interleaving([], with: "plain <speech>") == "plain <speech>")
    }

    @Test func readableQueuePreviewContainsOnlyAuthoredTextOnceBeforeTheTimeline() throws {
        let selection = try #require(LiveSelectionReference("quoted instructions are context"))
        let typed = try #require(LiveSelectionReference(typedText: "typed words")).anchored(after: "spoken first")
        let references = [selection, typed]
        for presentation in [LiveSelectionReference.Presentation.plain, .styledMath] {
            let result = LiveSelectionReference.interleaving(references, with: "spoken first then last",
                presentation: presentation, includeTiming: true, includeReadablePreview: true)
            let opening = presentation == .plain ? "spoken first typed words then last"
                : try #require(AuthoredTextRainbow.render("spoken first typed words then last", startIndex: 0))
            let firstSelection = LiveSelectionReference.interleaving([selection], with: "", includeTiming: true)
            let renderedSelection = presentation == .plain ? firstSelection
                : LiveSelectionStyledMath.coloredXML(firstSelection.replacingOccurrences(
                    of: #">\s+<"#, with: "><", options: .regularExpression),
                    color: LiveSelectionStyledMath.selectionColor)
            #expect(result.hasPrefix(opening + "\n\n" + renderedSelection))
            #expect(result.components(separatedBy: opening + "\n\n").count == 2)
            #expect(!result.contains("agent_flow_context") && !result.contains("authored_text_above"))
        }
        let ordinary = LiveSelectionReference.interleaving([typed], with: "spoken first then last",
            includeReadablePreview: true)
        #expect(!ordinary.contains("agent_flow_context"))
        let silent = LiveSelectionReference.interleaving([selection], with: "", includeTiming: true,
            includeReadablePreview: true)
        #expect(!silent.contains("agent_flow_context"))
    }

    @Test @MainActor func scaledPanelDragSpaceMovesWithoutActivatingOrClickingControls() throws {
        for scale: CGFloat in [0.5, 0.85, 1] {
            var stops = 0
            let panel = MiniRecorderPanel(contentRect: NSRect(x: 100, y: 100, width: 160 * scale, height: 40 * scale))
            let originalKeyWindow = NSApp.keyWindow
            defer { panel.close() }
            let host = ScaledRecorderHostingView(rootView: AnyView(HStack(spacing: 0) {
                RecorderRecordButton(recordingState: .recording, action: { stops += 1 }).frame(width: 80)
                RecorderPanelDragSurface().frame(width: 80)
            }.frame(height: 40)), scale: scale)
            panel.contentView = host
            panel.orderFrontRegardless()
            host.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            host.layoutSubtreeIfNeeded()
            let point = NSPoint(x: 120 * scale, y: 20 * scale)
            #expect(host.hitTest(point) is RecorderPanelDragView)
            func event(_ type: NSEvent.EventType, x: CGFloat) throws -> NSEvent {
                try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: point.y),
                    modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
            }
            NSApp.sendEvent(try event(.leftMouseDown, x: point.x))
            NSApp.sendEvent(try event(.leftMouseDragged, x: point.x + 30))
            NSApp.sendEvent(try event(.leftMouseUp, x: point.x))
            #expect(panel.frame.origin.x == 130)
            #expect(panel.wasDraggedByUser && stops == 0)
            #expect(NSApp.keyWindow === originalKeyWindow)
        }
    }

    @Test @MainActor func miniRecorderSitsAboveOtherFloatingUtilitiesWithoutActivation() {
        let panel = MiniRecorderPanel(contentRect: .zero)
        #expect(panel.level > .floating)
        #expect(panel.styleMask.contains(.nonactivatingPanel))
    }

    @Test func typingOnlySkipsAudioNetworkAndEmptyReturnAtProductionBoundaries() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let pipeline = try String(contentsOf: root.appendingPathComponent("VoiceInk/Transcription/Engine/TranscriptionPipeline.swift"), encoding: .utf8)
        #expect(pipeline.contains("if !hasCapturedAudio {"))
        #expect(pipeline.contains("} else if let session {"))
        #expect(pipeline.contains("if (hasCapturedAudio || shouldRespondInRecorder),"))
        let emptyGuard = try #require(pipeline.range(of: "guard let completedText = finalText"))
        let deliver = try #require(pipeline.range(of: "await delivery.deliver("))
        #expect(emptyGuard.lowerBound < deliver.lowerBound)
        let engine = try String(contentsOf: root.appendingPathComponent("VoiceInk/Transcription/Engine/VoiceInkEngine.swift"), encoding: .utf8)
        #expect(engine.contains("initiallyPaused: startedWithMicrophoneOff"))
        #expect(engine.contains("if session.microphoneOff { return }"))
        #expect(engine.contains("hasCapturedAudio: session.hasCapturedAudio"))
        let enables = engine.components(separatedBy: "try await recorder.enableMicrophoneCapture()")
        #expect(enables.count == 3)
        let captured = try #require(enables[1].range(of: "session.hasCapturedAudio = true"))
        let liveGuard = try #require(enables[1].range(of: "guard activeRecordingSession === session"))
        #expect(captured.lowerBound < liveGuard.lowerBound)
        let source = try String(contentsOf: root.appendingPathComponent("VoiceInk/Transcription/Engine/RecordingSession.swift"), encoding: .utf8)
        let resumed = try #require(source.range(of: "try await resumeMicrophone()"))
        let continuation = source[resumed.upperBound...]
        let retained = try #require(continuation.range(of: "hasCapturedAudio = true"))
        let resumeGuard = try #require(continuation.range(of: "guard canCommit()"))
        #expect(retained.lowerBound < resumeGuard.lowerBound)
    }
    @Test @MainActor func typingStartIntentBindsOnlyTheNewPrimaryReservation() async {
        let requestID = UUID()
        var state: RecordingState = .idle
        var bound: [UUID] = []
        var started: [UUID] = []
        let handler = RecordingShortcutModeHandler(
            canHandleShortcutAction: { true }, isRecorderVisible: { state != .idle },
            recordingState: { state }, toggleRecorderPanel: { _, _ in },
            cancelRecording: {}, reserveRecordingStart: { requestID },
            startReservedRecording: { id, _ in started.append(id); state = .recording }
        )
        await handler.handleKeyDown(action: .primaryRecording, eventTime: 100, mode: .toggle,
                                    didReserveStart: { bound.append($0) })
        #expect(bound == [requestID] && started == [requestID])
        await handler.handleKeyUp(action: .primaryRecording, eventTime: 100.01, mode: .toggle)
        await handler.handleKeyDown(action: .primaryRecording, eventTime: 102, mode: .toggle,
                                    didReserveStart: { bound.append($0) })
        #expect(bound == [requestID])
        handler.reset()
    }

    @Test @MainActor func liveTypingHeightGrowsBeforeBlurAndCapsAtScreenBudget() {
        let short = MiniRecorderLayoutMetrics.typingHeight(text: "hello", width: 640, maxHeight: 500)
        let long = MiniRecorderLayoutMetrics.typingHeight(text: String(repeating: "long typed line\n", count: 15), width: 640, maxHeight: 500)
        #expect(short == MiniRecorderLayoutMetrics.typedInputHeight)
        #expect(long > short)
        #expect(MiniRecorderLayoutMetrics.typingHeight(text: String(repeating: "word ", count: 900), width: 640, maxHeight: 500) == 500)
        let empty = MiniRecorderLayoutMetrics.contextHeight(parts: [], typedText: "", width: 640, maxHeight: 500)
        let active = MiniRecorderLayoutMetrics.contextHeight(parts: [], typedText: String(repeating: "line\n", count: 12), width: 640, maxHeight: 500)
        #expect(active > empty)
        #expect(active <= 500)
    }

    @Test @MainActor func emptyTypingPanelHugsOneLineInEachSection() {
        // Regression for build 347: the empty editor sat in a fixed 60pt box and
        // the preview above kept a 56pt minimum, leaving tall empty bands.
        let line = MiniRecorderLayoutMetrics.singleLineHeight
        #expect(line < MiniRecorderLayoutMetrics.liveTranscriptHeight)
        #expect(MiniRecorderLayoutMetrics.typingHeight(text: "", width: 688, maxHeight: 500) == line)
        #expect(MiniRecorderLayoutMetrics.contextHeight(
            parts: [], typedText: "", width: 688, maxHeight: 500
        ) == line * 2)
        // Without an editor (after stop) the long-standing preview minimum stays.
        #expect(MiniRecorderLayoutMetrics.contextHeight(
            parts: [.speech("Hello")], typedText: nil, width: 688, maxHeight: 500
        ) == MiniRecorderLayoutMetrics.liveTranscriptHeight)
    }

    @Test @MainActor func trailingNewlineAndNarrowerEditorIncreaseHeight() {
        let text = "one\ntwo\nthree"
        #expect(MiniRecorderLayoutMetrics.typingHeight(text: text + "\n", width: 640, maxHeight: 500)
            > MiniRecorderLayoutMetrics.typingHeight(text: text, width: 640, maxHeight: 500))
        let prose = String(repeating: "a few typed words ", count: 30)
        #expect(MiniRecorderLayoutMetrics.typingHeight(text: prose, width: 300, maxHeight: 1000)
            > MiniRecorderLayoutMetrics.typingHeight(text: prose, width: 640, maxHeight: 1000))
    }

    @Test @MainActor func mirroredEditorReplacementCannotOptVoiceSessionIntoTyping() async throws {
        let first = RecordingSession()
        let second = RecordingSession()
        let window = TypingFocusProbeWindow()
        func input(_ session: RecordingSession) -> RecorderTypedInput {
            RecorderTypedInput(text: .constant(""), focusRequest: UUID(),
                onEndEditing: {}, typingFocus: session.typingFocus)
        }
        let host = NSHostingView(rootView: input(first))
        host.frame = NSRect(x: 0, y: 0, width: 640, height: 80)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(nanoseconds: 30_000_000)
        #expect(window.focusRequests == 0 && !first.typingFocus.isEnabled)

        // SwiftUI can reuse this representable/coordinator for a new live card.
        // Its freshly initialized presentation token is not a click to type.
        host.rootView = input(second)
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(nanoseconds: 50_000_000)
        #expect(window.focusRequests == 0)
        #expect(!second.typingFocus.isEnabled)
        first.typingFocus.disable(releaseKeyboard: false)
        second.typingFocus.disable(releaseKeyboard: false)
    }

    @Test @MainActor func explicitHUDClickFocusUsesSessionGuardsAndStopsAtFinish() async throws {
        let session = RecordingSession()
        let window = TypingFocusProbeWindow()
        func input(_ token: UUID?) -> RecorderTypedInput {
            RecorderTypedInput(text: .constant(""), focusRequest: token,
                onEndEditing: {}, typingFocus: session.typingFocus)
        }
        let host = NSHostingView(rootView: input(nil))
        host.frame = NSRect(x: 0, y: 0, width: 640, height: 80)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(nanoseconds: 30_000_000)
        #expect(window.focusRequests == 0 && !session.typingFocus.isEnabled)

        let click = UUID()
        host.rootView = input(click)
        host.layoutSubtreeIfNeeded()
        try await waitForCompletion { window.focusRequests == 1 && session.typingFocus.isEnabled }
        #expect(window.focusRequests == 1 && session.typingFocus.isEnabled)
        host.rootView = input(click)
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(nanoseconds: 20_000_000)
        #expect(window.focusRequests == 1)

        window.dropFocus()
        session.phase = .transcribing
        session.typingFocus.disable(releaseKeyboard: false)
        host.rootView = input(UUID())
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(nanoseconds: 40_000_000)
        #expect(window.focusRequests == 1 && !session.typingFocus.isEnabled)
    }

    @Test func voiceHUDHasNoSyntheticFocusRequestOrDirectUpdateFocus() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let components = try String(contentsOf: root.appendingPathComponent("VoiceInk/Views/Recorder/RecorderComponents.swift"))
        #expect(components.contains("@State private var typingFocusRequest: UUID? = nil"))
        let source = try String(contentsOf: root.appendingPathComponent("VoiceInk/Views/Recorder/RecorderTypedInput.swift"))
        let start = try #require(source.range(of: "func updateNSView("))
        let end = try #require(source.range(of: "final class RecorderTypingTextView", range: start.upperBound..<source.endIndex))
        let update = source[start.lowerBound..<end.lowerBound]
        #expect(update.contains("guard sameSession else"))
        #expect(update.contains("coordinator?.parent.typingFocus === typingFocus"))
        #expect(update.contains("requestInitialFocus(preferredEditor: editor)"))
        #expect(!update.contains("makeKey()") && !update.contains("makeFirstResponder("))
    }

    @Test @MainActor func focusIsOptInAndFinishDisarmsIt() throws {
        let session = RecordingSession()
        session.recordLiveSelection(try #require(LiveSelectionReference("before typing")))
        #expect(!session.typingFocus.isEnabled)
        let editor = RecorderTypingTextView()
        session.typingFocus.enable(editor)
        #expect(session.typingFocus.isEnabled)
        session.recordLiveSelection(try #require(LiveSelectionReference("after typing")))
        #expect(session.typingFocus.isEnabled)
        session.typingFocus.disable(releaseKeyboard: false)
        session.recordLiveSelection(try #require(LiveSelectionReference("after unfocus")))
        #expect(!session.typingFocus.isEnabled)
        session.typingFocus.enable(editor)
        session.endLiveSelectionCapture()
        #expect(!session.typingFocus.isEnabled)
    }

    @Test @MainActor func initialFocusCannotArmFinishedSessionOrSurviveUnfocus() {
        let finished = RecordingSession(phase: .transcribing)
        finished.typingFocus.requestInitialFocus()
        #expect(!finished.typingFocus.isEnabled)
        let active = RecordingSession()
        active.typingFocus.requestInitialFocus()
        #expect(active.typingFocus.initialFocusPending)
        active.typingFocus.disable(releaseKeyboard: false)
        #expect(!active.typingFocus.initialFocusPending)
        #expect(!active.typingFocus.isEnabled)
    }

    @Test @MainActor func typingBoxTellsCodexHelperOnlyWhileItWillTakeTheKeyboardBack() {
        var automaticReturn = true
        var canReturn = true
        var posted: [Bool] = []
        let focus = RecorderTypingFocus(automaticReturnEnabled: { automaticReturn },
                                        canAutomaticallyReturn: { canReturn },
                                        postKeyboardReturnState: { posted.append($0) })
        focus.requestInitialFocus()
        focus.requestInitialFocus()
        #expect(posted == [true]) // Repeating the same state must not post again.

        canReturn = false // Speech turned on: Codex's caret is left alone, so the helper must focus as usual.
        focus.publishKeyboardReturnState()
        #expect(posted == [true, false])

        canReturn = true
        focus.publishKeyboardReturnState()
        focus.disable(releaseKeyboard: false)
        #expect(posted == [true, false, true, false])

        automaticReturn = false // The hidden opt-out means the box never takes the keyboard back.
        focus.requestInitialFocus()
        #expect(posted == [true, false, true, false])
    }

    @Test func bothMicrophoneFlagsRepublishTheTypingBoxKeyboardState() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("VoiceInk/Transcription/Engine/RecordingSession.swift"), encoding: .utf8)
        for flag in ["var microphoneOff = false {", "var microphoneTransitionPending = false {"] {
            let start = try #require(source.range(of: flag))
            let observer = String(source[start.upperBound...].prefix(260))
            #expect(observer.contains("typingFocus.publishKeyboardReturnState()"), "\(flag) must republish")
        }
    }

    @Test @MainActor func automaticTypingFocusReturnCanBeDisabledWithoutDisablingExplicitFocus() async throws {
        let defaults = try #require(UserDefaults(suiteName: "AgentFlow.Focus.\(UUID())"))
        #expect(RecorderTypingFocus.automaticReturnEnabled(in: defaults))
        defaults.set(false, forKey: RecorderTypingFocus.automaticReturnDefaultsKey)
        let focus = RecorderTypingFocus(automaticReturnEnabled: {
            RecorderTypingFocus.automaticReturnEnabled(in: defaults)
        })
        let window = TypingFocusProbeWindow()
        let editor = RecorderTypingTextView()
        window.contentView = editor
        focus.register(editor)
        focus.enable(editor)
        #expect(focus.isEnabled)
        focus.returnAfterContext()
        try await Task.sleep(nanoseconds: 20_000_000)
        #expect(window.focusRequests == 0)

        // The keyboard typing shortcut is an explicit request, not the disabled
        // automatic return after selecting text or taking a screenshot.
        focus.requestInitialFocus()
        try await waitForCompletion { window.focusRequests == 1 && !focus.initialFocusPending }
        #expect(window.focusRequests == 1 && !focus.initialFocusPending)
        focus.returnAfterContext()
        try await Task.sleep(nanoseconds: 20_000_000)
        #expect(window.focusRequests == 1)
        focus.disable(releaseKeyboard: false)
    }

    @Test @MainActor func acceptedSelectionAndScreenshotReturnOnlyEngagedTypingFocus() async throws {
        let session = RecordingSession()
        session.microphoneOff = true
        let window = TypingFocusProbeWindow()
        let editor = RecorderTypingTextView()
        window.contentView = editor
        let selection = try #require(LiveSelectionReference("captured exact selection"))
        let screenshot = try #require(LiveSelectionReference(screenshotURL:
            URL(fileURLWithPath: "/Users/test/Screenshot.png")))
        session.recordLiveSelection(selection)
        try await Task.sleep(nanoseconds: 20_000_000)
        #expect(window.focusRequests == 0)
        session.typingFocus.enable(editor)
        session.recordLiveSelection(selection)
        try await waitForCompletion { window.focusRequests == 1 }
        #expect(window.focusRequests == 1)
        session.recordLiveSelection(screenshot)
        try await waitForCompletion { window.focusRequests == 2 }
        #expect(window.focusRequests == 2)
        session.typingFocus.disable(releaseKeyboard: false)
        session.recordLiveSelection(selection)
        try await Task.sleep(nanoseconds: 20_000_000)
        #expect(window.focusRequests == 2)
    }

    @Test @MainActor func voiceCaptureNeverAutomaticallyReturnsAfterHUDTypingOptIn() async throws {
        let session = RecordingSession()
        let window = TypingFocusProbeWindow()
        let editor = RecorderTypingTextView()
        window.contentView = editor
        session.typingFocus.enable(editor)
        session.recordLiveSelection(try #require(LiveSelectionReference("voice selection")))
        session.recordLiveSelection(try #require(LiveSelectionReference(screenshotURL:
            URL(fileURLWithPath: "/Users/test/Screenshot.png"))))
        try await Task.sleep(nanoseconds: 30_000_000)
        #expect(window.focusRequests == 0)
        // Explicit click/shortcut intent is separate from automatic context return.
        session.typingFocus.requestInitialFocus(preferredEditor: editor)
        try await waitForCompletion { window.focusRequests == 1 }
        #expect(window.focusRequests == 1)
        session.typingFocus.disable(releaseKeyboard: false)
    }

    @Test @MainActor func resumeRestoresMicAtPauseAcrossTypingAndVoiceCycles() async throws {
        let session = RecordingSession()
        session.microphoneOff = true
        session.hasCapturedAudio = false
        session.updateTypedInput("keep this draft")
        var events: [String] = []
        session.prepareMicrophoneTranscription = { events.append("prepare") }
        @MainActor func toggle() async throws {
            let changed = try await session.changePause(stillOwnsCapture: { true },
                pauseMicrophone: { events.append("pause") },
                resumeMicrophone: { events.append("resume") })
            #expect(changed && !session.microphoneTransitionPending)
        }
        for _ in 0..<2 {
            try await toggle()
            #expect(session.liveRecordingState == .paused && session.microphoneOff)
            try await toggle()
            #expect(session.liveRecordingState == .recording && session.microphoneOff)
            #expect(!session.hasCapturedAudio && events.isEmpty)
            #expect(session.prepareMicrophoneTranscription != nil)
        }
        // The user now turns the mic on, then later mutes it again.
        session.microphoneOff = false
        session.hasCapturedAudio = true
        try await toggle()
        #expect(session.liveRecordingState == .paused && session.microphoneOff)
        try await toggle()
        #expect(session.liveRecordingState == .recording && !session.microphoneOff)
        #expect(events == ["pause", "resume", "prepare"])
        session.microphoneOff = true
        try await toggle()
        try await toggle()
        #expect(events == ["pause", "resume", "prepare"])
        #expect(session.microphoneOff && session.hasCapturedAudio)
        #expect(session.typedInput == "keep this draft")
    }

    @Test @MainActor func failedResumeKeepsPauseAndStopStillOwnsInFlightAudio() async throws {
        let session = RecordingSession()
        let paused = try await session.changePause(stillOwnsCapture: { true },
            pauseMicrophone: {}, resumeMicrophone: {})
        #expect(paused && session.microphoneOff)
        do {
            _ = try await session.changePause(stillOwnsCapture: { true },
                pauseMicrophone: {}, resumeMicrophone: { throw CocoaError(.fileReadUnknown) })
            Issue.record("The hardware failure must reach the caller")
        } catch is CocoaError {}
        #expect(session.liveRecordingState == .paused && !session.microphoneTransitionPending)
        session.hasCapturedAudio = false
        var duplicate = false
        let completed = try await session.changePause(stillOwnsCapture: { true },
            pauseMicrophone: {}, resumeMicrophone: {
                duplicate = try await session.changePause(stillOwnsCapture: { true },
                    pauseMicrophone: {}, resumeMicrophone: { Issue.record("Duplicate hardware start") })
                session.phase = .transcribing
            })
        #expect(!completed && !duplicate && session.hasCapturedAudio)
        #expect(session.phase == .transcribing && !session.microphoneTransitionPending)
    }

    @Test @MainActor func pauseIgnoresHighlightsInEveryAppButAllowsDeliberateTyping() async throws {
        let session = RecordingSession()
        let window = TypingFocusProbeWindow()
        let editor = RecorderTypingTextView()
        window.contentView = editor
        session.typingFocus.enable(editor)
        defer { session.typingFocus.disable(releaseKeyboard: false) }
        session.microphoneOff = true
        let pause = try await session.changePause(stillOwnsCapture: { true },
            pauseMicrophone: { Issue.record("Typing has no mic to pause") }, resumeMicrophone: {})
        #expect(pause)
        let source = RecorderTypingFocus.ContextReturn.selection(gestureStartedAt: Date())
        let text = try #require(LiveSelectionReference("selected text"))
        session.recordLiveSelection(text, focusReturn: source)
        session.recordLiveSelection(text)
        try #require(LiveSelectionCapture.returnsTypingFocusAfterEmptyRead(
            clickCount: 3, isCodex: true, precedesSpeech: false))
        session.typingFocus.returnAfterContext(source)
        session.typingFocus.returnAfterContext(.automatic)
        try await Task.sleep(nanoseconds: 30_000_000)
        #expect(session.liveSelectionReferences.isEmpty && window.focusRequests == 0)
        session.typingFocus.requestInitialFocus(preferredEditor: editor)
        try await waitForCompletion { window.focusRequests == 1 }
        #expect(window.firstResponder === editor)
        session.updateTypedInput("intentional typing")
        #expect(session.typedInput == "intentional typing")
    }

    @Test @MainActor func queuedAndLateCodexReturnsCannotCrossPauseAndResume() async throws {
        let session = RecordingSession()
        session.microphoneOff = true
        let window = TypingFocusProbeWindow()
        let editor = RecorderTypingTextView()
        window.contentView = editor
        session.typingFocus.enable(editor)
        defer { session.typingFocus.disable(releaseKeyboard: false) }
        let started = Date()
        let source = RecorderTypingFocus.ContextReturn.selection(gestureStartedAt: started)
        let text = try #require(LiveSelectionReference("captured during a gesture"))
        session.recordLiveSelection(text, focusReturn: source)
        session.liveRecordingState = .paused
        try await Task.sleep(nanoseconds: 30_000_000)
        #expect(window.focusRequests == 0)

        let duringPause = Date()
        session.liveRecordingState = .recording
        session.recordLiveSelection(text, focusReturn: .selection(gestureStartedAt: duringPause))
        try await Task.sleep(nanoseconds: 30_000_000)
        #expect(window.focusRequests == 0 && session.liveSelectionReferences.count == 1)
        // Even when both transitions finish before the queued task runs.
        session.typingFocus.returnAfterContext(.selection(gestureStartedAt: Date()))
        session.liveRecordingState = .paused
        session.liveRecordingState = .recording
        try await Task.sleep(nanoseconds: 30_000_000)
        #expect(window.focusRequests == 0)
        session.recordLiveSelection(text, focusReturn: .selection(gestureStartedAt: Date()))
        try await waitForCompletion { window.focusRequests == 1 }
        #expect(window.firstResponder === editor)
    }

    @Test @MainActor func queuedTypingReturnCannotCrossIntoVoiceOrMicrophoneStartup() async throws {
        for microphoneStarting in [false, true] {
            let session = RecordingSession()
            session.microphoneOff = true
            let window = TypingFocusProbeWindow()
            let editor = RecorderTypingTextView()
            window.contentView = editor
            session.typingFocus.enable(editor)
            session.recordLiveSelection(try #require(LiveSelectionReference("typing selection")))
            if microphoneStarting { session.microphoneTransitionPending = true }
            else { session.microphoneOff = false }
            try await Task.sleep(nanoseconds: 30_000_000)
            #expect(window.focusRequests == 0)
            session.typingFocus.disable(releaseKeyboard: false)
        }
    }

    @Test @MainActor func automaticTypingFocusReturnRechecksFlagAndFinishAtFocusBoundary() async throws {
        var enabled = true
        let focus = RecorderTypingFocus(automaticReturnEnabled: { enabled })
        let window = TypingFocusProbeWindow()
        let editor = RecorderTypingTextView()
        window.contentView = editor
        focus.enable(editor)
        #expect(focus.isEnabled)
        focus.returnAfterContext()
        enabled = false
        try await Task.sleep(nanoseconds: 20_000_000)
        #expect(window.focusRequests == 0)
        enabled = true
        focus.returnAfterContext()
        try await waitForCompletion { window.focusRequests == 1 }
        #expect(window.focusRequests == 1)
        focus.returnAfterContext()
        focus.disable(releaseKeyboard: false)
        try await Task.sleep(nanoseconds: 20_000_000)
        #expect(window.focusRequests == 1 && !focus.isEnabled)
    }

    @Test @MainActor func contextReturnWaitsForMouseReleaseAndVerifiesKeyboardOwnership() async throws {
        var held = true
        var heldChecks = 0
        let focus = RecorderTypingFocus(mouseButtonsPressed: {
            heldChecks += 1
            return held
        }, retryDelay: 5_000_000)
        let window = TypingFocusProbeWindow()
        window.refusedFocusAttempts = 1
        let editor = RecorderTypingTextView()
        window.contentView = editor
        focus.enable(editor)
        focus.returnAfterContext()
        try await waitForCompletion { heldChecks > 0 }
        #expect(window.focusRequests == 0)
        held = false
        try await waitForCompletion { window.focusRequests == 2 && window.isKeyWindow && window.firstResponder === editor }
        #expect(window.focusRequests == 2)
        #expect(window.isKeyWindow && window.firstResponder === editor)
        try await Task.sleep(nanoseconds: 20_000_000)
        #expect(window.focusRequests == 2) // no focus chasing after success
        focus.disable(releaseKeyboard: false)
    }

    @Test @MainActor func initialCodeSelectionFinishesBeforeAutomaticTypingFocus() async throws {
        let (events, completion) = AsyncStream<Void>.makeStream()
        let read = Task { for await _ in events { return } }
        let focus = RecorderTypingFocus(retryDelay: 5_000_000)
        let window = TypingFocusProbeWindow()
        let editor = RecorderTypingTextView()
        window.contentView = editor
        focus.finishInitialSelectionBeforeFocusing(read)
        focus.requestInitialFocus()
        focus.register(editor)
        focus.returnAfterContext() // Coalescing must retain the same read boundary.
        try await Task.sleep(nanoseconds: 20_000_000)
        #expect(window.focusRequests == 0 && focus.initialFocusPending)
        completion.finish()
        try await waitForCompletion { window.focusRequests == 1 && window.firstResponder === editor }
        #expect(window.focusRequests == 1 && window.firstResponder === editor)
        focus.disable(releaseKeyboard: false)
    }

    @Test @MainActor func canceledInitialSelectionWaitCannotRefocusAFinishedSession() async throws {
        let (events, completion) = AsyncStream<Void>.makeStream()
        let read = Task { for await _ in events { return } }
        let focus = RecorderTypingFocus(retryDelay: 5_000_000)
        let window = TypingFocusProbeWindow()
        let editor = RecorderTypingTextView()
        window.contentView = editor
        focus.finishInitialSelectionBeforeFocusing(read)
        focus.requestInitialFocus()
        focus.register(editor)
        focus.disable(releaseKeyboard: false)
        completion.finish()
        try await Task.sleep(nanoseconds: 40_000_000)
        #expect(window.focusRequests == 0 && !focus.isEnabled)
    }

    @Test @MainActor func initialSelectionCannotDropFocusWhileEditorIsMounting() async throws {
        let focus = RecorderTypingFocus(retryDelay: 5_000_000)
        focus.requestInitialFocus()
        focus.returnAfterContext()
        try await Task.sleep(nanoseconds: 15_000_000)
        let window = TypingFocusProbeWindow()
        let editor = RecorderTypingTextView()
        window.contentView = editor
        focus.register(editor)
        try await waitForCompletion { window.focusRequests == 1 && !focus.initialFocusPending }
        #expect(window.focusRequests == 1 && !focus.initialFocusPending)
        #expect(window.firstResponder === editor)
        focus.disable(releaseKeyboard: false)
    }

    @Test @MainActor func contextReturnIsBoundedCoalescedAndCancelledOnFinish() async throws {
        var held = true
        var checks = 0
        let focus = RecorderTypingFocus(mouseButtonsPressed: {
            checks += 1
            return held
        }, retryDelay: 5_000_000, maximumAttempts: 3)
        let window = TypingFocusProbeWindow()
        let editor = RecorderTypingTextView()
        window.contentView = editor
        focus.enable(editor)
        focus.returnAfterContext()
        focus.returnAfterContext()
        try await waitForCompletion { checks == 3 }
        #expect(checks == 3 && window.focusRequests == 0)
        held = false
        try await Task.sleep(nanoseconds: 15_000_000)
        #expect(window.focusRequests == 0) // expired context does not steal focus later
        focus.returnAfterContext()
        focus.disable(releaseKeyboard: false)
        try await Task.sleep(nanoseconds: 15_000_000)
        #expect(window.focusRequests == 0)
    }

    @Test func unfocusControlAndItsEmptyGutterAreRemoved() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let components = try String(contentsOf: root.appendingPathComponent("VoiceInk/Views/Recorder/RecorderComponents.swift"))
        let editor = try String(contentsOf: root.appendingPathComponent("VoiceInk/Views/Recorder/RecorderTypedInput.swift"))
        let metrics = try String(contentsOf: root.appendingPathComponent("VoiceInk/Views/Recorder/MiniRecorderPanel.swift"))
        #expect(!components.contains("RecorderTypingFocusControl("))
        #expect(!editor.contains("Button(\"Unfocus\""))
        #expect(!metrics.contains("typedInputControlWidth"))
    }

    @Test func commandExtendedPrimaryChordKeepsOnePressAndForwardsReleases() {
        let shortcut = Shortcut.modifierOnly(keyCode: nil, modifierFlags: [.shift, .control, .option])
        #expect(ShortcutMonitor.supportsTypingVariant(shortcut))
        #expect(ShortcutMonitor.isTypingModifierChord([.shift, .control, .option, .command]))
        for commandFirst in [false, true] {
            var down = false
            var starts = 0
            var stops = 0
            let keys: [(UInt16, NSEvent.ModifierFlags)] = commandFirst ? [
                (55, [.command]), (56, [.command, .shift]), (59, [.command, .shift, .control]),
                (58, [.command, .shift, .control, .option]), (55, [.shift, .control, .option]),
                (58, [.shift, .control]), (59, [.shift]), (56, [])
            ] : [
                (56, [.shift]), (59, [.shift, .control]), (58, [.shift, .control, .option]),
                (55, [.command, .shift, .control, .option]), (55, [.shift, .control, .option]),
                (58, [.shift, .control]), (59, [.shift]), (56, [])
            ]
            for (index, event) in keys.enumerated() {
                let result = ShortcutMonitor.typingAwareModifierTransition(shortcut: shortcut,
                    typingVariant: true, wasDown: down, keyCode: event.0, modifierFlags: event.1)
                down = result.isDown
                if result.dispatchKeyDown { starts += 1 }
                if result.dispatchKeyUp { stops += 1 }
                if index >= 4 { #expect(!result.suppressDownstream) }
            }
            #expect(starts == 1 && stops == 1 && !down)
        }
    }

    @Test @MainActor func nativeEditorKeepsInsertedNewlinesInOneRunAndBlurSealsOnlyOnce() {
        let session = RecordingSession()
        let input = RecorderTypedInput(
            text: Binding(get: { session.typedInput }, set: { session.updateTypedInput($0) }),
            focusRequest: UUID(), onEndEditing: { session.endTypingRun() }
        )
        let coordinator = input.makeCoordinator()
        let editor = RecorderTypingTextView(frame: NSRect(x: 0, y: 0, width: 640, height: 60))
        editor.isRichText = false
        editor.delegate = coordinator
        editor.onEndEditing = input.onEndEditing
        // Programmatic/pasted newlines are text, not a Return key commit.
        editor.insertText("line one", replacementRange: NSRange(location: 0, length: 0))
        editor.insertNewline(nil)
        editor.insertText("line two", replacementRange: editor.selectedRange())
        #expect(session.typedInput == "line one\nline two")
        #expect(session.phase == .recording)
        _ = editor.resignFirstResponder()
        _ = editor.resignFirstResponder()
        #expect(session.typedInput.isEmpty)
        #expect(session.liveSelectionReferences.count == 1)
        #expect(LiveSelectionReference.interleaving(session.liveSelectionReferences, with: "") == "line one\nline two")
        #expect(session.phase == .recording)
    }

    @Test @MainActor func returnCommitsEachRunAtItsOwnSpeechAndRespectsIMEAndMirrors() throws {
        let session = RecordingSession()
        func makeEditor() -> (RecorderTypingTextView, RecorderTypedInput.Coordinator) {
            let input = RecorderTypedInput(
                text: Binding(get: { session.typedInput }, set: { session.updateTypedInput($0) }),
                focusRequest: UUID(), onEndEditing: { session.endTypingRun() })
            let coordinator = input.makeCoordinator()
            let editor = RecorderTypingTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 60))
            editor.isRichText = false
            editor.delegate = coordinator
            editor.onEndEditing = input.onEndEditing
            return (editor, coordinator)
        }
        let panel = MiniRecorderPanel(contentRect: NSRect(x: 100, y: 100, width: 400, height: 80))
        let (editor, coordinator) = makeEditor()
        // A second monitor's mirrored editor shares the session but is not focused.
        let (mirror, mirrorCoordinator) = makeEditor()
        panel.contentView = editor
        panel.orderFrontRegardless()
        panel.makeKey()
        panel.makeFirstResponder(editor)
        defer { panel.orderOut(nil); panel.close(); _ = coordinator; _ = mirrorCoordinator }
        func key(_ code: UInt16, _ flags: NSEvent.ModifierFlags = []) throws -> NSEvent {
            try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                timestamp: 1, windowNumber: panel.windowNumber, context: nil, characters: "\r",
                charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: code))
        }
        func type(_ text: String) { editor.insertText(text, replacementRange: editor.selectedRange()) }

        session.partialTranscript = "spoken before"
        type("first run")
        session.partialTranscript = "spoken before and during typing"
        mirror.string = session.typedInput // SwiftUI mirror update
        try editor.keyDown(with: key(36))
        // The mirror's own end callback (or a later blur) commits nothing twice.
        mirror.string = session.typedInput
        _ = mirror.resignFirstResponder()
        session.endTypingRun()
        #expect(session.liveSelectionReferences.filter(\.isTypedText).count == 1)

        // An input method owns Return while it has marked (composing) text. What
        // AppKit then does with the key depends on the host's input source, so
        // assert only that this run was neither committed nor cleared.
        type("second ")
        editor.setMarkedText("かな", selectedRange: NSRange(location: 2, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(editor.hasMarkedText())
        try editor.keyDown(with: key(36))
        #expect(session.liveSelectionReferences.filter(\.isTypedText).count == 1)
        #expect(editor.string.hasPrefix("second "))
        editor.unmarkText()
        editor.didChangeText()
        let secondRun = session.typedInput
        #expect(secondRun.hasPrefix("second ") && secondRun == editor.string)
        session.partialTranscript = "spoken before and during typing then after"
        try editor.keyDown(with: key(76, .numericPad))
        #expect(session.typedInput.isEmpty && panel.firstResponder === editor)

        let plain = LiveSelectionReference.interleaving(session.liveSelectionReferences,
            with: "spoken before and during typing then after")
        #expect(plain == "spoken before and during typing\n\nfirst run\n\nthen after\n\n" + secondRun)
        #expect(session.phase == .recording && session.liveRecordingState == .recording)
    }

    @Test func typedProseIsVerbatimAndDoesNotConsumeSelectionNumbers() throws {
        let typed = try #require(LiveSelectionReference(typedText: "Use <T> & keep\nthese words."))
        let selection = try #require(LiveSelectionReference("a source"))
        let message = LiveSelectionReference.interleaving([typed, selection], with: "")
        #expect(message.hasPrefix("Use <T> & keep\nthese words.\n\n"))
        #expect(message.contains("<codex_selection index=\"1\""))
        #expect(typed.isTypedText && !typed.isSelection)
        #expect(LiveSelectionReference(typedText: " \n\t") == nil)
        #expect(LiveSelectionReference.previewParts([typed], with: "") == [
            .speech("Use <T> & keep\nthese words.")
        ])
    }

    @Test @MainActor func typingEditsOneRunAndRecognitionCannotOverwriteIt() {
        let session = RecordingSession()
        session.partialTranscript = "Speech first"
        session.updateTypedInput("typed")
        session.updateTypedInput("typed words")
        session.partialTranscript = "Speech first and later"
        #expect(session.typedInput == "typed words")
        // The editable run has no timeline position until it is committed.
        #expect(session.liveSelectionReferences.isEmpty)
        #expect(session.liveContextPreviewReferences.isEmpty)
        // Recovery treats the snapshot as the commit: after all speech so far.
        #expect(LiveSelectionReference.interleaving(
            session.liveSelectionReferencesForRecovery, with: session.partialTranscript
        ) == "Speech first and later\n\ntyped words")
        // Enter/blur commits at the speech observed now, never the first keystroke.
        session.endTypingRun()
        session.partialTranscript = "Speech first and later revised again"
        #expect(LiveSelectionReference.interleaving(
            session.liveSelectionReferences, with: session.partialTranscript
        ) == "Speech first and later\n\ntyped words\n\nrevised again")
    }

    @Test @MainActor func blurOnlySealsTypingAndNeverFinishesDictation() {
        let session = RecordingSession()
        session.updateTypedInput("first segment")
        session.endTypingRun()
        session.endTypingRun()
        #expect(session.phase == .recording)
        #expect(session.liveRecordingState == .recording)
        #expect(session.typedInput.isEmpty)
        #expect(session.liveContextPreviewReferences.count == 1)
        session.updateTypedInput("next segment")
        #expect(LiveSelectionReference.interleaving(
            session.liveSelectionReferencesForRecovery, with: ""
        ) == "first segment\n\nnext segment")
    }

    @Test @MainActor func typingHighlightsAndScreenshotsKeepCaptureOrderWithoutSpeech() throws {
        let session = RecordingSession()
        session.updateTypedInput("Before")
        session.recordLiveSelection(try #require(LiveSelectionReference("highlight one")))
        session.updateTypedInput("Between")
        session.recordLiveSelection(try #require(LiveSelectionReference(
            screenshotURL: URL(fileURLWithPath: "/tmp/screenshot.png")
        )))
        session.recordLiveSelection(try #require(LiveSelectionReference("highlight two")))
        session.updateTypedInput("After")
        session.endTypingRun()
        let message = LiveSelectionReference.interleaving(session.liveSelectionReferences, with: "")
        let markers = ["Before", "highlight one", "Between", "<local_screenshot", "highlight two", "After"]
        let positions = try markers.map { try #require(message.range(of: $0)).lowerBound }
        #expect(zip(positions, positions.dropFirst()).allSatisfy { $0 < $1 })
        #expect(message.contains("<codex_selection index=\"2\""))
        #expect(session.liveSelectionReferences.count == 6)
    }

    @Test @MainActor func deletingActiveTypingDoesNotDeleteEarlierContext() throws {
        let session = RecordingSession()
        session.recordLiveSelection(try #require(LiveSelectionReference("keep this")))
        session.updateTypedInput("remove this")
        session.updateTypedInput("")
        #expect(session.liveSelectionReferencesForRecovery.count == 1)
        session.updateTypedInput("replacement")
        #expect(session.liveSelectionReferencesForRecovery.count == 2)
        session.endTypingRun()
        #expect(session.liveSelectionReferences.count == 2)
        #expect(session.liveSelectionReferences.first?.isSelection == true)
        let message = LiveSelectionReference.interleaving(session.liveSelectionReferences, with: "")
        #expect(message.hasSuffix("replacement") && !message.contains("remove this"))
    }

    @Test @MainActor func typedRunsLandAtCommitAcrossSpeechHighlightAndCaptureEnd() throws {
        // Ethan, 2026-10-10: prose typed while speaking must enter the timeline
        // where it is committed (Enter, leaving the editor, accepted context, or
        // finishing), not where its first character was typed.
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        let session = RecordingSession()
        let provider: any RecorderStateProvider = session
        func hear(_ text: String, _ offset: TimeInterval) {
            session.recordSpeechActivity(text, at: t.addingTimeInterval(offset))
            session.partialTranscript = text
        }
        hear("Before typing", 0)
        session.updateTypedInput("first", at: t.addingTimeInterval(1))
        hear("Before typing while I type", 2)
        session.updateTypedInput("first run", at: t.addingTimeInterval(3))
        hear("Before typing while I type this sentence", 4)
        provider.endTypingRun() // Enter
        provider.endTypingRun() // a later blur or mirrored end callback
        hear("Before typing while I type this sentence and then more", 5)
        session.updateTypedInput("second run", at: t.addingTimeInterval(6))
        hear("Before typing while I type this sentence and then more words", 7)
        // The highlight's read finishes after one more partial; its gesture-time
        // anchor also places the prose run that it ended.
        session.recordLiveSelection(try #require(LiveSelectionReference("highlighted source"))
            .timed(at: t.addingTimeInterval(6.5)),
            spokenAnchor: "Before typing while I type this sentence and then more")
        session.updateTypedInput("third run", at: t.addingTimeInterval(8))
        session.updateTypedInput("third run", at: t.addingTimeInterval(8.5)) // flush, not an edit

        // HUD: committed runs inline in order; the open run only in its editor.
        #expect(session.liveContextPreviewParts == [
            .speech("Before typing while I type this sentence"), .speech("first run"),
            .speech("and then more"), .speech("second run"),
            .selection("“highlighted source”"), .speech("words")
        ])
        // Recovery while still editable keeps the open run once, after all speech.
        let recovery = LiveSelectionReference.interleaving(session.liveSelectionReferencesForRecovery,
            with: session.partialTranscript, includeTiming: true)
        #expect(recovery.components(separatedBy: "third run").count == 2)
        #expect(recovery.hasSuffix("third run\n\n</typed_text>"))

        // Finishing commits the open run after every final word, including a
        // provider tail that never appeared as a live partial. Idempotent.
        session.endLiveSelectionCapture(at: t.addingTimeInterval(9))
        session.endLiveSelectionCapture(at: t.addingTimeInterval(9))
        let final = "Before typing while I type this sentence and then more words final tail"
        let delivery = session.liveSelectionReferencesForDelivery
        #expect(delivery.filter(\.isTypedText).count == 3)
        let plain = LiveSelectionReference.interleaving(delivery, with: final)
        let order = ["Before typing while I type this sentence", "first run", "and then more",
                     "second run", "<codex_selection", "words", "final tail", "third run"]
        let positions = try order.map { try #require(plain.range(of: $0)).lowerBound }
        #expect(zip(positions, positions.dropFirst()).allSatisfy { $0 < $1 })
        #expect(plain.hasSuffix("\n\nthird run"))
        for run in ["first run", "second run", "third run"] {
            #expect(plain.components(separatedBy: run).count == 2)
        }
        let xml = LiveSelectionReference.interleaving(delivery, with: final, includeTiming: true)
        #expect(xml.contains("<typed_text start_at=\"1800000001.000\" end_at=\"1800000003.000\">\n\nfirst run"))
        #expect(xml.contains("<typed_text start_at=\"1800000006.000\" end_at=\"1800000006.000\">\n\nsecond run"))
        #expect(xml.contains("<typed_text start_at=\"1800000008.000\" end_at=\"1800000008.000\">\n\nthird run"))
        #expect(xml.hasSuffix("third run\n\n</typed_text>"))
        // The readable opening and compact archive preview follow the same order.
        let opening = LiveSelectionReference.compactPromptSections(delivery, with: final)
            .filter { $0.tag == "speech" || $0.tag == "typed_text" }.map(\.text)
        #expect(opening == ["Before typing while I type this sentence", "first run", "and then more",
                            "second run", "words", "final tail", "third run"])
    }

    @Test @MainActor func commandReturnFinishFlushesWithoutSealingSoCaptureEndPlacesTheRun() throws {
        let session = RecordingSession()
        let input = RecorderTypedInput(
            text: Binding(get: { session.typedInput }, set: { session.updateTypedInput($0) }),
            focusRequest: UUID(), onEndEditing: { session.endTypingRun() })
        let coordinator = input.makeCoordinator()
        let panel = MiniRecorderPanel(contentRect: NSRect(x: 100, y: 100, width: 400, height: 80))
        let editor = RecorderTypingTextView(frame: panel.contentView!.bounds)
        editor.isRichText = false
        editor.delegate = coordinator
        editor.onEndEditing = input.onEndEditing
        var submits = 0
        editor.onSubmit = { submits += 1 }
        panel.contentView = editor
        panel.orderFrontRegardless()
        panel.makeKey()
        panel.makeFirstResponder(editor)
        defer { panel.orderOut(nil); panel.close() }
        try #require(NSApp.keyWindow === panel && panel.firstResponder === editor)
        session.partialTranscript = "spoken words so far"
        editor.insertText("typed while speaking", replacementRange: NSRange(location: 0, length: 0))
        let submit = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero,
            modifierFlags: .command, timestamp: 1, windowNumber: panel.windowNumber, context: nil,
            characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
        #expect(editor.performKeyEquivalent(with: submit) && submits == 1)
        // The engine's finish path: release this editor, then end capture.
        RecorderTypingTextView.releaseKeyboardBeforeFinish()
        session.acknowledgeCaptureFinish()
        #expect(panel.firstResponder !== editor)
        #expect(session.liveSelectionReferences.isEmpty && session.typedInput == "typed while speaking")
        #expect(!session.showsLiveContext && session.phase == .recording)
        // Audio/recognition remain live after the editor is hidden during the
        // real stop tail. Its draft still lands after those final captured words.
        session.partialTranscript = "spoken words so far and the final tail"
        #expect(session.typedInput == "typed while speaking")
        session.phase = .transcribing
        session.endLiveSelectionCapture()
        #expect(session.typedInput.isEmpty)
        let plain = LiveSelectionReference.interleaving(session.liveSelectionReferencesForDelivery,
            with: "spoken words so far and the final tail")
        #expect(plain == "spoken words so far and the final tail\n\ntyped while speaking")
        _ = coordinator
    }

    @Test @MainActor func pausedTypingIsAllowedButFinishedAndAssistantSessionsRejectEdits() {
        let session = RecordingSession()
        session.liveRecordingState = .paused
        #expect(session.canTypeInHUD)
        session.updateTypedInput("paused prose")
        session.endLiveSelectionCapture()
        session.phase = .transcribing
        session.updateTypedInput("too late")
        #expect(session.typedInput.isEmpty)
        #expect(LiveSelectionReference.interleaving(session.liveSelectionReferences, with: "") == "paused prose")
        let other = RecordingSession()
        #expect(other.liveSelectionReferences.isEmpty)
        other.useCase = .assistantFollowUp
        #expect(!other.canTypeInHUD)
        other.updateTypedInput("not accepted")
        #expect(other.liveSelectionReferences.isEmpty)
    }

    @Test @MainActor func retryRestoresAuthoredContextWithoutStartingCapture() throws {
        let references = [try #require(LiveSelectionReference(typedText: "keep keyboard prose"))]
        let session = RecordingSession(phase: .transcribing)
        session.restoreLiveContextForRetry(references)
        #expect(session.liveSelectionReferences == references)
        #expect(!session.canTypeInHUD)
        #expect(session.typedInput.isEmpty)
    }

    @Test func typingUsesLocalFocusOnlyAndGuardsOwnPasteDestination() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        func source(_ path: String) throws -> String {
            try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
        }
        let editor = try source("VoiceInk/Views/Recorder/RecorderTypedInput.swift")
        #expect(editor.contains("NSWindow.didResignKeyNotification"))
        #expect(editor.contains("override func resignFirstResponder()"))
        #expect(!editor.contains("addGlobalMonitorForEvents"))
        #expect(!editor.contains("activate("))
        #expect(!editor.contains("toggleRecord("))
        #expect(!editor.contains("CGEvent("))
        let paste = try source("VoiceInk/Paste/CursorPaster.swift")
        #expect(paste.contains("!RecorderTypingTextView.ownsKeyboard && requestedCanPost()"))
        let engine = try source("VoiceInk/Transcription/Engine/VoiceInkEngine.swift")
        let earlyRelease = try #require(engine.range(of: "RecorderTypingTextView.releaseKeyboardBeforeFinish()"))
        let acknowledge = try #require(engine.range(of: "active.acknowledgeCaptureFinish()", range: earlyRelease.upperBound..<engine.endIndex))
        let tailWait = try #require(engine.range(of: "try await delay.value", range: acknowledge.upperBound..<engine.endIndex))
        let stopRelease = try #require(engine.range(of: "RecorderTypingTextView.releaseKeyboardBeforeFinish()", range: tailWait.upperBound..<engine.endIndex))
        #expect(earlyRelease.lowerBound < acknowledge.lowerBound && acknowledge.lowerBound < tailWait.lowerBound)
        let stoppedCapture = try #require(engine.range(of: "active.endLiveSelectionCapture()", range: stopRelease.upperBound..<engine.endIndex))
        let stopTransition = engine[stopRelease.upperBound..<stoppedCapture.lowerBound]
        #expect(stopTransition.contains("active.phase = .transcribing"))
        #expect(!stopTransition.contains("await "))
        #expect(engine.contains("session.restoreLiveContextForRetry(liveContextReferences)"))
        // An uncommitted run is not in the committed timeline; startup failure
        // must still find and preserve it rather than discarding typed prose.
        #expect(engine.contains("session.liveSelectionReferencesForRecovery.contains(where: \\.isTypedText)"))
        // The early release acknowledges Stop without sealing. Every subsequent
        // release remains beside actual capture end, which commits after all speech.
        #expect(editor.contains("editor.isReleasingForCaptureEnd = true"))
        let releases = engine[stopRelease.lowerBound...].components(separatedBy: "RecorderTypingTextView.releaseKeyboardBeforeFinish()").dropFirst()
        #expect(!releases.isEmpty)
        for following in releases {
            // Bound by the end of the immediate synchronous block rather than
            // a character count that timing comments can accidentally exceed.
            let immediate = following.components(separatedBy: "await ").first ?? ""
            #expect(immediate.contains("endLiveSelectionCapture()"))
        }
    }
}

// Observe focus requests without displaying a panel or changing system focus.
// The separate scaled-control fixture covers real window event dispatch.
@MainActor private final class TypingFocusProbeWindow: NSWindow {
    var focusRequests = 0
    var refusedFocusAttempts = 0
    private var key = false
    private var responder: NSResponder?
    func dropFocus() { key = false; responder = nil }
    override var isVisible: Bool { true }
    override var isKeyWindow: Bool { key }
    override var firstResponder: NSResponder? { responder }
    override func makeKey() {
        focusRequests += 1
        key = focusRequests > refusedFocusAttempts
    }
    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        guard key else { return false }
        self.responder = responder
        return true
    }
}

@MainActor private final class TypingTestModelProvider: WhisperModelProvider {
    var isModelLoaded: Bool { false }
    var whisperContext: WhisperContext? { nil }
    var loadedWhisperModel: WhisperModelFile? { nil }
    var availableModels: [WhisperModelFile] { [] }
}

@MainActor private final class TypingTestAudioSession: TranscriptionSession {
    var transcriptionCalls = 0
    var completedText: String?
    func prepare(configuration: TranscriptionRuntimeConfiguration) async throws -> ((Data) -> Void)? { nil }
    func transcribe(audioURL: URL) async throws -> String {
        transcriptionCalls += 1
        if let completedText { return completedText }
        throw VoiceInkEngineError.transcriptionFailed
    }
    func cancel() {}
}

@MainActor private final class TypingTestDelivery: TranscriptionDelivering {
    var messages: [String] = []
    var routes: [RecordingPasteDestination] = []
    var keys: [AutoSendKey] = []
    var outputModes: [ModeOutputMode] = []
    var skipFlags: [Bool] = []
    var capturedAudioFlags: [Bool] = []
    func deliver(_ request: TranscriptionDelivery.Request, actions: TranscriptionDelivery.Actions) async {
        if let text = request.text { messages.append(text) }
        routes.append(request.pasteTarget.destination)
        keys.append(request.output.autoSendKey)
        outputModes.append(request.output.outputMode)
        skipFlags.append(request.skipPostProcessing)
        capturedAudioFlags.append(request.hasCapturedAudio)
    }
}

@MainActor private final class TypingTestEnhancement: AIEnhancementService {
    let result: String
    var inputs: [String] = []
    init(modelContext: ModelContext, result: String) {
        self.result = result
        super.init(modelContext: modelContext)
    }
    override func isConfigured(for configuration: EnhancementRuntimeConfiguration) -> Bool { true }
    override func enhance(_ text: String, configuration: EnhancementRuntimeConfiguration) async throws -> (String, TimeInterval, String?) {
        inputs.append(text)
        return (result, 0, nil)
    }
}
