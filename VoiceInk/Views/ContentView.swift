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
    case extensions = "Extensions"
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

// Ethan’s Back and Forward follow actual page visits, including menu and file
// destinations. Keep only page IDs and keep them local to this window. — GPT-6.3 Astra
@MainActor
final class PageNavigation: ObservableObject {
    @Published private(set) var current: ViewType
    private var previous: [ViewType] = []
    private var upcoming: [ViewType] = []

    init(initial: ViewType = .openingDestination()) {
        current = initial
    }

    var backDestination: ViewType? { previous.last }
    var forwardDestination: ViewType? { upcoming.last }

    func visit(_ destination: ViewType) {
        guard destination != current else { return }
        previous.append(current)
        upcoming.removeAll(keepingCapacity: true)
        current = destination
    }

    // AppKit numbers the conventional Back/Forward buttons from zero.
    func handleMouseButton(_ number: Int) -> Bool {
        switch number {
        case 3 where backDestination != nil: goBack()
        case 4 where forwardDestination != nil: goForward()
        default: return false
        }
        return true
    }

    func goBack() {
        guard let page = previous.popLast() else { return }
        upcoming.append(current)
        current = page
    }

    func goForward() {
        guard let page = upcoming.popLast() else { return }
        previous.append(current)
        current = page
    }
}

struct ContentView: View {
    private let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "ContentView")
    @StateObject private var navigation: PageNavigation

    // When setup is skipped, open the catalog on the first frame. A delayed
    // navigation could override a user's next click or an opened file. — GPT-6.3 Astra
    init(requested: ViewType? = nil) {
        _navigation = StateObject(wrappedValue: PageNavigation(initial: .openingDestination(requested: requested)))
    }

    private var selectedView: ViewType { navigation.current }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showingSurf = false

    var body: some View {
        SurfPages(navigation: navigation, showingSurf: $showingSurf, detailContent: detailContent)
            .surfWindowStyle()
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
                    navigation.visit(viewType)
                }
            }
    }

    @ViewBuilder
    private var detailContent: some View {
        // Keep the same page, search and editor mounted during preview. — GPT-6.3 Astra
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
        case .extensions:
            ExtensionsView()
        case .settings:
            SettingsView()
        }
    }
}

// Keep both ways into preview on one live page hierarchy. — GPT-6.3 Astra
struct SurfPages<Detail: View>: View {
    @ObservedObject var navigation: PageNavigation
    @Binding var showingSurf: Bool
    let detailContent: Detail
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            AppSidebar(navigation: navigation) { showingSurf = true }

            detailContent
        }
        .frame(width: 950)
        .frame(minHeight: 730)
        // A full History can cover the ride. Keep its search, selection and
        // scroll position mounted while previewing the surf. — GPT-6.3 Astra
        .opacity(showingSurf ? 0 : 1)
        .animation(reduceMotion ? nil : .smooth(duration: 0.23), value: showingSurf)
        .disabled(showingSurf)
        .allowsHitTesting(!showingSurf)
        .accessibilityHidden(showingSurf)
        .background {
            // Ethan’s “whole app’s background” has one horizon across navigation,
            // document and titlebar. Keep the scene alive between page changes. — GPT-6.3 Astra
            SurfScene(selection: navigation.current, unobstructed: showingSurf)
                .ignoresSafeArea(.container, edges: .top)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .overlay(alignment: .topLeading) {
            surfControls
        }
    }

    private var surfControls: some View {
        HStack(spacing: 9) {
            AstraWordmark()
            if showingSurf {
                previewButton
                    .help("Close preview")
                    .keyboardShortcut(.cancelAction)
            } else {
                previewButton
                    .help("Preview the animation without the pages in front")
            }
        }
        .frame(width: 220, height: AppSidebar.headerHeight)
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
}
