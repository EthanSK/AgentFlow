import AppIntents
import Foundation

struct AppShortcuts : AppShortcutsProvider {
    @AppShortcutsBuilder
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ToggleMiniRecorderIntent(),
            phrases: [
                "Toggle \(.applicationName) recorder",
                "Toggle recorder in \(.applicationName)"
            ],
            shortTitle: "Toggle Recorder",
            systemImageName: "mic.circle"
        )
        AppShortcut(
            intent: StartAgentFlowRecordingIntent(),
            phrases: [
                "Start \(.applicationName) recording",
                "Start recording in \(.applicationName)"
            ],
            shortTitle: "Start Recording",
            systemImageName: "mic.fill"
        )
        AppShortcut(
            intent: StopAgentFlowRecordingIntent(),
            phrases: [
                "Stop \(.applicationName) recording",
                "Stop recording in \(.applicationName)"
            ],
            shortTitle: "Stop Recording",
            systemImageName: "stop.circle"
        )
        AppShortcut(
            intent: DismissMiniRecorderIntent(),
            phrases: [
                "Dismiss \(.applicationName) recorder",
                "Close \(.applicationName) recorder",
                "Hide \(.applicationName) recorder"
            ],
            shortTitle: "Dismiss Recorder",
            systemImageName: "xmark.circle"
        )
        AppShortcut(
            intent: CancelAgentFlowRecordingIntent(),
            phrases: [
                "Cancel \(.applicationName) recording"
            ],
            shortTitle: "Cancel Recording",
            systemImageName: "xmark.circle.fill"
        )
    }
}
