import AppKit
import SwiftUI
import Testing
@testable import VoiceInkPlusPlus

struct RecorderChatBannerTests {
    @MainActor @Test func earlierClipboardJobKeepsProgressWhenAnotherRecordingStarts() throws {
        #expect(RecorderContextColor.noPaste == AppTheme.Status.error)
        let current = RecordingSession()
        let recorder = Recorder()
        let assistant = AssistantSession()

        @MainActor func card(_ session: RecordingSession) -> some View {
            MiniRecorderView(stateProvider: session, liveTranscriptHeight: 56, liveTranscriptWidth: 640,
                recorder: recorder, assistantSession: assistant, onRecordButtonTapped: {},
                onCloseTapped: {}, onCancelTapped: {}, onAssistantFollowUp: { _ in })
        }

        for style in [TranscribingChip.Style.mini, .notch] {
            let earlier = RecordingSession(phase: .transcribing)
            earlier.liveRecordingState = .transcribing
            earlier.completionDisposition = .clipboardOnly
            let chip = TranscribingChip(session: earlier, style: style, onCancel: {})
            let progress = try #require(chip.clipboardProgress)
            #expect(progress.mode == .transcribing)
            #expect(progress.showsNoPaste)
            #expect(current.showsLiveWaveform)
            let size = NSHostingView(rootView: chip).fittingSize
            #expect(size.height + 6 <= MiniRecorderLayoutMetrics.stackedCardSpacing)
            #expect(size.width <= MiniRecorderLayoutMetrics.processingChipWidth + 16)
            switch style {
            case .mini:
                try attach(card(earlier), filename: "clipboard-main")
                try attach(VStack(spacing: 6) {
                    chip
                    card(current)
                }.padding(8), filename: "clipboard-overlap-mini")
            case .notch:
                try attach(VStack(spacing: 6) {
                    NotchRecorderView(stateProvider: current, recorder: recorder, assistantSession: assistant,
                        notchWidth: 180, notchHeight: 32, liveTranscriptHeight: 56, onRecordButtonTapped: {},
                        onCloseTapped: {}, onCancelTapped: {}, onAssistantFollowUp: { _ in })
                    chip
                }.padding(8), filename: "clipboard-overlap-notch")
            }

            earlier.phase = .delivering
            earlier.liveRecordingState = .enhancing
            #expect(chip.clipboardProgress?.mode == .enhancing)
            try attach(chip, filename: "clipboard-enhancing-\(style)")
            earlier.completionDisposition = .normalDelivery
            #expect(chip.clipboardProgress == nil)
            #expect(ProcessingStatusDisplay(state: .enhancing, disposition: .normalDelivery)?.showsNoPaste == false)
            earlier.completionDisposition = .clipboardOnly
            earlier.shouldCancel = true
            #expect(chip.clipboardProgress == nil)
            try attach(chip, filename: "clipboard-cancelled-\(style)")
        }
        #expect(current.completionDisposition == .normalDelivery)
        #expect(current.liveRecordingState == .recording)
        for state in [RecordingState.idle, .starting, .recording, .paused, .busy] {
            #expect(ProcessingStatusDisplay(state: state, disposition: .clipboardOnly) == nil)
        }
    }

    @MainActor @Test func recordingAndTranscribingShowTheWholeChatTitle() async throws {
        let title = "💻 Laptop speed and background tasks"
        let target = CodexRecordingTarget(id: UUID(), name: title, executable: URL(fileURLWithPath: "/unused"))
        let mode = ModeConfig(name: "Codex", isAIEnhancementEnabled: false, autoSendKey: .enter)
        let session = RecordingSession()
        session.bindCodexCapture(.init(mode: mode, lookup: Task { target }))
        while session.codexRoute == .detecting { await Task.yield() }
        let recorder = Recorder()
        let assistant = AssistantSession()

        func recordCard(_ text: String, width: CGFloat, narrow: Bool, filename: String) throws {
            let layout = RecorderChatBannerLayout(text, availableWidth: width)
            #expect(layout.separateRow == narrow)
            #expect(layout.cardWidth <= width)
            let label = NSHostingView(rootView: RecorderChatBanner(layout: layout))
            #expect(label.fittingSize.height <= layout.height - (narrow ? MiniRecorderLayoutMetrics.controlBarHeight : 0))
            // A recording can show the live editor above its controls. Give the
            // rendered card the same space as RecorderStackView's on-screen host.
            let contextLimit = MiniRecorderLayoutMetrics.contextHeightLimit(
                screenHeight: 900, scale: 1, controlsHeight: layout.height)
            let contextHeight = session.showsLiveContext ? MiniRecorderLayoutMetrics.contextHeight(
                parts: session.liveContextPreviewParts, typedText: session.canTypeInHUD ? session.typedInput : nil,
                width: width, maxHeight: contextLimit) : 0
            let height = layout.height + (session.showsLiveContext
                ? contextHeight + MiniRecorderLayoutMetrics.separatorHeight : 0)
            let card = MiniRecorderView(stateProvider: session, liveTranscriptHeight: contextHeight,
                liveTranscriptWidth: width, maximumContextHeight: contextLimit,
                recorder: recorder, assistantSession: assistant, onRecordButtonTapped: {},
                onCloseTapped: {}, onCancelTapped: {}, onAssistantFollowUp: { _ in })
                .frame(width: session.showsLiveContext ? width : layout.cardWidth, height: height)
            try attach(card, filename: filename)
        }

        let recording = try #require(session.codexBanner)
        #expect(recording == "Chat detected · " + title)
        try recordCard(recording, width: 1100, narrow: false, filename: "recording")
        try recordCard(recording, width: 390, narrow: true, filename: "narrow-recording")

        session.phase = .transcribing
        session.liveRecordingState = .transcribing
        session.pasteTarget = .init(destination: .primaryCurrentInput, focusedInput: nil)
        let waiting = try #require(session.codexBanner)
        #expect(waiting == "Will send to " + title)
        try recordCard(waiting, width: 1100, narrow: false, filename: "transcribing")
        try attach(TranscribingChip(session: session, style: .mini, availableWidth: 320, onCancel: {}),
                   filename: "stacked-transcription")
        let chip = RecorderChatBannerLayout(waiting, availableWidth: 320, placement: .chip)
        #expect(chip.height > MiniRecorderLayoutMetrics.controlBarHeight)
        #expect(chip.cardWidth <= 320)
        let short = RecorderChatBannerLayout("Will send to A", availableWidth: 1100)
        #expect(short.height == MiniRecorderLayoutMetrics.controlBarHeight)
        #expect(short.cardWidth < RecorderChatBannerLayout(waiting, availableWidth: 1100).cardWidth)
    }

    @MainActor private func attach<V: View>(_ view: V, filename: String) throws {
        let host = NSHostingView(rootView: view)
        let size = host.fittingSize
        #expect(size.width > 0 && size.height > 0)
        let panel = NSPanel(contentRect: CGRect(origin: .zero, size: size),
                            styleMask: .borderless, backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        defer { panel.close() }
        panel.contentView = host
        host.layoutSubtreeIfNeeded()
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let png = try #require(bitmap.representation(using: .png, properties: [:]))
        if let output = ProcessInfo.processInfo.environment["AGENTFLOW_INPUT_MENU_ARTIFACTS"] {
            let folder = URL(fileURLWithPath: output, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try png.write(to: folder.appendingPathComponent(filename + ".png"), options: .atomic)
        }
        #if compiler(>=6.2)
        Attachment.record(Array(png), named: filename + ".png")
        #endif
    }
}
