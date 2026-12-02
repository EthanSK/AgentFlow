import AppKit
import SwiftUI

// Both Bridge menu actions focus one native window and reuse the Dashboard setup model. — GPT-6.2 Sol
@MainActor
final class BridgeSetupWindow {
  private let model = ChromeVideoSetupModel()
  private lazy var controller = NSWindowController(window: makeWindow())

  func show() {
    controller.showWindow(nil)
    NSApp.activate(ignoringOtherApps: true)
    controller.window?.makeKeyAndOrderFront(nil)
    model.refresh()
  }

  private func makeWindow() -> NSWindow {
    let content = NSHostingController(rootView: BridgeSetupControls(model: model))
    let window = NSWindow(contentViewController: content)
    window.title = "Agent Flow Bridge"
    window.identifier = NSUserInterfaceItemIdentifier("AgentFlowBridgeSetup")
    window.styleMask = [.titled, .closable, .miniaturizable]
    window.isReleasedWhenClosed = false
    window.center()
    return window
  }
}

@MainActor
private struct BridgeSetupControls: View {
  @ObservedObject var model: ChromeVideoSetupModel
  @State private var setup: ChromeVideoSetupStep?

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack(spacing: 12) {
        Image(nsImage: NSApp.applicationIconImage).resizable()
          .frame(width: 48, height: 48)
          .accessibilityHidden(true)
        Text("Agent Flow Bridge").font(.title2.weight(.semibold))
      }

      component(.bridge, title: "Mac Helper", status: model.installation.bridge.setupMessage)
      Divider()
      component(.chrome, title: "Chrome Extension",
                status: chromeVideoSetupMessage(model.installation, model.connection))
      Divider()

      HStack {
        Button("Check Again", action: model.refresh)
          .disabled(model.connection == .checking)
        Spacer()
        Button("Open Chrome Extensions", action: openChromeExtensions)
          .disabled(chromeApplication == nil)
      }
    }
    .padding(22)
    .frame(width: 530)
    .sheet(item: $setup) { step in
      ChromeVideoSetupWizard(model: model, step: step)
    }
  }

  private func component(_ step: ChromeVideoSetupStep, title: String, status: String) -> some View {
    HStack(alignment: .top, spacing: 16) {
      VStack(alignment: .leading, spacing: 5) {
        Text(title).font(.headline)
        Text(model.hasChecked ? status : "Checking…")
          .font(.callout)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      .frame(maxWidth: .infinity, alignment: .leading)

      Button(step.title) { setup = step }
    }
  }

  private var chromeApplication: URL? {
    NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome")
  }

  private func openChromeExtensions() {
    guard let chromeApplication, let extensions = URL(string: "chrome://extensions/") else { return }
    NSWorkspace.shared.open([extensions], withApplicationAt: chromeApplication,
                            configuration: NSWorkspace.OpenConfiguration())
  }
}
