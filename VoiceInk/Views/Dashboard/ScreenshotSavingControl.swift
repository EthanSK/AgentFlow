import SwiftUI

struct ScreenshotSavingControl: View {
    enum Placement { case dashboard, history, settings }
    let placement: Placement
    private let preferences: ScreenshotSaving
    // AppStorage observes changes in Screenshot too. Both views use that domain,
    // never a second preference in Agent Flow.
    @AppStorage private var showThumbnail: Bool
    @AppStorage private var target: String
    // Only Agent Flow's extra shutter is controlled here.
    @AppStorage(ScreenshotFeedback.preferenceKey) private var screenshotSound = ScreenshotFeedback.defaultValue
    @State private var dismissed = false
    @State private var failed = false

    init(_ placement: Placement, preferences: ScreenshotSaving = .system) {
        self.placement = placement
        self.preferences = preferences
        let defaults = preferences.defaults
        _showThumbnail = AppStorage(wrappedValue: true, ScreenshotSaving.thumbnailKey, store: defaults)
        _target = AppStorage(wrappedValue: "file", "target", store: defaults)
    }

    var body: some View {
        Group {
            switch placement {
            case .dashboard, .history:
                if !dismissed && (showThumbnail || target != "file" || failed) {
                    reminder
                        .padding(.horizontal, placement == .history ? HistoryCardLayout.horizontalInset : 0)
                        .padding(.top, placement == .history ? 12 : 0)
                }
            case .settings:
                Toggle("Show Floating Thumbnail", isOn: Binding(
                    get: { showThumbnail }, set: changeThumbnail
                ))
                .help("Show a preview after taking a screenshot in any app.")
                .accessibilityIdentifier("screenshotThumbnailSwitch")
                Text("Applies to all screenshots on this Mac account. Turn off to save screenshots straight away so Agent Flow can include them before you stop recording.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                instructions
                Toggle("Screenshot sound", isOn: $screenshotSound)
                    .help("Hear the Mac shutter when a new screenshot joins your recording, including one you circle with your Wand. Screenshots taken before you start recording stay quiet.")
                    .accessibilityIdentifier("screenshotSoundSwitch")
            }
        }
        .onChange(of: showThumbnail) {
            dismissed = false
            failed = false
        }
        .onChange(of: target) { dismissed = false }
    }

    private var reminder: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Screenshots may be missing from your message", systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
                .foregroundStyle(.primary)
                .symbolRenderingMode(.multicolor)
            if showThumbnail {
                Text("The floating thumbnail delays saving. If you stop recording while it’s visible, Agent Flow can miss the screenshot. Turning it off affects screenshots in all apps.")
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            }
            instructions
            HStack {
                if showThumbnail {
                    Button("Turn Off Floating Thumbnail") { changeThumbnail(false) }
                        .buttonStyle(.borderedProminent)
                        .help("Save screenshots straight away. Turn the thumbnail back on in Settings → Selection Context.")
                        .accessibilityIdentifier("turnOffScreenshotThumbnail")
                }
                Button("Not Now") { dismissed = true }
                    .buttonStyle(SurfActionStyle())
                    .help("Hide this reminder until you reopen this page.")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppCardBackground(cornerRadius: 16))
        .accessibilityIdentifier("screenshotSavingReminder")
    }

    @ViewBuilder private var instructions: some View {
        if target != "file" {
            Text("Agent Flow needs a saved file. Press Shift–Command–5, click Options and choose a folder under Save to.")
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
        }
        if failed {
            Text("Couldn’t confirm the change. Press Shift–Command–5 and check Show Floating Thumbnail in Options.")
                .font(.callout)
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func changeThumbnail(_ enabled: Bool) {
        failed = !preferences.setThumbnail(enabled)
    }
}
