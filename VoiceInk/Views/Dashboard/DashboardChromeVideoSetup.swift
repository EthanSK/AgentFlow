import AppKit
import SwiftUI

struct DashboardChromeVideoSetup: View {
    @ObservedObject var model: ChromeVideoSetupModel
    let onOpen: (ChromeVideoSetupStep) -> Void
    let onHide: () -> Void

    private var installation: ChromeVideoSetup.Installation { model.installation }

    private var needsChrome: Bool {
        model.connection != .connected &&
            (model.connection != .checking || installation.chrome == .extensionMissing || installation.chrome == .extensionDisabled)
    }

    var body: some View {
        if model.hasChecked && (installation.bridge != .ready || needsChrome) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Set Up").font(.system(size: 20, weight: .bold, design: .rounded))
                    Spacer()
                    Button("Not Now", action: onHide)
                        .buttonStyle(SurfActionStyle())
                        .foregroundStyle(.secondary)
                        .help("Reopen Chrome Video Setup from Help & Resources.")
                }

                if installation.bridge != .ready {
                    row(.bridge, title: "Agent Flow Bridge", detail: installation.bridge.setupMessage)
                }
                if needsChrome {
                    row(.chrome, title: "Chrome Extension", detail: chromeVideoSetupMessage(installation, model.connection))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .background(AppCardBackground(cornerRadius: 20))
            .accessibilityIdentifier("dashboardChromeVideoSetup")
        }
    }

    private func row(_ step: ChromeVideoSetupStep, title: String, detail: String) -> some View {
        HStack(alignment: .center, spacing: 12) {
            DashboardIconGlyph(systemName: step == .bridge ? "point.3.connected.trianglepath.dotted" : "play.rectangle",
                               color: AppTheme.Sidebar.dashboard, size: 16, frameSize: 25)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Button("Set Up…") { onOpen(step) }
                .accessibilityLabel(step.title)
                .accessibilityIdentifier("dashboardChromeVideoSetup-\(step.rawValue)")
        }
    }
}
