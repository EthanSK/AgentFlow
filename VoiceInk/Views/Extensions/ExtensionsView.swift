import AppKit
import SwiftUI

/// Optional add-ons, each with one switch. Ethan asked for the same
/// feel as Hey Mac's extensions: the name, what it does and its switch in one row,
/// with setup and choices open underneath. — Claude Opus 5.6
struct ExtensionsView: View {
    @ObservedObject var gongRoom: GongRoomExtension = .shared
    @ObservedObject private var mySounds = RecordingSoundLibrary.shared

    var body: some View {
        AppSettingsForm(title: ViewType.extensions.title) {
            Section {
                GongRoomSettings(gongRoom: gongRoom)
            } footer: {
                Text("Agent Flow sets up Gong Room on this Mac. If you already use Gong Room with Codex, both use the same stars.")
            }
            if !mySounds.clips.isEmpty {
                Section { RecordingSoundsRow() }
            }
        }
        .onAppear {
            gongRoom.setupIfNeeded()
            RecordingSoundLibrary.shared.reload()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            gongRoom.setupIfNeeded()
        }
    }
}

struct GongRoomSettings: View {
    @ObservedObject var gongRoom: GongRoomExtension
    @ObservedObject private var sounds = CustomSoundManager.shared
    @ObservedObject private var media = MediaController.shared
    @ObservedObject private var mySounds = RecordingSoundLibrary.shared
    @State private var choosing = false
    @State private var choseWrongFolder = false

    var body: some View {
        header
            .sheet(isPresented: $choosing, onDismiss: { gongRoom.refresh() }) {
                if let library = gongRoom.library { GongChoices(library: library) }
            }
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
                Text("Play a random gong when recording starts and stops, instead of your usual sounds.")
                    .settingsDescription()
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Someone can always turn it off, even after deleting Gong Room.
            Toggle("Gong Room", isOn: Binding(get: { gongRoom.enabled }, set: { gongRoom.setEnabled($0) }))
                .labelsHidden()
                .toggleStyle(.switch)
                .help("Turn on Gong Room to set it up automatically. Turn it off to use your usual recording sounds.")
                .accessibilityIdentifier("extension.gongRoom")
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func gongRows(playing: Int, total: Int, hasStars: Bool) -> some View {
        LabeledContent("Gongs") {
            HStack(spacing: 10) {
                Text(hasStars ? "\(playing) of \(total) starred" : "\(playing) until you star your own")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Button("Choose Gongs", systemImage: "star") {
                    choosing = true
                }
                .help("Star the gongs you want to hear when you record.")
                .accessibilityIdentifier("gongRoom.choose")
            }
        }

        // Always here, so the rows below don't jump after the first gong.
        LabeledContent("Last gong") {
            Text(verbatim: gongRoom.lastGong ?? String(localized: "None yet"))
        }

        if let note = soundNote(playing: playing) {
            Text(verbatim: note).settingsDescription()
                .accessibilityIdentifier("gongRoom.note")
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

    /// Other settings can silence or shorten a gong. Say which one, so it doesn't look
    /// broken. Muting starts 150 ms into a recording, just after the strike. — Claude Opus 5.6
    private func soundNote(playing: Int) -> String? {
        guard gongRoom.enabled else { return nil }
        switch (mySounds.chosenCount(.start) > 0, mySounds.chosenCount(.stop) > 0) {
        case (true, true):
            return String(localized: "My Sounds has sounds for Start and Stop, so gongs stay off.")
        case (true, false):
            return String(localized: "My Sounds has sounds for Start, so they replace the start gong.")
        case (false, true):
            return String(localized: "My Sounds has sounds for Stop, so they replace the stop gong.")
        case (false, false):
            break
        }
        guard playing > 0 else {
            return String(localized: "No gongs are starred, so recordings start and stop silently.")
        }
        switch (sounds.isSoundEnabled(for: .start), sounds.isSoundEnabled(for: .stop)) {
        case (false, false):
            return String(localized: "Start Sound and Stop Sound are set to None in Audio, so gongs stay off.")
        case (false, true):
            return String(localized: "Start Sound is set to None in Audio, so only stopping plays a gong.")
        case (true, false):
            return String(localized: "Stop Sound is set to None in Audio, so only starting plays a gong.")
        case (true, true):
            return media.isSystemMuteEnabled
                ? String(localized: "Mute Audio While Recording is on in Audio, so the start gong gets cut short.")
                : nil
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

/// Sits under Start Sound and Stop Sound in Audio, where someone would otherwise
/// wonder why their chosen sound isn't playing. — Claude Opus 5.6
struct GongRoomSoundNote: View {
    @ObservedObject var gongRoom: GongRoomExtension = .shared
    @ObservedObject private var mySounds = RecordingSoundLibrary.shared

    /// My Sounds comes first, then Gong Room, then the sounds chosen above. — Claude Opus 5.6
    private var note: LocalizedStringKey {
        switch (mySounds.chosenCount(.start) > 0, mySounds.chosenCount(.stop) > 0) {
        case (true, true): "My Sounds play instead of Gong Room. Choose None to keep a sound off."
        case (true, false): "Gong Room plays a random gong for Stop. Choose None to keep a sound off."
        case (false, true): "Gong Room plays a random gong for Start. Choose None to keep a sound off."
        case (false, false): "Gong Room plays a random gong instead. Choose None to keep a sound off."
        }
    }

    var body: some View {
        if gongRoom.enabled {
            HStack(spacing: 12) {
                Text(note)
                    .settingsDescription()
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("Extensions", systemImage: "puzzlepiece.extension") {
                    NotificationCenter.default.post(
                        name: .navigateToDestination, object: nil,
                        userInfo: ["destination": ViewType.extensions.rawValue]
                    )
                }
                .help("Change Gong Room in Extensions.")
            }
        }
    }
}

/// The chooser works offline, including when no browser or agent is installed.
/// Save just the star the user pressed, to the active library. — GPT-6.3 Astra
private struct GongChoices: View {
    let library: GongRoomLibrary
    @Environment(\.dismiss) private var dismiss
    @State private var gongs: [GongRoomLibrary.Gong] = []
    @State private var selected: Set<String> = []
    @State private var choosingDefaults = true
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Choose Gongs").font(.title2.bold())
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            if failed {
                Text("Couldn’t update your stars. Check the Gong Room folder and try again.")
                    .foregroundStyle(AppTheme.Status.error)
            } else if choosingDefaults {
                Text("Star your favourites to replace the starting set.").settingsDescription()
            } else {
                Text("\(selected.count) of \(gongs.count) starred").monospacedDigit()
            }
            List(gongs, id: \.id) { gong in
                HStack(spacing: 12) {
                    Button { SoundManager.shared.strikeGong(id: gong.id) } label: {
                        Image(systemName: "play.circle.fill").font(.title2)
                    }.accessibilityLabel("Play \(gong.name)")
                    Text(verbatim: gong.name)
                    Spacer()
                    let starred = selected.contains(gong.id)
                    Button {
                        do {
                            try library.setStar(gong.id, to: !starred)
                            reload()
                        } catch { failed = true }
                    } label: {
                        Image(systemName: starred ? "star.fill" : "star")
                            .foregroundStyle(starred ? Color.orange : Color.secondary)
                    }
                    .accessibilityLabel(starred ? "Unstar \(gong.name)" : "Star \(gong.name)")
                }
                .buttonStyle(.borderless)
                .padding(.vertical, 3)
            }
        }
        .padding(20)
        .frame(width: 445, height: 532)
        .onAppear(perform: reload)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in reload() }
    }

    private func reload() {
        do {
            gongs = try library.selection(all: true).gongs
            let current = try library.selection()
            choosingDefaults = !current.hasStars
            selected = current.hasStars ? Set(current.gongs.map(\.id)) : []
            failed = false
        } catch { failed = true }
    }
}
