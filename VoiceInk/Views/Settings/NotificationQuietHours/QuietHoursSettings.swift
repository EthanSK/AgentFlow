import AppKit
import SwiftUI

/// Reads and saves quiet hours only through `quiet_hours.py`, the one settings
/// owner, so this window can never disagree with the speech gate. Edits save
/// automatically; a rejected value leaves the saved file unchanged and says so.
/// — Claude Opus 5.5
final class QuietHoursStore: ObservableObject {
    @Published private(set) var snapshot: QuietHoursSnapshot?
    @Published private(set) var choice: QuietHoursChoice?
    @Published private(set) var problem: String?

    private let python: URL
    private let script: URL
    private let environment: [String: String]
    private let worker = DispatchQueue(label: "com.ethansk.codex-speech-settings.quiet-hours")
    private var pendingSave: DispatchWorkItem?
    private var edits = 0
    private var unsaved = Set<QuietHoursChoice.Edit>()

    init(python: URL, script: URL, environment: [String: String] = [:]) {
        self.python = python
        self.script = script
        self.environment = environment
    }

    /// Read the live shared helper; Agent Flow and the compatibility window use
    /// the same settings owner. — Claude Opus 5.5; GPT-6.1 Sol
    static func fromBundle(_ bundle: Bundle = .main) -> QuietHoursStore {
        let info = bundle.infoDictionary ?? [:]
        let python = info["CodexSpeechPython"] as? String ?? "/usr/bin/python3"
        let script = info["CodexSpeechQuietHoursScript"] as? String ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".codex/skills/speak-action-reminder/scripts/quiet_hours.py").path
        return QuietHoursStore(python: URL(fileURLWithPath: python), script: URL(fileURLWithPath: script))
    }

    var isAvailable: Bool { FileManager.default.fileExists(atPath: script.path) }

    // MARK: Reading

    /// Refresh the status. Controls follow the saved file unless an edit is
    /// waiting or was rejected, so a refresh never discards what was picked. — Claude Opus 5.5
    func load() {
        worker.async { [self] in
            let result = run(["show"])
            DispatchQueue.main.async { self.apply(loaded: result) }
        }
    }

    func loadNow() { apply(loaded: run(["show"])) }

    private func apply(loaded result: QuietHoursResult) {
        switch result {
        case .snapshot(let shown):
            snapshot = shown
            if unsaved.isEmpty && pendingSave == nil && (problem == nil || choice == nil) {
                choice = QuietHoursChoice(shown)
                problem = nil
            }
        case .failed(let reason):
            if snapshot == nil { problem = "Couldn't read quiet hours: \(reason)." }
        }
    }

    // MARK: Saving

    /// Apply one control's change; switches save at once, times after a pause. — Claude Opus 5.5
    func update(debounce: Bool = false, field: QuietHoursChoice.Edit = .schedule, _ change: (inout QuietHoursChoice) -> Void) {
        guard var next = choice else { return }
        change(&next)
        guard next != choice else { return }
        choice = next
        unsaved.insert(field)
        edits += 1
        pendingSave?.cancel()
        let edit = edits
        let save = DispatchWorkItem { [weak self] in self?.save(next, edit: edit) }
        pendingSave = save
        DispatchQueue.main.asyncAfter(deadline: .now() + (debounce ? 0.4 : 0), execute: save)
    }

    /// Save the last edit after any older write and wait for it before quitting.
    /// Found and fixed by GPT-6.1 Sol. — Claude Opus 5.5; GPT-6.1 Sol
    func flush() {
        if let save = pendingSave, let choice {
            save.cancel()
            pendingSave = nil
            let arguments = choice.setArguments(for: unsaved)
            let result = worker.sync { run(arguments) }
            finish(result, saved: choice, edit: edits)
        } else {
            worker.sync {}  // Finish an in-flight save before this process exits.
        }
    }

    private func save(_ choice: QuietHoursChoice, edit: Int) {
        pendingSave = nil
        let arguments = choice.setArguments(for: unsaved)
        worker.async { [self] in
            let result = run(arguments)
            DispatchQueue.main.async { self.finish(result, saved: choice, edit: edit) }
        }
    }

    private func finish(_ result: QuietHoursResult, saved: QuietHoursChoice, edit: Int) {
        guard edit == edits else { return }  // A newer edit is on its way.
        switch result {
        case .snapshot(let shown):
            snapshot = shown
            unsaved.removeAll()
            problem = nil
            if pendingSave == nil { choice = QuietHoursChoice(shown) }
        case .failed(let reason):
            problem = QuietHoursCopy.saveFailure(reason)
        }
    }

    // MARK: Command

    private func run(_ arguments: [String]) -> QuietHoursResult {
        guard FileManager.default.fileExists(atPath: script.path) else {
            return .failed("quiet_hours.py is missing at \(script.path)")
        }
        let process = Process()
        process.executableURL = python
        process.arguments = [script.path] + arguments
        process.environment = ProcessInfo.processInfo.environment.merging(environment) { $1 }
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return .failed(error.localizedDescription)
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return QuietHoursResult.decode(stdout: data, status: process.terminationStatus)
    }
}

/// The Codex Speech window: quiet hours for spoken Codex notifications.
/// Wording follows Ethan's terms ("bedtime", "wake up", "quiet"); the window
/// title supplies "Codex Speech", so rows don't repeat it. — Claude Opus 5.5
struct QuietHoursSettingsView: View {
    @ObservedObject var store: QuietHoursStore
    var macZone: TimeZone = .current

    var body: some View {
        Form { QuietHoursSettingsRows(store: store, macZone: macZone) }
            .formStyle(.grouped)
            .frame(width: 460)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The original Opus controls, embedded directly in Agent Flow's Settings form.
/// Keep the schedule in the shared helper, with one editable UI source here.
/// — Claude Opus 5.5; GPT-6.1 Sol
struct QuietHoursSettingsRows: View {
    @ObservedObject var store: QuietHoursStore
    var macZone: TimeZone = .current

    var body: some View {
        Group {
            if let choice = store.choice, let snapshot = store.snapshot {
                rows(choice, snapshot)
            } else {
                Text(store.problem ?? "Loading…").foregroundStyle(.secondary)
            }
        }
        .onAppear { store.load() }
        .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { _ in store.load() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in store.load() }
        .onDisappear { store.flush() }
    }

    @ViewBuilder
    private func rows(_ choice: QuietHoursChoice, _ snapshot: QuietHoursSnapshot) -> some View {
        Section {
            // “Still notify, just not speak” applies even outside quiet hours.
            // Keep this switch outside the disabled bedtime group. — GPT-6.3 Astra
            if let docked = choice.onlyWhenDocked {
                Toggle(isOn: Binding(get: { docked }, set: { on in
                    store.update(field: .docking) { $0.onlyWhenDocked = on }
                })) {
                    Text("Speak only when docked")
                    Text("When you’re away from the dock, notifications still appear without speech.")
                }
                .toggleStyle(.switch)
                .accessibilityIdentifier("speech-only-when-docked")
            }
            Toggle(isOn: Binding(get: { choice.enabled }, set: { on in store.update { $0.enabled = on } })) {
                Text("Quiet hours")
                Text(QuietHoursCopy.quietHoursCaption)
            }
            .toggleStyle(.switch)
        } footer: {
            if let status = QuietHoursCopy.status(snapshot) {
                footnote(status, warning: snapshot.error != nil)
            }
        }

        let note = QuietHoursCopy.zoneNote(scheduleZone: choice.timeZone, macZone: macZone)
        Section {
            time("Bedtime", choice.bedtime, zone: choice.timeZone) { clock in store.update(debounce: true) { $0.bedtime = clock } }
            time("Wake up", choice.wakeUp, zone: choice.timeZone) { clock in store.update(debounce: true) { $0.wakeUp = clock } }
            Toggle(isOn: Binding(get: { choice.silenceCompletionSound },
                                 set: { on in store.update { $0.silenceCompletionSound = on } })) {
                Text("Silence completion sound")
                Text(QuietHoursCopy.soundCaption)
            }
            .toggleStyle(.switch)
        } footer: {
            // Only when there is something to say; an empty footer still adds a gap.
            if store.problem != nil || note != nil {
                VStack(alignment: .leading, spacing: 4) {
                    if let problem = store.problem { footnote(problem, warning: true) }
                    if let note { footnote(note) }
                }
            }
        }
        .disabled(!choice.enabled)
    }

    private func time(_ label: String, _ clock: String, zone: String, set: @escaping (String) -> Void) -> some View {
        DatePicker(label, selection: Binding(get: { ClockTime.date(clock, zone: zone) },
                                             set: { set(ClockTime.clock($0, zone: zone)) }),
                   displayedComponents: .hourAndMinute)
            .environment(\.timeZone, TimeZone(identifier: zone) ?? .current)
    }

    private func footnote(_ text: String, warning: Bool = false) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(warning ? AnyShapeStyle(Color.red) : AnyShapeStyle(.secondary))
            .fixedSize(horizontal: false, vertical: true)
    }
}
