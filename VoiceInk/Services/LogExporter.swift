import Foundation
import OSLog
import AppKit
import Combine

@MainActor
final class LogExporter: ObservableObject {
    static let shared = LogExporter()

    @Published private(set) var extraUntil: Date?
    @Published private(set) var extraCount = 0
    @Published private(set) var extraClearFailed = false
    private let defaults: UserDefaults
    private let extraFolder: URL
    private let extraBuild: String
    private let now: () -> Date
    private var extraTimer: Task<Void, Never>?
    private var wakeObserver: NSObjectProtocol?
    private let wakeCenter: NotificationCenter
    private var soundEvents: [SoundEvent] = []

    /// The local installer requests one fixed window per build; relaunch never renews it.
    /// Only sound timing and playback outcomes are retained. — GPT-6.1 Sol
    private struct ExtraWindow: Codable { let build: String; let expiresAt: TimeInterval }
    private struct SoundEvent: Codable {
        let at: Date
        let role: String
        let place: Double?
        let outcome: String
        let seconds: Double?
    }

    private let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "LogExporter")
    private let subsystem = "com.prakashjoshipax.voiceink"
    private let maxSessionsToKeep = 3
    private let sessionsKey = "logExporter.sessionStartDates.v1"

    private(set) var sessionStartDates: [Date] = []

    init(defaults: UserDefaults = .standard,
         extraFolder: URL? = nil,
         build: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "unknown",
         now: @escaping () -> Date = Date.init,
         observeWake: Bool = true) {
        // A standalone test host must never clear the installed app's private window.
        // Found and fixed by GPT-6.1 Sol.
        self.extraFolder = extraFolder ?? (Bundle.main.bundleIdentifier == "com.ethansk.VoiceInkPlusPlus"
            ? URL.applicationSupportDirectory.appending(path: "com.ethansk.VoiceInkPlusPlus/Development Diagnostics")
            : FileManager.default.temporaryDirectory.appending(path: "AgentFlow-test-diagnostics-\(ProcessInfo.processInfo.processIdentifier)"))
        self.defaults = defaults
        self.extraBuild = build
        self.now = now
        self.wakeCenter = NSWorkspace.shared.notificationCenter
        var loadedDates: [Date] = []
        if let data = defaults.data(forKey: sessionsKey),
           let dates = try? JSONDecoder().decode([Date].self, from: data) {
            loadedDates = dates
        }

        sessionStartDates = [Date()] + loadedDates
        sessionStartDates = Array(sessionStartDates.prefix(maxSessionsToKeep))
        saveSessions()

        logger.notice("🎙️ LogExporter initialized, \(self.sessionStartDates.count, privacy: .public) session(s) tracked")
        refreshExtraDiagnostics()
        if observeWake {
            wakeObserver = wakeCenter.addObserver(
                forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
            ) { [weak self] _ in
                Task { @MainActor in self?.refreshExtraDiagnostics() }
            }
        }
    }

    deinit {
        extraTimer?.cancel()
        if let wakeObserver { wakeCenter.removeObserver(wakeObserver) }
    }

    /// Reads the installer's private request, expires overdue data, and keeps the original
    /// deadline through sleep and relaunch. Public installs without a request stay off.
    /// — GPT-6.1 Sol
    func refreshExtraDiagnostics() {
        extraTimer?.cancel()
        let request = extraFolder.appending(path: "request.json")
        guard let raw = try? Data(contentsOf: request),
              let window = try? JSONDecoder().decode(ExtraWindow.self, from: raw),
              window.build == extraBuild,
              window.expiresAt.isFinite,
              window.expiresAt > now().timeIntervalSince1970,
              window.expiresAt <= now().addingTimeInterval(7 * 24 * 60 * 60).timeIntervalSince1970 else {
            stopExtraDiagnostics()
            return
        }
        extraUntil = Date(timeIntervalSince1970: window.expiresAt)
        soundEvents = (try? Data(contentsOf: extraFolder.appending(path: "sounds.json")))
            .flatMap { try? JSONDecoder().decode([SoundEvent].self, from: $0) } ?? []
        soundEvents = Array(soundEvents.suffix(256))
        extraCount = soundEvents.count
        let remaining = window.expiresAt - now().timeIntervalSince1970
        extraTimer = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(max(0, remaining))) }
            catch { return }
            self?.refreshExtraDiagnostics()
        }
    }

    /// Records no words, audio, paths or destinations, and never runs on the audio queue.
    /// A full window retains only its newest 256 outcomes. — GPT-6.1 Sol
    func recordSound(role: String, place: Double?, outcome: String, seconds: Double?) {
        guard let extraUntil else { return }
        guard now() < extraUntil else { stopExtraDiagnostics(); return }
        soundEvents.append(SoundEvent(at: now(), role: role, place: place, outcome: outcome, seconds: seconds))
        soundEvents = Array(soundEvents.suffix(256))
        do {
            try FileManager.default.createDirectory(at: extraFolder, withIntermediateDirectories: true,
                                                   attributes: [.posixPermissions: 0o700])
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: extraFolder.path)
            let file = extraFolder.appending(path: "sounds.json")
            try JSONEncoder().encode(soundEvents).write(to: file, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            extraCount = soundEvents.count
        } catch {
            stopExtraDiagnostics()
            logger.error("Extra sound diagnostics could not be saved")
        }
    }

    /// Stops the development window and clears only its two owned files. — GPT-6.1 Sol
    func stopExtraDiagnostics() {
        extraTimer?.cancel()
        extraTimer = nil
        extraUntil = nil
        extraCount = 0
        soundEvents.removeAll()
        for name in ["request.json", "sounds.json"] {
            try? FileManager.default.removeItem(at: extraFolder.appending(path: name))
        }
        extraClearFailed = ["request.json", "sounds.json"].contains {
            FileManager.default.fileExists(atPath: extraFolder.appending(path: $0).path)
        }
    }

    private func saveSessions() {
        if let data = try? JSONEncoder().encode(sessionStartDates) {
            defaults.set(data, forKey: sessionsKey)
        }
    }

    func exportLogs() async throws -> URL {
        if extraUntil != nil, now() >= extraUntil! { stopExtraDiagnostics() }
        logger.notice("🎙️ Starting log export")

        var logs = try await fetchLogs()
        if !soundEvents.isEmpty,
           let data = try? JSONEncoder().encode(soundEvents), let text = String(data: data, encoding: .utf8) {
            logs += ["", "=== Temporary sound diagnostics ===", text]
        }
        let fileURL = try saveLogsToFile(logs)

        logger.notice("🎙️ Log export completed: \(fileURL.path, privacy: .public)")
        return fileURL
    }

    private func fetchLogs() async throws -> [String] {
        let systemInfo = await MainActor.run {
            SystemInfoService.shared.getSystemInfoString()
        }

        let store = try OSLogStore(scope: .system)
        let predicate = NSPredicate(format: "subsystem == %@", subsystem)

        var logLines: [String] = []
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"

        logLines.append("=== Agent Flow Diagnostic Logs ===")
        logLines.append("Export Date: \(dateFormatter.string(from: Date()))")
        logLines.append("Subsystem: \(subsystem)")
        logLines.append("Total Sessions: \(sessionStartDates.count)")
        logLines.append("================================")
        logLines.append("")
        logLines.append(systemInfo)
        logLines.append("")

        // Build session ranges with labels
        let totalSessions = sessionStartDates.count
        var sessionRanges: [(label: String, start: Date, end: Date?)] = []

        for i in 0..<totalSessions {
            let start = sessionStartDates[i]
            let end: Date? = (i == 0) ? nil : sessionStartDates[i - 1]
            let sessionNumber = totalSessions - i

            let label: String
            if totalSessions == 1 {
                label = "Session 1 (Current)"
            } else if i == 0 {
                label = "Session \(sessionNumber) (Current)"
            } else if i == totalSessions - 1 {
                label = "Session 1 (Oldest)"
            } else {
                label = "Session \(sessionNumber)"
            }

            sessionRanges.append((label, start, end))
        }

        // Fetch logs for each session (oldest first for chronological order)
        for (label, startDate, endDate) in sessionRanges.reversed() {
            logLines.append("--- \(label) ---")
            logLines.append("")

            let position = store.position(date: startDate)
            let entries = try store.getEntries(at: position, matching: predicate)

            var sessionLogCount = 0
            for entry in entries {
                guard let logEntry = entry as? OSLogEntryLog else { continue }

                if let endDate, logEntry.date >= endDate { break }

                let timestamp = dateFormatter.string(from: logEntry.date)
                let level = logLevelString(logEntry.level)
                let category = logEntry.category
                let message = logEntry.composedMessage

                logLines.append("[\(timestamp)] [\(level)] [\(category)] \(message)")
                sessionLogCount += 1
            }

            if sessionLogCount == 0 {
                logLines.append("No logs found for this session.")
            }

            logLines.append("")
        }

        return logLines
    }

    private func logLevelString(_ level: OSLogEntryLog.Level) -> String {
        switch level {
        case .undefined: return "UNDEFINED"
        case .debug: return "DEBUG"
        case .info: return "INFO"
        case .notice: return "NOTICE"
        case .error: return "ERROR"
        case .fault: return "FAULT"
        @unknown default: return "UNKNOWN"
        }
    }

    private func saveLogsToFile(_ logs: [String]) throws -> URL {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let timestamp = dateFormatter.string(from: Date())
        let fileName = "Agent Flow Logs \(timestamp).log"

        guard let downloadsURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else {
            throw NSError(domain: "LogExporter", code: 1, userInfo: [NSLocalizedDescriptionKey: "Downloads directory unavailable"])
        }

        let fileURL = downloadsURL.appendingPathComponent(fileName)
        let content = logs.joined(separator: "\n")
        try content.write(to: fileURL, atomically: true, encoding: .utf8)

        return fileURL
    }
}
