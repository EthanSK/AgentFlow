import AppIntents

struct DismissMiniRecorderIntent: AppIntent {
    static var title: LocalizedStringResource = "Dismiss Agent Flow Recorder"
    static var description = IntentDescription("Hide the recorder when it’s idle.")
    static var openAppWhenRun: Bool = false
    @Dependency private var recorder: RecorderUIManager

    @MainActor
    func perform() async throws -> some IntentResult {
        await recorder.dismissRecorderPanel()
        return .result()
    }
}

struct CancelAgentFlowRecordingIntent: AppIntent {
    static var title: LocalizedStringResource = "Cancel Agent Flow Recording"
    static var description = IntentDescription("Stop recording without pasting. Keep the audio in History.")
    static var openAppWhenRun: Bool = false
    @Dependency private var recorder: RecorderUIManager

    @MainActor
    func perform() async throws -> some IntentResult {
        await recorder.cancelRecordingFromIntent()
        return .result()
    }
}
