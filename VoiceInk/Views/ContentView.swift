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

    @AppStorage(SurfStyle.key) private var surfStyle = SurfStyle.astra
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showingSurf = false

    var body: some View {
        HStack(spacing: 0) {
            AppSidebar(selectedView: $selectedView)

            detailContent
        }
        .frame(width: 950)
        .frame(minHeight: 730)
        // A full History can cover the ride. Keep its search, selection and
        // scroll position mounted while comparing the two cuts. — GPT-6.3 Astra
        .opacity(showingSurf ? 0 : 1)
        .animation(reduceMotion ? nil : .smooth(duration: 0.23), value: showingSurf)
        .disabled(showingSurf)
        .allowsHitTesting(!showingSurf)
        .accessibilityHidden(showingSurf)
        .background {
            // Ethan’s “whole app’s background” has one horizon across navigation,
            // document and titlebar. Keep the scene alive between page changes. — GPT-6.3 Astra
            SurfScene(selection: selectedView, unobstructed: showingSurf)
                .ignoresSafeArea(.container, edges: .top)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .overlay(alignment: .topLeading) {
            surfControls
        }
        .modifier(FableRootChrome())
        .environment(\.surfStyle, surfStyle)
        .animation(reduceMotion ? nil : .smooth(duration: 0.28), value: surfStyle)
        .onAppear {
            logger.notice("ContentView appeared")
        }
        .onDisappear {
            showingSurf = false
            logger.notice("ContentView disappeared")
        }
        .onReceive(NotificationCenter.default.publisher(for: .navigateToDestination)) { notification in
            if let destination = notification.userInfo?["destination"] as? String,
               let viewType = ViewType.destination(named: destination) {
                logger.notice("navigateToDestination received: \(destination, privacy: .public)")
                showingSurf = false
                selectedView = viewType
            }
        }
    }

    private var surfControls: some View {
        VStack(spacing: 0) {
            ZStack {
                if surfStyle == .astra {
                    AstraWordmark().transition(.opacity)
                } else {
                    FableWordmark().transition(.opacity)
                }
            }
            .frame(width: 196, height: 36)
            .padding(.top, 4)
            selector
        }
        .frame(width: 220)
    }

    private var selector: some View {
        HStack(spacing: 8) {
            Picker("Appearance", selection: $surfStyle) {
                ForEach(SurfStyle.allCases, id: \.self) { style in
                    Text(verbatim: style.rawValue).tag(style)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: .infinity)
            .accessibilityIdentifier("surf-style")

            if showingSurf {
                previewButton
                    .help("Close preview")
                    .keyboardShortcut(.cancelAction)
            } else {
                previewButton
                    .help("Preview the animation without the pages in front")
            }
        }
        .frame(width: 196, height: 42)
        .padding(.horizontal, 12)
    }

    private var previewButton: some View {
        Button {
            showingSurf.toggle()
        } label: {
            Image(systemName: showingSurf ? "xmark" : "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 30, height: 26)
                .background(.primary.opacity(0.09), in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }
        .buttonStyle(SurfActionStyle())
        .animation(reduceMotion ? nil : .smooth(duration: 0.18), value: showingSurf)
        .accessibilityLabel(showingSurf ? "Close preview" : "Preview animation")
        .accessibilityIdentifier("surf-preview")
    }

    @ViewBuilder
    private var detailContent: some View {
        // Only a destination change replaces the page. Switching artists
        // should not clear an in-progress search or draft. — GPT-6.3 Astra
        ZStack {
            detailView(for: selectedView)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .id(selectedView)
                // Limit the fade to the entering and departing pages. Don't
                // animate every field layout during a page switch. — GPT-6.3 Astra
                .transition(.opacity.animation(reduceMotion ? nil : .easeInOut(duration: 0.18)))
        }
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
