import AppKit
import SwiftUI

/// Preserve the original navigation destination. Both Audio Settings and the sidebar
/// lead to the same Sound Effects list. — GPT-6.3 Astra
struct ExtensionsView: View {
    var body: some View { RecordingSoundsView() }
}

struct GongRoomSettings: View {
    @ObservedObject var gongRoom: GongRoomExtension
    @State private var choseWrongFolder = false

    var body: some View {
        header
        if gongRoom.installing {
            ProgressView("Setting up Gong Room…").controlSize(.small)
        } else if let status = gongRoom.status {
            switch status {
            case .ready(let playing, let total, let hasStars):
                gongRows(playing: playing, total: total, hasStars: hasStars)
            case .needsUnpacking:
                installRow
            case .unreadable:
                unreadableRow
            case .notInstalled:
                installRow
            }
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Button {
                SoundManager.shared.strikeGong()
            } label: {
                GongFace(strikes: gongRoom.strikes, lit: gongRoom.enabled)
                    .contentShape(Circle())
            }
            .buttonStyle(SurfActionStyle())
            .disabled(!gongRoom.hasGongs)
            .help(gongRoom.hasGongs ? "Play a gong" : "")
            .accessibilityLabel("Play a gong")
            .accessibilityIdentifier("gongRoom.play")

            VStack(alignment: .leading, spacing: 4) {
                Text("Gong Room")
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .accessibilityAddTraits(.isHeader)
                Text("Play a gong for Start or Stop if you haven’t picked a sound. Requires “Use picks and gongs”.")
                    .settingsDescription()
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Someone can always turn it off, even after deleting Gong Room.
            Toggle("Gong Room", isOn: Binding(get: { gongRoom.enabled }, set: { gongRoom.setEnabled($0) }))
                .labelsHidden()
                .toggleStyle(.switch)
                .help("Use a random gong for empty selections. This doesn’t change your chosen sounds or Codex.")
                .accessibilityIdentifier("extension.gongRoom")
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func gongRows(playing: Int, total: Int, hasStars: Bool) -> some View {
        LabeledContent("Gongs") {
            HStack(spacing: 10) {
                Text(hasStars ? "\(playing) of \(total) selected" : "\(playing) until you choose your own")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }

        // Always here, so the rows below don't jump after the first gong.
        LabeledContent("Last gong") {
            Text(verbatim: gongRoom.lastGong ?? String(localized: "None yet"))
        }

        Text("Gong Room uses the gongs you choose for Codex send. Start and Stop only change Agent Flow.")
            .settingsDescription()
        if gongRoom.enabled && playing == 0 {
            Text("Choose a gong for Codex send to hear it here.").settingsDescription()
        }
        DisclosureGroup("About Gong Room") {
            HStack {
                Link("Gong Room website", destination: GongRoomLinks.website)
                Spacer()
                chooseFolderButton
            }
            folderWarning
        }
    }

    @ViewBuilder
    private var installRow: some View {
        if gongRoom.enabled {
            Text("Agent Flow couldn’t set up Gong Room. Your usual recording sounds still work.")
                .settingsDescription()
            HStack {
                chooseFolderButton
                Spacer()
                checkAgainButton
            }
            folderWarning
        } else {
            Text("Turn on Gong Room to set it up automatically.").settingsDescription()
        }
    }

    private var unreadableRow: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Agent Flow couldn’t read Gong Room’s list of gongs, so your usual sounds play. Update Gong Room or choose another copy.")
                .settingsDescription()
            if let library = gongRoom.library {
                Text(verbatim: library.folder.path)
                    .font(.system(size: 12, design: .monospaced))
                    .textSelection(.enabled)
            }
            HStack {
                chooseFolderButton
                Spacer()
                checkAgainButton
            }
            folderWarning
        }
        .padding(.vertical, 4)
    }

    private var chooseFolderButton: some View {
        Button("Choose Folder…", systemImage: "folder", action: chooseFolder)
            .help("Use a Gong Room you keep somewhere else.")
    }

    private var checkAgainButton: some View {
        Button("Check Again", systemImage: "arrow.clockwise") { gongRoom.setupIfNeeded() }
            .accessibilityIdentifier("gongRoom.checkAgain")
    }

    @ViewBuilder
    private var folderWarning: some View {
        if choseWrongFolder {
            Text("That folder isn’t Gong Room. Choose the one with SKILL.md inside.")
                .font(.system(size: 12))
                .foregroundStyle(AppTheme.Status.error)
                .fixedSize(horizontal: false, vertical: true)
        }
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
            guard response == .OK, let folder = panel.url else { return }
            choseWrongFolder = !gongRoom.choose(folder)
        }
    }
}
