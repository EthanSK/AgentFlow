import SwiftUI
import OSLog

enum ViewType: String, CaseIterable, Identifiable {
    case dashboard = "Dashboard"
    case modes = "Modes"
    case models = "AI Models"
    case transcribeAudio = "Transcribe Audio"
    case history = "History"
    case audio = "Audio"
    case vocabulary = "Vocabulary"
    case settings = "Settings"

    var id: String { rawValue }

    static func destination(named name: String) -> Self? {
        // Older internal callers may still use Ethan's previous name, “Dictionary”.
        name == "Dictionary" ? .vocabulary : Self(rawValue: name)
    }

    static func openingDestination(requested: Self? = nil) -> Self {
        // Opening the app is usually transcript recovery, not a dashboard visit.
        // Explicit Settings/model/file navigation must still win over that default.
        requested ?? .history
    }
}

struct ContentView: View {
    private let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "ContentView")
    @State private var selectedView: ViewType = .openingDestination()

    var body: some View {
        HStack(spacing: 0) {
            AppSidebar(selectedView: $selectedView)

            detailContent
        }
        .tint(AppTheme.Accent.primary)
        .frame(width: 950)
        .frame(minHeight: 730)
        .background {
            // Ethan’s “whole app’s background” has one horizon across navigation,
            // document and titlebar. Keep the scene alive between page changes. — GPT-6.3 Astra
            SurfScene(selection: selectedView)
                .ignoresSafeArea(.container, edges: .top)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .onAppear {
            logger.notice("ContentView appeared")
        }
        .onDisappear {
            logger.notice("ContentView disappeared")
        }
        .onReceive(NotificationCenter.default.publisher(for: .navigateToDestination)) { notification in
            if let destination = notification.userInfo?["destination"] as? String,
               let viewType = ViewType.destination(named: destination) {
                logger.notice("navigateToDestination received: \(destination, privacy: .public)")
                selectedView = viewType
            }
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        detailView(for: selectedView)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func detailView(for viewType: ViewType) -> some View {
        switch viewType {
        case .dashboard:
            DashboardView()
        case .models:
            ModelManagementView()
        case .transcribeAudio:
            AudioTranscribeView()
        case .history:
            InlineHistoryView()
        case .audio:
            AudioSetupView()
        case .vocabulary:
            VocabularyPage()
        case .modes:
            ModeView()
        case .settings:
            SettingsView()
        }
    }
}
