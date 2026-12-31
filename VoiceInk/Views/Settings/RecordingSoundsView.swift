import SwiftUI

/// The three moments a sound can play. Cards, filters and every row use this one list, so
/// they always offer the same choices in the same order. — Claude Opus 5.6
enum SoundUse: String, CaseIterable {
    case start, stop, send

    /// Codex sends have no sound of their own in Audio Settings. — Claude Opus 5.6
    var role: CustomSoundManager.SoundType? {
        switch self {
        case .start: .start
        case .stop: .stop
        case .send: nil
        }
    }

    /// Named after the moment, so a switch never reads like it starts a recording. — Claude Opus 5.6
    var title: LocalizedStringKey {
        switch self {
        case .start: "Recording start"
        case .stop: "Recording stop"
        case .send: "Codex send"
        }
    }

    var shortTitle: LocalizedStringKey {
        switch self {
        case .start: "Start"
        case .stop: "Stop"
        case .send: "Codex send"
        }
    }

    var symbol: String {
        switch self {
        case .start: "record.circle"
        case .stop: "stop.circle"
        case .send: "paperplane.circle"
        }
    }

    var colour: Color {
        switch self {
        case .start: AppTheme.Sidebar.dashboard
        case .stop: AppTheme.Sidebar.audio
        case .send: AppTheme.Sidebar.dictionary
        }
    }

    var switchHelp: LocalizedStringKey {
        switch self {
        case .start: "Play a sound when recording starts. Your selected sounds stay saved while this is off."
        case .stop: "Play a sound when recording stops. Your selected sounds stay saved while this is off."
        case .send: "Play a sound when you send a message in Codex. Your selected sounds stay saved while this is off."
        }
    }

    var pillWidth: CGFloat { self == .send ? 106 : 74 }
}

/// Keep the three native switches on the same path, including their error state.
struct SoundRoleSwitch: View {
    @ObservedObject var library: RecordingSoundLibrary
    let use: SoundUse
    @Binding var saveFailed: Bool

    var body: some View {
        Toggle(use.title, isOn: enabled(use))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
            .tint(use.colour)
            .disabled(use == .send && !library.sendAvailable)
            .help(use.switchHelp)
            .accessibilityIdentifier("recordingSounds.\(use.rawValue).enabled")
    }

    private func enabled(_ use: SoundUse) -> Binding<Bool> {
        Binding(get: { library.isEnabled(use) }, set: { value in
            switch use {
            case .start: library.startEnabled = value
            case .stop: library.stopEnabled = value
            case .send:
                do {
                    try library.setSendEnabled(value)
                    saveFailed = false
                } catch { saveFailed = true }
            }
        })
    }
}

/// A shortcut from Audio Settings, keeping microphone settings on their own page. — GPT-6.3 Astra
///
/// The switches live only in Sound Effects. This says what each one does now, because a
/// sound picked above it stays unused while selected sounds play. — Claude Opus 5.6
struct RecordingSoundsRow: View {
    @ObservedObject private var library = RecordingSoundLibrary.shared
    @ObservedObject private var effects = RecorderSoundEffects.shared

    var body: some View {
        HStack {
            Text(verbatim: summary)
                .settingsDescription()
                .accessibilityIdentifier("recordingSounds.summary")
            Spacer()
            Button("Sound Effects", systemImage: "speaker.wave.2") {
                NotificationCenter.default.post(name: .navigateToDestination, object: nil,
                    userInfo: ["destination": ViewType.extensions.rawValue])
            }
            .help("Preview sounds, choose when each one plays and turn them on or off.")
            .accessibilityIdentifier("recordingSounds.manage")
        }
    }

    private var summary: String {
        if effects.muted { return String(localized: "All sound effects are off.") }
        var parts = [String(localized: "Start: \(state(.start))"), String(localized: "Stop: \(state(.stop))")]
        if library.sendAvailable { parts.append(String(localized: "Codex send: \(state(.send))")) }
        return parts.joined(separator: " · ")
    }

    private func state(_ use: SoundUse) -> String {
        guard library.isEnabled(use) else { return String(localized: "Off") }
        let count = library.count(use)
        if use == .send, count == 0 { return String(localized: "None selected") }
        return library.usesSelection(use) ? String(localized: "\(count) selected") : String(localized: "Sound above")
    }
}

/// Every change saves straight away, so previews and recordings always match what's
/// on screen. — Claude Opus 5.6
///
/// Ethan: “have an option to turn on and off gong sounds, on and off agent flow startup sounds
/// and stop sounds at the top”. The three switches only silence. They never clear a selection,
/// and selecting a sound never turns a switch on. — Claude Opus 5.6
struct RecordingSoundsView: View {
    private enum Filter {
        case all, starred, new, gongs
        case selected, start, stop, send

        static let sounds: [Filter] = [.all, .starred, .new, .gongs]
        static let uses: [Filter] = [.selected, .start, .stop, .send]

        var title: LocalizedStringKey {
            switch self {
            case .all: "All"
            case .starred: "Starred"
            case .new: "New"
            case .gongs: "Gongs"
            case .selected: "Selected"
            case .start: "Start"
            case .stop: "Stop"
            case .send: "Codex send"
            }
        }
    }

    @ObservedObject private var library: RecordingSoundLibrary
    @ObservedObject private var gongRoom: GongRoomExtension
    @ObservedObject private var effects: RecorderSoundEffects
    @ObservedObject private var media = MediaController.shared
    @ObservedObject private var lengths = SoundLengths.shared
    @State private var showsFolder = false
    @State private var starError = false
    @State private var search = ""
    @State private var filter = Filter.all
    @State private var volume: Double
    @State private var saveFailed = false
    @State private var matchingEdit: Double?
    @State private var loadedOrder: [String: Int] = [:]
    @State private var keptVisible: Set<String> = []

    init(library: RecordingSoundLibrary = .shared, gongRoom: GongRoomExtension = .shared,
         effects: RecorderSoundEffects = .shared) {
        self.library = library
        self.gongRoom = gongRoom
        self.effects = effects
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
                if effects.muted { mutedNotice }
                HStack(alignment: .top, spacing: 10) {
                    ForEach(SoundUse.allCases, id: \.self) { card($0) }
                }
                VStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 10) {
                        soundOptions
                        if saveFailed || library.issue != nil {
                            Text(verbatim: saveFailed ? String(localized: "Couldn’t save that change. Try again.")
                                                      : library.issue ?? "")
                                .font(.system(size: 12))
                                .foregroundStyle(AppTheme.Status.error)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("recordingSounds.issue")
                        }
                        if needsGongNotice { GongRoomNotice(gongRoom: gongRoom) }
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
            rememberOrder(from: [:])
            keptVisible = []
        }
        .onChange(of: library.clips) { _, _ in rememberOrder(from: loadedOrder) }
        .onChange(of: filter) { _, _ in keptVisible = [] }
        .onChange(of: search) { _, _ in keptVisible = [] }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
        .onChange(of: gongRoom.library) { _, _ in library.reload() }
        .alert("Couldn’t save the star. Try again.", isPresented: $starError) { Button("OK") {} }
        .alert("Couldn’t play this sound.", isPresented: $library.previewFailed) { Button("OK") {} }
        .task(id: volume) {
            // Save once the slider rests, not on every step of a drag.
            try? await Task.sleep(for: .milliseconds(200))
            if !Task.isCancelled { saveVolume() }
        }
        .onDisappear {
            library.stopPreview()
            saveVolume()
        }
    }

    private func refresh() {
        gongRoom.setupIfNeeded()
        library.reload()
        lengths.refresh()
    }

    /// Choosing a sound can change the library's own order. Rows stay where they were until
    /// you come back, so the next click never lands on a different sound. — Claude Opus 5.6
    private func rememberOrder(from known: [String: Int]) {
        var order = known
        for clip in library.clips where order[clip.id] == nil {
            let next = order.count
            order[clip.id] = next
        }
        if order != loadedOrder { loadedOrder = order }
    }

    private var panel: RoundedRectangle {
        RoundedRectangle(cornerRadius: AppTheme.Radius.card, style: .continuous)
    }

    private var header: some View {
        AppScreenHeader(title: ViewType.extensions.title) {
            if !library.sharedPicks && hasPicks {
                Button("Use My Picks", action: usePicks)
                    .disabled(usesPicks)
                    .help("Select the sounds marked Good start and Good end. This replaces your selected Start and Stop sounds.")
                    .accessibilityIdentifier("recordingSounds.usePicks")
            }
            AppIconButton(systemName: "folder", help: "Gong Room folder", size: 32, iconSize: 14) {
                showsFolder.toggle()
            }
            .accessibilityIdentifier("recordingSounds.gongFolder")
            .popover(isPresented: $showsFolder, arrowEdge: .bottom) {
                GongRoomFolder(gongRoom: gongRoom)
                    .padding(16)
                    .frame(width: 340)
            }
        }
    }

    /// The recorder's speaker button silences everything, whatever these switches say. Without
    /// this, three switches that are on and no sound looks broken. — Claude Opus 5.6
    private var mutedNotice: some View {
        HStack(spacing: 8) {
            Image(systemName: "speaker.slash.fill")
                .foregroundStyle(AppTheme.Status.warningStrong)
                .accessibilityHidden(true)
            Text("All sound effects are off. You can still preview them.")
                .font(.system(size: 13))
                .accessibilityIdentifier("recordingSounds.muted")
            Spacer(minLength: 8)
            Button("Turn On") { effects.toggleReportingFailure() }
                .controlSize(.small)
                .accessibilityIdentifier("recordingSounds.turnOn")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(AppTheme.Surface.cardFill, in: panel)
        .overlay { panel.strokeBorder(AppTheme.Status.warningStrong.opacity(0.45)).allowsHitTesting(false) }
        .help("The speaker button on the recorder turned them off, or Mute when undocked in Audio Settings did.")
    }

    // MARK: Switches

    private func card(_ use: SoundUse) -> some View {
        let audible = library.isEnabled(use) && !effects.muted
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: use.symbol)
                    .font(.system(size: 17))
                    .foregroundStyle(audible ? use.colour : Color.secondary)
                    .accessibilityHidden(true)
                Text(use.title)
                    .font(.headline)
                    .lineLimit(1)
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
                // In an inactive window macOS draws both switch tracks in grey.
                // Keep the saved state readable without relying on colour. — GPT-6.3 Astra
                HStack(spacing: 4) {
                    if use != .send || library.sendAvailable {
                        Text(library.isEnabled(use) ? "On" : "Off")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(audible ? use.colour : Color.secondary)
                            .accessibilityHidden(true)
                    }
                    SoundRoleSwitch(library: library, use: use, saveFailed: $saveFailed)
                }
                .fixedSize()
            }
            source(use)
                .frame(height: 22)
                .help(sourceHelp(use))
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.Surface.cardFill, in: panel)
        .overlay {
            panel.strokeBorder(audible ? use.colour.opacity(0.45) : AppTheme.Border.card, lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    /// Start and Stop can keep the sound from Audio Settings while a selection waits, so both
    /// are always shown side by side. Codex only ever plays its selection. — Claude Opus 5.6
    @ViewBuilder
    private func source(_ use: SoundUse) -> some View {
        let count = library.count(use)
        let selected: LocalizedStringKey = count == 0 ? "None selected" : "\(count) selected"
        if use == .send {
            Text(library.sendAvailable ? selected : "Not set up in Codex")
                .font(.system(size: 12))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .accessibilityIdentifier("recordingSounds.send.count")
        } else {
            Picker(use == .start ? "Start sound" : "Stop sound", selection: Binding(
                get: { library.usesSelection(use) },
                set: { value in
                    if use == .start { library.useStartPicks = value } else { library.useStopPicks = value }
                }
            )) {
                Text("Audio Settings").tag(false)
                Text(selected).tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)
            .disabled(count == 0 || !library.isEnabled(use))
            .accessibilityIdentifier("recordingSounds.\(use.rawValue).source")
        }
    }

    private func sourceHelp(_ use: SoundUse) -> LocalizedStringKey {
        let empty = library.count(use) == 0
        switch use {
        case .start:
            return empty ? "Click Start on any sound below to use it here."
                : "Use the sound from Audio Settings, or a different one of your selected sounds each time."
        case .stop:
            return empty ? "Click Stop on any sound below to use it here."
                : "Use the sound from Audio Settings, or a different one of your selected sounds each time."
        case .send:
            guard library.sendAvailable else {
                return "Agent Flow couldn’t find Gong Room in Codex. If you keep it somewhere else, choose it with the folder button above."
            }
            return empty ? "Click Codex send on any sound below to use it here."
                : "Plays one of your selected sounds each time."
        }
    }

    // MARK: Options

    private var soundOptions: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 20) {
                volumeControl
                if library.sharedPicks { matchControl }
                Spacer(minLength: 0)
            }
            HStack(spacing: 16) {
                if let pitch = GongPitch.bundled, library.clips.contains(where: { $0.gongID != nil }) {
                    Toggle("Match gong pitch", isOn: Binding(
                        get: { library.matchGongPitch },
                        set: { enabled in
                            do { try library.setMatchGongPitch(enabled); saveFailed = false }
                            catch { saveFailed = true }
                        }
                    ))
                    .help("The gongs share the middle pitch of the collection (\(pitch.targetHz, format: .number.precision(.fractionLength(0...2))) Hz). Turn this off to hear their original pitches.")
                    .accessibilityIdentifier("recordingSounds.matchGongPitch")
                }
                Toggle("Vary pitch", isOn: Binding(
                    get: { library.selection.varyPitch },
                    set: { value in update { $0.varyPitch = value } }
                ))
                .help("Shift the pitch a little each time. Gongs with matched pitch stay the same.")
                .accessibilityIdentifier("recordingSounds.varyPitch")
                Toggle("Longer sounds for longer messages", isOn: Binding(
                    get: { lengths.isOn },
                    set: { saveFailed = !lengths.setOn($0) }
                ))
                .help("Longer recordings and Codex messages get longer sounds. Start sounds follow your recent recordings.")
                .accessibilityIdentifier("recordingSounds.matchLength")
            }
            if library.matchGongPitch && library.preparingPitch {
                Text("Matching gong pitch…").settingsDescription()
            } else if library.matchGongPitch && library.pitchIncomplete {
                Text("Some gongs couldn’t be matched. They’ll play at their original pitch.").settingsDescription()
            }
            if isPlaying(.start), media.isSystemMuteEnabled {
                Text("Mute Audio While Recording is on in Audio Settings, so start sounds get cut short.")
                    .settingsDescription()
            }
        }
    }

    private var volumeControl: some View {
        HStack(spacing: 6) {
            Text("Volume").accessibilityHidden(true)
            Slider(value: $volume, in: 0...1) { Text("Volume") }
                .tint(AppTheme.Surf.lagoon)
                .labelsHidden()
                .frame(width: 110)
                .simultaneousGesture(TapGesture(count: 2).onEnded { volume = RecordingSoundSelection().volume })
                .accessibilityIdentifier("recordingSounds.volume")
            Text(volume, format: .percent.precision(.fractionLength(0)))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 42, alignment: .leading)
        }
        .font(.system(size: 12))
        .help("For previews and your selected Start and Stop sounds. Double-click the slider for the usual volume.")
    }

    private var matchControl: some View {
        let amount = matchingEdit ?? Double(library.pendingMatch ?? library.matching)
        return HStack(spacing: 6) {
            Text("Match loudness").accessibilityHidden(true)
            Slider(value: Binding(get: { amount }, set: { matchingEdit = $0 }),
                   in: 0...100, step: 1, onEditingChanged: { editing in
                if !editing, let value = matchingEdit { saveMatching(Int(value)) }
            }) { Text("Match loudness") }
                .tint(AppTheme.Surf.lagoon)
                .labelsHidden()
                .frame(width: 110)
                .simultaneousGesture(TapGesture(count: 2).onEnded { saveMatching(100) })
                .accessibilityIdentifier("recordingSounds.matchLoudness")
            Text("\(Int(amount))%")
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 42, alignment: .leading)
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

    /// Only speak up about gongs when some can't be heard. A library that already has them
    /// needs no setup advice. — Claude Opus 5.6
    private var needsGongNotice: Bool {
        let hasGongs = library.clips.contains { $0.gongID != nil }
        if gongRoom.installing { return !hasGongs || gongRoom.status == .needsUnpacking }
        switch gongRoom.status {
        case .needsUnpacking: return true
        case .notInstalled, .unreadable: return !hasGongs
        case .ready, nil: return false
        }
    }

    // MARK: List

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
                ForEach(offered(Filter.sounds), id: \.self) { Text($0.title).tag($0) }
                Divider()
                ForEach(offered(Filter.uses), id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .frame(width: 120)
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
            if clips.isEmpty {
                Text(library.clips.isEmpty ? "No sounds yet" : "No matching sounds").foregroundStyle(.secondary)
            }
        }
        .accessibilityIdentifier("recordingSounds.list")
    }

    /// Every row has the same controls in the same places and the same height, for gongs and
    /// short sounds alike. — Claude Opus 5.6
    private func row(_ clip: RecordingClip) -> some View {
        HStack(spacing: 10) {
            previewButton(clip)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: clip.name)
                    .font(.headline)
                    .lineLimit(1)
                Text(verbatim: details(clip))
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .help(Text(verbatim: clip.name + "\n" + details(clip)))
            .accessibilityElement(children: .combine)
            ForEach(SoundUse.allCases, id: \.self) { use in
                if use != .send || library.sendAvailable { pill(use, clip) }
            }
            starButton(clip)
        }
        .frame(height: 40)
    }

    /// One sound per button. Another row takes over straight away, and the same row stops, so
    /// strikes can be compared without waiting for a long gong to finish. — Claude Opus 5.6
    private func previewButton(_ clip: RecordingClip) -> some View {
        let playing = library.previewingID == clip.id
        return Button {
            saveVolume()
            library.preview(clip)
        } label: {
            Image(systemName: playing ? "stop.fill" : "play.fill")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(AppTheme.Surf.lagoon)
                .frame(width: 32, height: 32)
                .background(AppTheme.Selection.fill, in: Circle())
                .overlay { Circle().strokeBorder(playing ? AppTheme.Selection.border : AppTheme.Border.card) }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(playing ? "Stop preview" : "Preview")
        .accessibilityLabel(playing ? "Stop previewing \(clip.name)" : "Preview \(clip.name)")
        .accessibilityIdentifier("recordingSounds.preview.\(clip.id)")
    }

    private func starButton(_ clip: RecordingClip) -> some View {
        Button {
            keptVisible.insert(clip.id)
            do { try library.star(clip, on: !clip.favourite) }
            catch { starError = true }
        } label: {
            Image(systemName: clip.favourite ? "star.fill" : "star")
                .font(.system(size: 16))
                .foregroundStyle(clip.favourite ? AppTheme.Data.orange : Color.secondary)
                .frame(width: 27, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(clip.favourite ? "Remove the star" : "Star this sound")
        .accessibilityLabel(clip.favourite ? "Unstar \(clip.name)" : "Star \(clip.name)")
        .accessibilityIdentifier("recordingSounds.star.\(clip.id)")
    }

    /// Colour means you'll hear it. A saved sound that is waiting keeps its tick in grey, so a
    /// long selection never looks active while its switch is off. — Claude Opus 5.6
    private func pill(_ use: SoundUse, _ clip: RecordingClip) -> some View {
        let isOn = library.isSelected(clip, for: use)
        let live = isOn && isPlaying(use)
        return Toggle(isOn: Binding(
            get: { library.isSelected(clip, for: use) },
            set: { select($0, clip, for: use) }
        )) {
            HStack(spacing: 5) {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    // Match the cards above the list, including in light mode.
                    .foregroundStyle(live ? use.colour : Color.secondary)
                Text(use.shortTitle).lineLimit(1)
            }
            .font(.system(size: 12, weight: .semibold))
            .frame(width: use.pillWidth, height: 28)
            .foregroundStyle(live ? Color.primary : Color.secondary)
            .background(live ? use.colour.opacity(0.14) : AppTheme.Surface.subtle, in: Capsule())
            .overlay { Capsule().strokeBorder(live ? use.colour.opacity(0.54) : AppTheme.Border.tint) }
            .contentShape(Rectangle())
        }
        .toggleStyle(.button)
        .buttonStyle(.plain)
        .help(pillHelp(use, isOn: isOn))
        .accessibilityLabel(pillLabel(use, clip))
        .accessibilityIdentifier("recordingSounds.\(use.rawValue).\(clip.id)")
    }

    private func pillLabel(_ use: SoundUse, _ clip: RecordingClip) -> LocalizedStringKey {
        switch use {
        case .start: "Use \(clip.name) for Start"
        case .stop: "Use \(clip.name) for Stop"
        case .send: "Use \(clip.name) for Codex send"
        }
    }

    private func pillHelp(_ use: SoundUse, isOn: Bool) -> LocalizedStringKey {
        if isOn && !isPlaying(use) {
            if effects.muted { return "Saved, but all sound effects are off." }
            switch use {
            case .start:
                return library.isEnabled(use) ? "Saved, but Recording start is using Audio Settings."
                    : "Saved, but Recording start is off."
            case .stop:
                return library.isEnabled(use) ? "Saved, but Recording stop is using Audio Settings."
                    : "Saved, but Recording stop is off."
            case .send:
                return "Saved, but Codex send is off."
            }
        }
        switch use {
        case .start:
            return isOn || library.usesSelection(use) ? "Play this when recording starts."
                : "Play this when recording starts, instead of the sound from Audio Settings."
        case .stop:
            return isOn || library.usesSelection(use) ? "Play this when recording stops."
                : "Play this when recording stops, instead of the sound from Audio Settings."
        case .send:
            return "Play this when you send a message in Codex."
        }
    }

    private func isPlaying(_ use: SoundUse) -> Bool {
        !effects.muted && library.isEnabled(use) && library.usesSelection(use)
    }

    /// Adding a sound means you want to hear it, so Start or Stop moves over from Audio
    /// Settings. Switches stay as they are, since being off is its own choice. — Claude Opus 5.6
    private func select(_ on: Bool, _ clip: RecordingClip, for use: SoundUse) {
        keptVisible.insert(clip.id)
        guard let role = use.role else {
            do {
                try library.setSend(clip, on: on)
                gongRoom.refresh()
                saveFailed = false
            } catch { saveFailed = true }
            return
        }
        if on && !clip.favourite && !library.sharedPicks {
            do { try library.star(clip, on: true) }
            catch { starError = true; return }
        }
        let saved = update { selection in
            if on { selection[keyPath: role.chosen].insert(clip.id) }
            else { selection[keyPath: role.chosen].remove(clip.id) }
        }
        guard on, saved else { return }
        if use == .start { library.useStartPicks = true } else { library.useStopPicks = true }
    }

    private func details(_ clip: RecordingClip) -> String {
        var parts: [String] = []
        if clip.milliseconds >= 1000 {
            let seconds = (Double(clip.milliseconds) / 1000).formatted(.number.precision(.fractionLength(1)))
            parts.append(String(localized: "\(seconds) s"))
        } else if clip.milliseconds > 0 {
            parts.append(String(localized: "\(clip.milliseconds) ms"))
        }
        parts.append(clip.source)
        // With a linked picker these are the Start and Stop buttons already on the row.
        if !library.sharedPicks && clip.goodStart { parts.append(String(localized: "Good start")) }
        if !library.sharedPicks && clip.goodEnd { parts.append(String(localized: "Good end")) }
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

    private func offered(_ filters: [Filter]) -> [Filter] {
        filters.filter { option in
            switch option {
            case .all, .selected, .start, .stop: true
            // Keep the current one, so a reload never leaves the control blank.
            case .send: option == filter || library.sendAvailable
            case .starred, .new, .gongs: option == filter || library.clips.contains { matches($0, option) }
            }
        }
    }

    private func matches(_ clip: RecordingClip, _ filter: Filter) -> Bool {
        switch filter {
        case .all: true
        case .starred: clip.favourite
        case .new: clip.isNew
        case .gongs: clip.gongID != nil
        case .selected: SoundUse.allCases.contains { library.isSelected(clip, for: $0) }
        case .start: library.isSelected(clip, for: .start)
        case .stop: library.isSelected(clip, for: .stop)
        case .send: library.isSelected(clip, for: .send)
        }
    }

    // MARK: Saving

    private var hasPicks: Bool { library.clips.contains { $0.goodStart || $0.goodEnd } }

    /// Someone who has only picked starts keeps the stop sounds they have. — Claude Opus 5.6
    private var picks: RecordingSoundSelection {
        var result = library.selection
        result.usePicks(from: library.clips)
        return result
    }

    private var usesPicks: Bool {
        picks == library.selection
            && (library.useStartPicks || !library.clips.contains { $0.goodStart })
            && (library.useStopPicks || !library.clips.contains { $0.goodEnd })
    }

    private func usePicks() {
        let picks = self.picks
        guard update({ $0 = picks }) else { return }
        if library.clips.contains(where: { $0.goodStart }) { library.useStartPicks = true }
        if library.clips.contains(where: { $0.goodEnd }) { library.useStopPicks = true }
    }

    private func saveVolume() {
        if volume != library.selection.volume { update { $0.volume = volume } }
    }

    @discardableResult
    private func update(_ change: (inout RecordingSoundSelection) -> Void) -> Bool {
        var selection = library.selection
        change(&selection)
        let saved = library.apply(selection)
        saveFailed = !saved
        return saved
    }
}

extension RecordingSoundLibrary {
    /// Counts only sounds that still exist, since only those can play. — Claude Opus 5.6
    func chosenCount(_ role: CustomSoundManager.SoundType) -> Int {
        let chosen = selection[keyPath: role.chosen]
        return clips.reduce(0) { $0 + (chosen.contains($1.id) ? 1 : 0) }
    }
}

private extension RecordingSoundLibrary {
    func isEnabled(_ use: SoundUse) -> Bool {
        switch use {
        case .start: startEnabled
        case .stop: stopEnabled
        case .send: sendAvailable && sendEnabled
        }
    }

    /// Follows playback: an empty selection falls back to the sound in Audio Settings, even
    /// when selected sounds are preferred. — Claude Opus 5.6
    func usesSelection(_ use: SoundUse) -> Bool {
        guard count(use) > 0 else { return false }
        return switch use {
        case .start: useStartPicks
        case .stop: useStopPicks
        case .send: true
        }
    }

    func count(_ use: SoundUse) -> Int {
        guard let role = use.role else { return clips.filter { isSelected($0, for: use) }.count }
        return chosenCount(role)
    }

    func isSelected(_ clip: RecordingClip, for use: SoundUse) -> Bool {
        guard let role = use.role else { return sendAvailable && clip.codexSend == true }
        return selection[keyPath: role.chosen].contains(clip.id)
    }
}

private extension CustomSoundManager.SoundType {
    var chosen: WritableKeyPath<RecordingSoundSelection, Set<String>> {
        self == .start ? \.start : \.stop
    }
}
