import AppIntents
import Foundation
import AppKit

struct ToggleMiniRecorderIntent: AppIntent {
    static var title: LocalizedStringResource = "Toggle Agent Flow Recorder"
    static var description = IntentDescription("Start or stop the Agent Flow recorder for voice transcription.")
    
    static var openAppWhenRun: Bool = false
    
    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        NotificationCenter.default.post(name: .toggleRecorderPanel, object: nil)
        
        let dialog: IntentDialog = "Agent Flow recorder toggled"
        return .result(dialog: dialog)
    }
}

// Only the explicit Toggle action may invert the current recording state.
struct StartAgentFlowRecordingIntent: AppIntent {
    static var title: LocalizedStringResource = "Start Agent Flow Recording"
    static var openAppWhenRun: Bool = false
    @Dependency private var recorder: RecorderUIManager

    @MainActor
    func perform() async throws -> some IntentResult {
        await recorder.startRecordingFromIntent()
        return .result()
    }
}

struct StopAgentFlowRecordingIntent: AppIntent {
    static var title: LocalizedStringResource = "Stop Agent Flow Recording"
    static var openAppWhenRun: Bool = false
    @Dependency private var recorder: RecorderUIManager

    @MainActor
    func perform() async throws -> some IntentResult {
        recorder.stopRecordingFromIntent()
        return .result()
    }
}

enum IntentError: Error, LocalizedError {
    case appNotAvailable
    case serviceNotAvailable
    
    var errorDescription: String? {
        switch self {
        case .appNotAvailable:
            return String(localized: "Agent Flow app is not available")
        case .serviceNotAvailable:
            return String(localized: "Agent Flow recording service is not available")
        }
    }
}
