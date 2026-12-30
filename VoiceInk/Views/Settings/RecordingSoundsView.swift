import SwiftUI

/// Both pages edit the same preference that Gong Room reads for Codex sends. Previews stay available while it is off.
struct RecordingPicksToggle: View {
    @ObservedObject var library: RecordingSoundLibrary

    var body: some View {
        Toggle("Use picks and gongs", isOn: $library.usePicksAndGongs)
            .toggleStyle(.switch)
            .help("Turn off to use your usual Start and Stop sounds and silence the gong when you send a message in Codex. Your picks stay saved.")
            .accessibilityIdentifier("recordingSounds.usePicksAndGongs")
    }
}

/// A shortcut from Audio Settings, keeping microphone settings on their own page. — GPT-6.3 Astra
struct RecordingSoundsRow: View {
    @ObservedObject private var library = RecordingSoundLibrary.shared
    @ObservedObject private var sounds = CustomSoundManager.shared
    @ObservedObject private var gongRoom = GongRoomExtension.shared

    var body: some View {
        HStack {
            Text("Start: \(library.nowPlaying(.start, sounds, gongRoom)) · Stop: \(library.nowPlaying(.stop, sounds, gongRoom))")
                .settingsDescription()
                .accessibilityIdentifier("recordingSounds.summary")
            Spacer()
            Button("Sound Effects", systemImage: "speaker.wave.2") {
                NotificationCenter.default.post(name: .navigateToDestination, object: nil,
                    userInfo: ["destination": ViewType.extensions.rawValue])
            }
            .help("Preview sounds, choose Start and Stop or change Gong Room settings.")
            .accessibilityIdentifier("recordingSounds.manage")
        }
    }
}

/// Every change saves straight away, so previews and recordings always match what's
/// on screen. — Claude Opus 5.6
struct RecordingSoundsView: View {
    private enum Filter: CaseIterable {
        case all, starred, new, chosen, gongs

        var title: LocalizedStringKey {
            switch self {
            case .all: "All"
            case .starred: "Starred"
            case .new: "New"
            case .chosen: "Chosen"
            case .gongs: "Gongs"
            }
        }
    }

    @ObservedObject private var library: RecordingSoundLibrary
    @ObservedObject private var sounds = CustomSoundManager.shared
    @ObservedObject private var gongRoom: GongRoomExtension
    @ObservedObject private var media = MediaController.shared
    @ObservedObject private var lengths = SoundLengths.shared
    @State private var settings = false
    @State private var starError = false
    @State private var search = ""
    @State private var filter = Filter.all
    @State private var volume: Double
    @State private var saveFailed = false
    @State private var matchingEdit: Double?
    @State private var loadedOrder: [String: Int] = [:]
    @State private var keptVisible: Set<String> = []

    init(library: RecordingSoundLibrary = .shared, gongRoom: GongRoomExtension = .shared) {
        self.library = library
        self.gongRoom = gongRoom
        _volume = State(initialValue: library.selection.volume)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
                // The moon can pass directly behind the toolbar. Keep the
                // hour visible while the title follows the Mac's appearance.
                .background {
                    LinearGradient(colors: [AppTheme.Surface.window.opacity(0.92),
                                            AppTheme.Surface.window.opacity(0.83), .clear],
                                   startPoint: .top, endPoint: .bottom)
                        .padding(.bottom, -47)
                        .allowsHitTesting(false)
                }
            VStack(alignment: .leading, spacing: 11) {
                HStack(alignment: .top, spacing: 12) {
                    roleCard(.start)
                    roleCard(.stop)
                }
                VStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 10) {
                        soundOptions
                        if saveFailed || library.issue != nil {
                            Text(verbatim: library.issue ?? String(localized: "Couldn’t save your sounds. Try again."))
                                .font(.system(size: 12))
                                .foregroundStyle(AppTheme.Status.error)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("recordingSounds.issue")
                        }
                        listControls
                    }
                    .padding(12)
                    .background(AppTheme.Selection.fill.opacity(0.35))
                    Divider()
                    soundList
                }
                .background(AppTheme.Surface.cardFill)
                .clipShape(panel)
                .overlay { panel.strokeBorder(AppTheme.Border.card).allowsHitTesting(false) }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .onAppear {
            refresh()
            loadedOrder = Dictionary(uniqueKeysWithValues: library.clips.enumerated().map { ($1.id, $0) })
            keptVisible = []
        }
        .onChange(of: filter) { _, _ in keptVisible = [] }
        .onChange(of: search) { _, _ in keptVisible = [] }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
        .onChange(of: gongRoom.library) { _, _ in library.reload() }
        .alert("Couldn’t save the star. Try again.", isPresented: $starError) { Button("OK") {} }
        .alert("Couldn’t play both strikes.", isPresented: $library.previewFailed) { Button("OK") {} }
        .task(id: volume) {
            // Save once the slider rests, not on every step of a drag.
            try? await Task.sleep(for: .milliseconds(200))
            if !Task.isCancelled { saveVolume() }
        }
        .onDisappear {
            library.stopComparison()
            saveVolume()
        }
    }

    private func refresh() {
        gongRoom.setupIfNeeded()
        library.reload()
        lengths.refresh()
    }

    private var panel: RoundedRectangle {
        RoundedRectangle(cornerRadius: AppTheme.Radius.card, style: .continuous)
    }

    private var header: some View {
        AppScreenHeader(title: ViewType.extensions.title) {
            if library.sharedPicks {
                matchControl
            } else if hasPicks {
                Button("Use My Picks", action: usePicks)
                    .disabled(picks == library.selection)
                    .help("Use your Good start and Good end picks. Each replaces that recording selection if it has picks.")
                    .accessibilityIdentifier("recordingSounds.usePicks")
            }
            Button("Gong Room", systemImage: "bell") { settings.toggle() }
                .accessibilityIdentifier("recordingSounds.gongSettings")
                .help("Set up Gong Room or change what plays when no sounds are selected.")
                .popover(isPresented: $settings) {
                    VStack(alignment: .leading, spacing: 14) {
                        GongRoomSettings(gongRoom: gongRoom)
                        HStack { Spacer(); Button("Done") { settings = false }.keyboardShortcut(.cancelAction) }
                    }
                    .padding(20)
                    .frame(width: 395)
                }
        }
    }

    private var matchControl: some View {
        let amount = matchingEdit ?? Double(library.pendingMatch ?? library.matching)
        return HStack(spacing: 6) {
            Text("Match loudness")
            Slider(value: Binding(get: { amount }, set: { matchingEdit = $0 }),
                   in: 0...100, step: 1, onEditingChanged: { editing in
                if !editing, let value = matchingEdit { saveMatching(Int(value)) }
            }) { Text("Match loudness") }
                .labelsHidden()
                .frame(width: 92)
                .simultaneousGesture(TapGesture(count: 2).onEnded { saveMatching(100) })
                .accessibilityIdentifier("recordingSounds.matchLoudness")
            Text("\(Int(amount))%").monospacedDigit().frame(width: 42)
        }
        .font(.system(size: 12))
        .help("0% keeps the original levels. 100% evens them out.")
    }

    private func saveMatching(_ amount: Int) {
        matchingEdit = nil
        guard amount != (library.pendingMatch ?? library.matching) else { return }
        let writer = library.setMatching(amount)
        Task { saveFailed = !(await writer.value) }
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
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(AppTheme.Surface.cardFill, in: panel)
        .overlay {
            panel.strokeBorder(role.colour.opacity(0.45), lineWidth: 1).allowsHitTesting(false)
        }
    }

    private var soundOptions: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: "speaker.wave.2")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Slider(value: $volume, in: 0...1) { Text("Volume") }
                    .tint(AppTheme.Surf.lagoon)
                    .labelsHidden()
                    .frame(minWidth: 58, idealWidth: 110, maxWidth: 160)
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
            HStack(spacing: 20) {
                RecordingPicksToggle(library: library)
                Toggle("Longer sounds for longer messages", isOn: Binding(
                    get: { lengths.isOn },
                    set: { saveFailed = !lengths.setOn($0) }
                ))
                .help("Start sounds go by your recent recordings. Gong Room uses this for Codex sends too.")
                .accessibilityIdentifier("recordingSounds.matchLength")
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
            .pickerStyle(.menu)
            .labelsHidden()
            .frame(width: 110)
            .accessibilityIdentifier("recordingSounds.filter")
            Text("\(visible.count) of \(library.clips.count)")
                .font(.system(size: 12))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .accessibilityLabel("Showing \(visible.count) of \(library.clips.count) sounds")
        }
    }

    private var soundList: some View {
        let clips = visible
        return List(clips) { clip in
            row(clip)
                .listRowInsets(EdgeInsets(top: 5, leading: 12, bottom: 5, trailing: 12))
                .listRowSeparatorTint(AppTheme.Border.subtle)
                .listRowBackground(Color.clear)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .overlay {
            if clips.isEmpty { Text("No matching sounds").foregroundStyle(.secondary) }
        }
        .accessibilityIdentifier("recordingSounds.list")
    }

    private func row(_ clip: RecordingClip) -> some View {
        HStack(spacing: 10) {
            Button { library.preview(clip) } label: {
                Image(systemName: "play.fill").font(.system(size: 12, weight: .medium))
                    .foregroundStyle(AppTheme.Surf.lagoon)
                    .frame(width: 32, height: 32)
                    .background(AppTheme.Selection.fill, in: Circle())
                    .overlay { Circle().strokeBorder(AppTheme.Border.card) }
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(clip.gongID == nil ? "Play \(clip.name)" : "Play one strike of \(clip.name). Click again for the other.")
            .accessibilityLabel("Preview \(clip.name)")
            .accessibilityIdentifier("recordingSounds.preview.\(clip.id)")
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: clip.name)
                    .font(.headline)
                    .lineLimit(1)
                Text(verbatim: details(clip))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .help(details(clip))
            .accessibilityElement(children: .combine)
            if clip.gongID != nil { comparisonButton(clip) }
            roleToggle(.start, clip)
            roleToggle(.stop, clip)
            if let sending = clip.codexSend {
                Toggle("Codex send", isOn: Binding(get: { sending }, set: { value in
                    do {
                        try library.setSend(clip, on: value)
                        gongRoom.refresh()
                        saveFailed = false
                    } catch { saveFailed = true }
                }))
                .toggleStyle(.checkbox)
                .font(.system(size: 12, weight: .semibold))
                .accessibilityLabel("Use \(clip.name) for Codex send")
                .accessibilityIdentifier("recordingSounds.send.\(clip.id)")
            }
            Button {
                do {
                    if filter == .starred { keptVisible.insert(clip.id) }
                    try library.star(clip, on: !clip.favourite)
                } catch { starError = true }
            } label: {
                Image(systemName: clip.favourite ? "star.fill" : "star")
                    .font(.system(size: 16))
                    .foregroundStyle(clip.favourite ? AppTheme.Data.orange : Color.secondary)
                    .frame(width: 27, height: 32).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Favourite this sound")
            .accessibilityLabel(clip.favourite ? "Unstar \(clip.name)" : "Star \(clip.name)")
            .accessibilityIdentifier("recordingSounds.star.\(clip.id)")
        }
        .padding(.vertical, 3)
    }

    private func comparisonButton(_ clip: RecordingClip) -> some View {
        let current = library.comparison
        let playing = current?.id == clip.id
        let strike = current?.strike == .second ? "B" : "A"
        return Button { library.compare(clip) } label: {
            HStack(spacing: 5) {
                Image(systemName: playing ? "stop.fill" : "play.fill")
                    .font(.system(size: 10))
                Text(playing ? "Stop · \(strike)" : "Play both")
                    .font(.system(size: 12, weight: .semibold))
            }
            .lineLimit(1)
            .foregroundStyle(AppTheme.Surf.lagoon)
            .frame(width: 92, height: 30)
            .background(AppTheme.Selection.fill, in: Capsule())
            .overlay { Capsule().strokeBorder(AppTheme.Border.card) }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(playing ? "Stop the preview." : "Play both strikes in full, A then B, at their original pitch.")
        .accessibilityLabel(playing ? "Stop \(clip.name), playing strike \(strike)" : "Play both strikes of \(clip.name)")
        .accessibilityIdentifier("recordingSounds.both.\(clip.id)")
    }

    private func roleToggle(_ role: CustomSoundManager.SoundType, _ clip: RecordingClip) -> some View {
        let isOn = library.selection[keyPath: role.chosen].contains(clip.id)
        // Match the Start and Stop cards above the list, including in light mode.
        let colour = role.colour
        return Toggle(isOn: Binding(
            get: { library.selection[keyPath: role.chosen].contains(clip.id) },
            set: { value in
                if filter == .chosen { keptVisible.insert(clip.id) }
                if value && !clip.favourite && !library.sharedPicks {
                    do { try library.star(clip, on: true) }
                    catch { starError = true; return }
                }
                update { selection in
                    if value { selection[keyPath: role.chosen].insert(clip.id) }
                    else { selection[keyPath: role.chosen].remove(clip.id) }
                }
            }
        )) {
            HStack(spacing: 5) {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isOn ? colour : Color.secondary)
                Text(role.title)
            }
            .font(.system(size: 12, weight: .semibold))
            .frame(width: 74, height: 28)
            .foregroundStyle(isOn ? Color.primary : Color.secondary)
            .background(isOn ? colour.opacity(0.14) : AppTheme.Surface.subtle, in: Capsule())
            .overlay { Capsule().strokeBorder(isOn ? colour.opacity(0.54) : AppTheme.Border.tint) }
            .contentShape(Rectangle())
        }
        .toggleStyle(.button)
        .buttonStyle(.plain)
        .help(role == .start ? "Include this sound when recording starts." : "Include this sound when recording stops.")
        .accessibilityLabel(role == .start ? "Use \(clip.name) for Start" : "Use \(clip.name) for Stop")
        .accessibilityIdentifier("recordingSounds.\(role.rawValue).\(clip.id)")
    }

    private func details(_ clip: RecordingClip) -> String {
        if clip.gongID != nil {
            return clip.source
        }
        let duration = String(localized: "\(clip.milliseconds) ms")
        var parts = [clip.source, duration]
        if !library.sharedPicks && clip.goodStart { parts.append(String(localized: "Good start")) }
        if !library.sharedPicks && clip.goodEnd { parts.append(String(localized: "Good end")) }
        if clip.codex == true { parts.append(String(localized: "Codex message")) }
        if clip.isNew { parts.append(String(localized: "New")) }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// Keep an accidental deselection in reach until the next load. — GPT-6.3 Astra
    private var visible: [RecordingClip] {
        let words = search.split(whereSeparator: \.isWhitespace)
        return library.clips.filter { clip in
            let text = clip.name + " " + details(clip)
            return (keptVisible.contains(clip.id) || matches(clip, filter))
                && words.allSatisfy { text.localizedStandardContains($0) }
        }.sorted { (loadedOrder[$0.id] ?? Int.max) < (loadedOrder[$1.id] ?? Int.max) }
    }

    private var filters: [Filter] {
        Filter.allCases.filter { option in
            switch option {
            case .all, .chosen: true
            // Keep the current one, so a reload never leaves the control blank.
            case .starred, .new, .gongs: option == filter || library.clips.contains { matches($0, option) }
            }
        }
    }

    private func matches(_ clip: RecordingClip, _ filter: Filter) -> Bool {
        switch filter {
        case .all: true
        case .gongs: clip.gongID != nil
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
        guard usePicksAndGongs else { return String(localized: "From Audio Settings") }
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
