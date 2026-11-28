import AppKit
import SwiftUI
import Testing
@testable import VoiceInkPlusPlus

@Suite(.serialized)
struct ChatGPTVoiceControlProgressTests {
    @Test func oldBackupsPreserveChoiceAndExplicitOffRoundTrips() throws {
        let old = try JSONDecoder().decode(GeneralBackup.self, from: Data("{}".utf8))
        #expect(old.voiceControlProgressEnabled == nil)
        let disabled = try JSONDecoder().decode(GeneralBackup.self, from: Data("{\"voiceControlProgressEnabled\":false}".utf8))
        let restored = try JSONDecoder().decode(GeneralBackup.self, from: JSONEncoder().encode(disabled))
        #expect(restored.voiceControlProgressEnabled == false)
    }

    @Test func oldAttemptsResultsAndDismissalsCannotReplaceNewOperation() {
        var state = ChatGPTVoiceControlProgressState()
        let old = ChatGPTVoiceControlProgressUpdate(operationID: 1, attempt: 2, muting: true, phase: .checking)
        let newer = ChatGPTVoiceControlProgressUpdate(operationID: 2, attempt: 1, muting: false, phase: .checking)
        let firstAccepted = state.accept(old)
        #expect(firstAccepted)
        let newerAccepted = state.accept(newer)
        #expect(newerAccepted)
        let staleAccepted = state.accept(old)
        #expect(!staleAccepted)
        #expect(!state.owns(old))
        #expect(state.owns(newer))
        let completed = ChatGPTVoiceControlProgressUpdate(operationID: 2, attempt: 2, muting: false, phase: .confirmed)
        let completedAccepted = state.accept(completed)
        #expect(completedAccepted)
        let lateCheckAccepted = state.accept(newer)
        #expect(!lateCheckAccepted)
        #expect(!state.owns(newer))
    }

    @Test func newRequestRetiresDisplayButCanStartItsOwnChecks() {
        var state = ChatGPTVoiceControlProgressState()
        let queued = state.accept(.init(operationID: 3, attempt: 0, muting: true, phase: .dismissed))
        #expect(queued)
        let checking = state.accept(.init(operationID: 3, attempt: 1, muting: true, phase: .checking))
        #expect(checking)
        let cancelled = state.accept(.init(operationID: 3, attempt: 1, muting: true, phase: .dismissed))
        #expect(cancelled)
        let lateCheck = state.accept(.init(operationID: 3, attempt: 2, muting: true, phase: .checking))
        #expect(!lateCheck)
    }

    @MainActor @Test func preferenceDefaultsOnAndOffHidesSameNonactivatingWindow() throws {
        let name = "AgentFlowProgressTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(ChatGPTVoiceControlProgressPreference.isEnabled(in: defaults))
        let presenter = ChatGPTVoiceControlProgressPresenter(defaults: defaults)
        let frontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let key = NSApp.keyWindow
        presenter.receive(.init(operationID: 1, attempt: 1, muting: true, phase: .checking))
        let panel = try #require(presenter.panel)
        #expect(panel.isVisible)
        #expect(!panel.canBecomeKey && !panel.canBecomeMain && panel.ignoresMouseEvents)
        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(NSWorkspace.shared.frontmostApplication?.processIdentifier == frontmost)
        #expect(NSApp.keyWindow === key)
        presenter.receive(.init(operationID: 1, attempt: 2, muting: true, phase: .checking))
        #expect(presenter.panel === panel)
        defaults.set(false, forKey: ChatGPTVoiceControlProgressPreference.key)
        presenter.preferenceChanged()
        #expect(!panel.isVisible)
        presenter.receive(.init(operationID: 1, attempt: 3, muting: true, phase: .confirmed))
        #expect(!panel.isVisible)
    }

    @MainActor @Test func actualProgressCardsRenderReadableAttemptAndTruthfulResults() throws {
        for (index, phase) in [ChatGPTVoiceControlProgressUpdate.Phase.checking, .confirmed, .unconfirmed].enumerated() {
            let update = ChatGPTVoiceControlProgressUpdate(operationID: 1, attempt: 10, muting: index != 1, phase: phase)
            let panel = ChatGPTVoiceControlProgressPanel()
            let view = NSHostingView(rootView: ChatGPTVoiceControlProgressView(update: update))
            panel.contentView = view
            view.frame = NSRect(x: 0, y: 0, width: 276, height: 48)
            view.layoutSubtreeIfNeeded()
            let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            #expect(bitmap.pixelsWide >= 276 && bitmap.pixelsHigh >= 48)
            let textWidth = (update.title as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 14, weight: .medium)]).width
            #expect(textWidth < 214)
            if let path = ProcessInfo.processInfo.environment["AGENTFLOW_VOICE_PROGRESS_ARTIFACT_DIR"] {
                let directory = URL(fileURLWithPath: path, isDirectory: true)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                try #require(bitmap.representation(using: .png, properties: [:]))
                    .write(to: directory.appendingPathComponent("voice-progress-\(index).png"))
            }
            panel.close()
        }
    }
}
