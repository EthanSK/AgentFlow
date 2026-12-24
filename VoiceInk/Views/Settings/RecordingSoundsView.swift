import SwiftUI

/// Ethan asked for “a whole UI to like manage the sounds”. This row shows what plays
/// now and opens the picker. It hides itself when this Mac has no sound library, so
/// the parent calls `reload()`. — Claude Opus 5.6
struct RecordingSoundsRow: View {
    @ObservedObject private var library = RecordingSoundLibrary.shared
    @ObservedObject private var sounds = CustomSoundManager.shared
    @ObservedObject private var gongRoom = GongRoomExtension.shared
    @State private var managing = false

    var body: some View {
        if !library.clips.isEmpty || library.issue != nil {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("My Sounds")
                    Text("Start: \(library.nowPlaying(.start, sounds, gongRoom)) · Stop: \(library.nowPlaying(.stop, sounds, gongRoom))")
                        .settingsDescription()
                        .accessibilityIdentifier("recordingSounds.summary")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button("Manage Sounds…", systemImage: "music.note.list") { managing = true }
                    .help("Choose which sounds play at random when recording starts and stops.")
                    .accessibilityIdentifier("recordingSounds.manage")
            }
            .sheet(isPresented: $managing) { RecordingSoundsView() }
        }
    }
}

/// Every change saves straight away, so previews and recordings always match what's
/// on screen. — Claude Opus 5.6
struct RecordingSoundsView: View {
    private enum Filter: CaseIterable {
        case all, starred, new, chosen

        var title: LocalizedStringKey {
            switch self {
            case .all: "All"
            case .starred: "Starred"
            case .new: "New"
            case .chosen: "Chosen"
            }
        }
    }

    @ObservedObject private var library = RecordingSoundLibrary.shared
    @ObservedObject private var sounds = CustomSoundManager.shared
    @ObservedObject private var gongRoom = GongRoomExtension.shared
    @ObservedObject private var media = MediaController.shared
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var filter = Filter.all
    @State private var volume = RecordingSoundLibrary.shared.selection.volume
    @State private var saveFailed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            HStack(alignment: .top, spacing: 12) {
                roleCard(.start)
                roleCard(.stop)
            }
            soundOptions
            if saveFailed || library.issue != nil {
                Text(verbatim: library.issue ?? String(localized: "Couldn’t save your sounds. Try again."))
                    .font(.system(size: 12))
                    .foregroundStyle(AppTheme.Status.error)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("recordingSounds.issue")
            }
            listControls
            soundList
        }
        .padding(20)
        .frame(width: 660, height: 680)
        .background(SurfBackdrop())
        .task(id: volume) {
            // Save once the slider rests, not on every step of a drag.
            try? await Task.sleep(for: .milliseconds(200))
            if !Task.isCancelled { saveVolume() }
        }
        .onDisappear(perform: saveVolume)
    }

    private var header: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text("My Sounds")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .accessibilityAddTraits(.isHeader)
                Text("One of your chosen sounds plays at random each time.")
                    .settingsDescription()
            }
            Spacer()
            if hasPicks {
                Button("Use My Picks", systemImage: "wand.and.stars", action: usePicks)
                    .buttonStyle(.borderedProminent)
                    .tint(AppTheme.Sidebar.extensions)
                    .disabled(picks == library.selection)
                    .help("Use every Good start sound for Start and every Good end sound for Stop. This replaces the sounds chosen now.")
                    .accessibilityIdentifier("recordingSounds.usePicks")
            }
            // Escape, not Return, so Return in the search field doesn't close the sheet.
            Button("Done") { dismiss() }
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("recordingSounds.done")
        }
    }

    private func roleCard(_ role: CustomSoundManager.SoundType) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: role.symbol)
                .font(.system(size: 24))
                .foregroundStyle(role.colour)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(role.title).font(.headline)
                Text(verbatim: library.nowPlaying(role, sounds, gongRoom))
                    .font(.system(size: 13))
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("recordingSounds.\(role.rawValue).now")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button("Reset") { update { $0[keyPath: role.chosen] = [] } }
                .controlSize(.small)
                .disabled(library.selection[keyPath: role.chosen].isEmpty)
                .help("Go back to Gong Room or the sound set in Audio.")
                .accessibilityLabel("Reset \(role.name) sounds")
                .accessibilityIdentifier("recordingSounds.\(role.rawValue).reset")
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(AppTheme.Surface.cardFill, in: RoundedRectangle(cornerRadius: AppTheme.Radius.card, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: AppTheme.Radius.card, style: .continuous)
                .strokeBorder(role.colour.opacity(0.45), lineWidth: 1)
        }
    }

    private var soundOptions: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: "speaker.wave.2")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Slider(value: $volume, in: 0...1) { Text("Volume") }
                    .labelsHidden()
                    .frame(width: 150)
                    .simultaneousGesture(TapGesture(count: 2).onEnded { volume = RecordingSoundSelection().volume })
                    .help("Double-click to reset the volume.")
                    .accessibilityIdentifier("recordingSounds.volume")
                Text(volume, format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 42, alignment: .leading)
                Toggle("Vary pitch", isOn: Binding(
                    get: { library.selection.varyPitch },
                    set: { value in update { $0.varyPitch = value } }
                ))
                .help("Shift the pitch a little each time, so repeats sound less alike.")
                .accessibilityIdentifier("recordingSounds.varyPitch")
                Spacer()
                Button("Reset Both") { update { $0.start = []; $0.stop = [] } }
                    .disabled(library.selection.start.isEmpty && library.selection.stop.isEmpty)
                    .help("Go back to Gong Room or the sounds set in Audio for both.")
                    .accessibilityIdentifier("recordingSounds.resetBoth")
            }
            if library.chosenCount(.start) > 0, sounds.isSoundEnabled(for: .start), media.isSystemMuteEnabled {
                Text("Mute Audio While Recording is on in Audio, so start sounds get cut short.")
                    .settingsDescription()
            }
        }
    }

    private var listControls: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("Search sounds", text: $search)
                    .textFieldStyle(.plain)
                    .accessibilityIdentifier("recordingSounds.search")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule().fill(AppTheme.Surface.cardFill))
            .overlay(Capsule().strokeBorder(AppTheme.Border.card))
            Picker("Show", selection: $filter) {
                ForEach(filters, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .accessibilityIdentifier("recordingSounds.filter")
            Text("\(visible.count) of \(library.clips.count)")
                .font(.system(size: 12))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .accessibilityLabel("Showing \(visible.count) of \(library.clips.count) sounds")
        }
    }

    private var soundList: some View {
        List(visible) { clip in
            row(clip)
        }
        .scrollContentBackground(.hidden)
        .background(AppTheme.Surface.cardFill)
        .clipShape(RoundedRectangle(cornerRadius: AppTheme.Radius.card, style: .continuous))
        .overlay {
            if visible.isEmpty { Text("No matching sounds").foregroundStyle(.secondary) }
        }
        .accessibilityIdentifier("recordingSounds.list")
    }

    private func row(_ clip: RecordingClip) -> some View {
        HStack(spacing: 10) {
            Button { library.preview(clip) } label: {
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(AppTheme.Sidebar.extensions)
                    .contentShape(Circle())
            }
            .buttonStyle(.borderless)
            .help("Preview")
            .accessibilityLabel("Preview \(clip.name)")
            .accessibilityIdentifier("recordingSounds.preview.\(clip.id)")

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(verbatim: clip.name).lineLimit(1)
                    if clip.favourite {
                        Image(systemName: "star.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(AppTheme.Sidebar.extensions)
                            .accessibilityLabel("Starred")
                    }
                }
                Text(verbatim: details(clip))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)

            roleToggle(.start, clip)
            roleToggle(.stop, clip)
        }
        .padding(.vertical, 3)
    }

    private func roleToggle(_ role: CustomSoundManager.SoundType, _ clip: RecordingClip) -> some View {
        let isOn = library.selection[keyPath: role.chosen].contains(clip.id)
        return Toggle(isOn: Binding(
            get: { library.selection[keyPath: role.chosen].contains(clip.id) },
            set: { value in
                var chosen = library.selection[keyPath: role.chosen]
                if value { chosen.insert(clip.id) } else { chosen.remove(clip.id) }
                update { $0[keyPath: role.chosen] = chosen }
            }
        )) {
            // A mark as well as a colour, at a fixed width so the columns line up.
            Label(role.title, systemImage: isOn ? "checkmark" : "plus").frame(width: 58)
        }
        .toggleStyle(.button)
        .tint(role.colour)
        .accessibilityLabel(role == .start ? "Use \(clip.name) for Start" : "Use \(clip.name) for Stop")
        .accessibilityIdentifier("recordingSounds.\(role.rawValue).\(clip.id)")
    }

    private func details(_ clip: RecordingClip) -> String {
        let duration = String(localized: "\(clip.milliseconds) ms")
        var parts = [clip.source, duration]
        if clip.goodStart { parts.append(String(localized: "Good start")) }
        if clip.goodEnd { parts.append(String(localized: "Good end")) }
        if clip.isNew { parts.append(String(localized: "New")) }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// Keeps the library's order, which already puts favourites first. — Claude Opus 5.6
    private var visible: [RecordingClip] {
        let words = search.split(whereSeparator: \.isWhitespace)
        return library.clips.filter { clip in
            let text = clip.name + " " + details(clip)
            return matches(clip, filter) && words.allSatisfy { text.localizedStandardContains($0) }
        }
    }

    private var filters: [Filter] {
        Filter.allCases.filter { option in
            switch option {
            case .all, .chosen: true
            // Keep the current one, so a reload never leaves the control blank.
            case .starred, .new: option == filter || library.clips.contains { matches($0, option) }
            }
        }
    }

    private func matches(_ clip: RecordingClip, _ filter: Filter) -> Bool {
        switch filter {
        case .all: true
        case .starred: clip.favourite
        case .new: clip.isNew
        case .chosen: library.selection.start.contains(clip.id) || library.selection.stop.contains(clip.id)
        }
    }

    private var hasPicks: Bool { library.clips.contains { $0.goodStart || $0.goodEnd } }

    /// Someone who has only picked starts keeps the stop sounds they have. — Claude Opus 5.6
    private var picks: RecordingSoundSelection {
        var result = library.selection
        result.usePicks(from: library.clips)
        return result
    }

    private func usePicks() {
        let picks = self.picks
        update { $0 = picks }
    }

    private func saveVolume() {
        if volume != library.selection.volume { update { $0.volume = volume } }
    }

    private func update(_ change: (inout RecordingSoundSelection) -> Void) {
        var selection = library.selection
        change(&selection)
        saveFailed = !library.apply(selection)
    }
}

extension RecordingSoundLibrary {
    /// Counts only sounds that still exist, since only those can play. — Claude Opus 5.6
    func chosenCount(_ role: CustomSoundManager.SoundType) -> Int {
        let chosen = selection[keyPath: role.chosen]
        return clips.reduce(0) { $0 + (chosen.contains($1.id) ? 1 : 0) }
    }

    /// Follows playback's order: None, then chosen sounds, then Gong Room, then the
    /// sound set in Audio. — Claude Opus 5.6
    fileprivate func nowPlaying(_ role: CustomSoundManager.SoundType,
                                _ sounds: CustomSoundManager,
                                _ gongRoom: GongRoomExtension) -> String {
        guard sounds.isSoundEnabled(for: role) else { return String(localized: "None, set in Audio") }
        let count = chosenCount(role)
        if count == 1 { return String(localized: "1 sound") }
        if count > 1 { return String(localized: "\(count) sounds") }
        return gongRoom.activeLibrary == nil ? String(localized: "Usual sound") : String(localized: "Gong Room")
    }
}

private extension CustomSoundManager.SoundType {
    var chosen: WritableKeyPath<RecordingSoundSelection, Set<String>> {
        self == .start ? \.start : \.stop
    }

    var title: LocalizedStringKey { self == .start ? "Start" : "Stop" }
    var name: String { self == .start ? String(localized: "Start") : String(localized: "Stop") }
    var symbol: String { self == .start ? "record.circle" : "stop.circle" }
    var colour: Color { self == .start ? AppTheme.Sidebar.dashboard : AppTheme.Sidebar.audio }
}
