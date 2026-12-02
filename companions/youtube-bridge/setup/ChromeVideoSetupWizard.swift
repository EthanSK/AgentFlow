import AppKit
import SwiftUI

struct ChromeVideoSetupWizard: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @ObservedObject var model: ChromeVideoSetupModel
    @State var step: ChromeVideoSetupStep
    @State private var isShowingPrompt = false
    @State private var feedback: String?
    @State private var packageFeedback: String?

    private var installation: ChromeVideoSetup.Installation { model.installation }
    private var prompt: String {
        ChromeVideoSetup.prompt(for: step, package: installation.package,
                                hasBundledExtension: installation.extensionSourceBundle != nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("Chrome Video Setup").font(.title2.weight(.semibold))

            Picker("Component", selection: $step) {
                Text("Mac Helper").tag(ChromeVideoSetupStep.bridge)
                Text("Chrome Extension").tag(ChromeVideoSetupStep.chrome)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(step == .bridge ? installation.bridge.setupMessage : chromeVideoSetupMessage(installation, model.connection))
                        .font(.callout.weight(.medium))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 9))
                        .accessibilityIdentifier("chromeVideoSetupStatus")

                    if step == .bridge { bridgeInstructions } else { chromeInstructions }

                    Divider()
                    Text("Ask Agent").font(.headline)
                    Text("Review the setup prompt in Codex before sending it. To use another agent, copy the prompt.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    HStack {
                        Button("Ask Agent", action: askAgent)
                            .accessibilityIdentifier("chromeVideoSetupAskAgent")
                        Button("Copy Prompt") { copy(prompt, success: "Setup prompt copied") }
                            .accessibilityIdentifier("chromeVideoSetupCopyPrompt")
                    }
                    DisclosureGroup("Preview Prompt", isExpanded: $isShowingPrompt) {
                        Text(prompt).textSelection(.enabled).font(.callout).padding(.top, 6)
                    }
                    if let feedback { Text(feedback).font(.callout).foregroundStyle(.secondary) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, 4)
            }

            HStack {
                Button("Check Again", action: model.refresh)
                    .disabled(model.connection == .checking || model.isPreparingPackage)
                    .accessibilityIdentifier("chromeVideoSetupCheckAgain")
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 520, height: 550)
        .onAppear(perform: model.refresh)
        .onChange(of: step) { _ in feedback = nil }
    }

    private var bridgeInstructions: some View {
        Group {
            Text("1. Install or Open the Mac Helper").font(.headline)
            Text("If Agent Flow Bridge is already installed, open it from the Applications folder in your home folder. For a first install, follow the source installer in the setup guide. It needs Apple Command Line Tools and Python 3, and registers the native host Chrome uses. Finish any recording or reply before replacing an existing helper.")
            Link("Bridge Installation Guide", destination: ChromeVideoSetup.manualURL)

            Text("2. Check Native Registration").font(.headline)
            Text("Use Check Again. Agent Flow looks for the running Mac helper and its Chrome registration. When the helper is ready, open Chrome Extension above to set up and check Chrome separately.")
            if installation.bridge == .ready && !installation.launchAgentConfigured {
                Text("The Bridge is running. Its standard login setup couldn’t be verified on this Mac.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var chromeInstructions: some View {
        Group {
            if installation.bridge != .ready {
                Text("Finish Mac Helper setup first so Chrome has a Bridge to connect to.")
                    .font(.callout.weight(.medium))
            }

            Text("1. Find the Extension Folder").font(.headline)
            if let package = installation.package {
                Text(package.path).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                Button("Copy Folder Path") { copy(package.path, success: "Extension folder path copied") }
            } else if installation.extensionSourceBundle != nil {
                Text("Copy the extension files to a separate folder so they stay in place when the Mac app updates.")
                Button(model.isPreparingPackage ? "Copying Extension Files…" : "Copy Extension Files",
                       action: prepareChromePackage)
                    .disabled(model.connection == .checking || model.isPreparingPackage)
                    .accessibilityIdentifier("chromeVideoSetupPreparePackage")
            } else {
                Text("Use the extension folder printed by the Bridge installer. In a source checkout, it’s usually companions/youtube-bridge/dist/extension. If you already have the Bridge, use Ask Agent to check for a matching local package.")
            }
            if let packageFeedback {
                Text(packageFeedback).font(.callout).foregroundStyle(.secondary)
            }

            Text("2. Load in Chrome").font(.headline)
            Text("In the Chrome profile you use for video, open chrome://extensions. Turn on Developer mode and choose Load unpacked. In the folder picker, press Command–Shift–G and select the extension folder. Chrome lists it as Agent Flow Bridge.")
            Text("Chrome grants this extension access to HTTP and HTTPS websites, including signed-in pages. Review that access before proceeding. If you already see the extension in Chrome, check that it’s enabled and that site access covers the players you want to control.")

            Text("3. Check Chrome’s Connection").font(.headline)
            Text("Return here and choose Check Again. You can also open the extension popup and look for Connected next to Chrome bridge. In H Chat’s video settings, the refresh button runs a connection check without changing playback or volume.")
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func prepareChromePackage() {
        Task { @MainActor in
            guard !model.isPreparingPackage else { return }
            packageFeedback = nil
            do {
                try await model.prepareChromePackage()
            } catch ChromeVideoSetup.PackagePreparationError.occupiedDestination {
                packageFeedback = "The setup folder already exists. Use Ask Agent to check it before making changes."
            } catch {
                packageFeedback = "Couldn’t copy the extension files. Use Ask Agent to check the Bridge installation."
            }
        }
    }

    private func askAgent() {
        guard NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.openai.codex") != nil,
              let url = ChromeVideoSetup.draftURL(prompt: prompt) else {
            isShowingPrompt = true
            feedback = "Codex isn’t installed. Copy the prompt to another agent."
            return
        }
        openURL(url) { opened in
            if !opened {
                isShowingPrompt = true
                feedback = "Codex couldn’t open the draft. Copy the prompt to continue."
            }
        }
    }

    private func copy(_ value: String, success: String) {
        let clipboard = NSPasteboard.general
        clipboard.clearContents()
        feedback = clipboard.setString(value, forType: .string) ? success : "Couldn’t copy. Select and copy the text instead."
    }
}

extension ChromeVideoSetup.BridgeState {
    var setupMessage: String {
        switch self {
        case .missing: return "Agent Flow Bridge is required for Chrome video controls."
        case .stopped: return "Open Agent Flow Bridge on your Mac."
        case .invalidSignature: return "The Agent Flow Bridge signature couldn’t be verified."
        case .needsRegistration: return "Chrome’s native host registration needs setup or repair."
        case .ready: return "Agent Flow Bridge is running and its native host is registered."
        }
    }
}

func chromeVideoSetupMessage(_ installation: ChromeVideoSetup.Installation, _ connection: ChromeVideoSetup.Connection) -> String {
    switch connection {
    case .connected: return "Chrome is connected to Agent Flow Bridge."
    case .incompatible: return "Chrome replied with an incompatible Bridge connection. Check the versions."
    default: break
    }

    switch installation.chrome {
    case .chromeMissing: return "Install Google Chrome to use its video controls."
    case .extensionMissing: return "The Chrome extension wasn’t found in Chrome’s saved profile."
    case .extensionDisabled: return "The Chrome extension is disabled in Chrome’s saved profile."
    case .savedEntry, .unknown:
        if !installation.chromeRunning { return "Open Chrome and check the connection again." }
        switch connection {
        case .checking: return "Checking Chrome’s connection…"
        case .disconnected: return "Chrome hasn’t connected. Check the extension and its site access."
        default: return "Chrome’s connection couldn’t be verified. Open Chrome and check again."
        }
    }
}
