import AppKit
import SwiftUI

/// Preserve the original navigation destination. Both Audio Settings and the sidebar
/// lead to the same Sound Effects list. — GPT-6.3 Astra
struct ExtensionsView: View {
    var body: some View { RecordingSoundsView() }
}

/// Where the gongs are kept. Turning sounds on or off and choosing them all happens in Sound
/// Effects, so nothing here changes what plays except picking another folder. — Claude Opus 5.6
struct GongRoomFolder: View {
    @ObservedObject var gongRoom: GongRoomExtension

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Gong Room")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            if let folder = gongRoom.library?.folder {
                Text(verbatim: (folder.path as NSString).abbreviatingWithTildeInPath)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("gongRoom.folder")
            } else {
                Text("No folder found").settingsDescription()
            }
            GongRoomFolderButton(gongRoom: gongRoom)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Sits above the list only while gongs are missing. The other sounds keep working, so this
/// never blocks the page. — Claude Opus 5.6
struct GongRoomNotice: View {
    @ObservedObject var gongRoom: GongRoomExtension

    var body: some View {
        if gongRoom.installing {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small).accessibilityHidden(true)
                Text("Setting up gongs…").settingsDescription()
            }
        } else {
            HStack(spacing: 10) {
                Text(message).settingsDescription()
                Spacer(minLength: 0)
                Button(gongRoom.enabled ? "Check Again" : "Set Up Gongs") { gongRoom.setUpGongs() }
                    .accessibilityIdentifier("gongRoom.checkAgain")
                GongRoomFolderButton(gongRoom: gongRoom)
            }
            .controlSize(.small)
        }
    }

    private var message: LocalizedStringKey {
        switch gongRoom.status {
        case .unreadable: "Agent Flow couldn’t read the gongs. Your other sounds still work."
        case .needsUnpacking: "Some gongs can’t play because their files are missing."
        case .notInstalled, .ready, nil: "Agent Flow couldn’t set up the gongs. Your other sounds still work."
        }
    }
}

private struct GongRoomFolderButton: View {
    let gongRoom: GongRoomExtension

    var body: some View {
        Button("Choose Folder…", action: chooseFolder)
            .help("Use a Gong Room you keep somewhere else.")
            .accessibilityIdentifier("gongRoom.chooseFolder")
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.message = String(localized: "Choose your Gong Room folder")
        panel.prompt = String(localized: "Choose")
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        // Agent skills live in hidden folders such as ~/.codex.
        panel.showsHiddenFiles = true
        panel.begin { response in
            guard response == .OK, let folder = panel.url, !gongRoom.choose(folder) else { return }
            // The popover closes when the folder chooser opens, so a message inside it would
            // never be seen. — Claude Opus 5.6
            let alert = NSAlert()
            alert.messageText = String(localized: "That folder isn’t Gong Room.")
            alert.informativeText = String(localized: "Choose the one with SKILL.md inside.")
            alert.runModal()
        }
    }
}
