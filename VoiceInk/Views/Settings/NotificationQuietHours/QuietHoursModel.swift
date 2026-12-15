import Foundation

// Codex Speech settings: quiet hours (Ethan's "bedtime") for spoken Codex
// notifications. Ethan, 2026-12-07: "Have like a bedtime option. And for me set
// it to 2 a.m. and then wake up at 11 a.m." Terminology: "Bedtime" starts quiet
// hours and "Wake up" ends them.
//
// `scripts/quiet_hours.py` is the one owner of the saved schedule, validation
// and the "is it quiet now?" rule. This file only decodes its `show` output,
// builds its `set` arguments and words the result. No schedule logic lives
// here, so the app can never disagree with the speech gate. — Claude Opus 5.5

/// The `quiet_hours.py show` / `set` result. — Claude Opus 5.5
struct QuietHoursSnapshot: Decodable, Equatable {
    var enabled: Bool
    var bedtime: String
    var wakeUp: String
    var timeZone: String
    var silenceCompletionSound: Bool
    var onlyWhenDocked: Bool?
    var configured: Bool
    var error: String?
    var quietNow: Bool
    var quietUntil: String?
    var nextQuietStart: String?

    enum CodingKeys: String, CodingKey {
        case enabled, bedtime, configured, error
        case wakeUp = "wake_up", timeZone = "time_zone"
        case onlyWhenDocked = "only_when_docked"
        case silenceCompletionSound = "silence_completion_sound"
        case quietNow = "quiet_now", quietUntil = "quiet_until", nextQuietStart = "next_quiet_start"
    }
}

/// What the user picked in the shared notification settings. — Claude Opus 5.5
struct QuietHoursChoice: Equatable {
    var enabled: Bool
    var bedtime: String
    var wakeUp: String
    var timeZone: String
    var silenceCompletionSound: Bool
    var onlyWhenDocked: Bool?

    init(_ snapshot: QuietHoursSnapshot) {
        enabled = snapshot.enabled
        bedtime = snapshot.bedtime
        wakeUp = snapshot.wakeUp
        timeZone = snapshot.timeZone
        silenceCompletionSound = snapshot.silenceCompletionSound
        onlyWhenDocked = snapshot.onlyWhenDocked
    }

    // The helper owns “only when docked”. Its absence means the older
    // helper does not understand the flag. Don't overwrite another window's
    // independent change when editing just the schedule or switch. — GPT-6.3 Astra
    var setArguments: [String] { setArguments(for: [.schedule, .docking]) }

    func setArguments(for edits: Set<Edit>) -> [String] {
        var arguments = ["set"]
        if edits.contains(.schedule) {
            arguments += ["--enabled", enabled ? "on" : "off", "--bedtime", bedtime, "--wake-up", wakeUp,
                          "--silence-completion-sound", silenceCompletionSound ? "on" : "off", "--time-zone", timeZone]
        }
        if edits.contains(.docking), let onlyWhenDocked {
            arguments += ["--only-when-docked", onlyWhenDocked ? "on" : "off"]
        }
        return arguments
    }

    enum Edit { case schedule, docking }

}

/// One `quiet_hours.py` run: a snapshot, or the reason nothing changed. — Claude Opus 5.5
enum QuietHoursResult: Equatable {
    case snapshot(QuietHoursSnapshot)
    case failed(String)

    /// Decode the command's JSON. `set` prints `{"error": ...}` and exits 1
    /// when validation rejects a value; the saved file is then unchanged. — Claude Opus 5.5
    static func decode(stdout: Data, status: Int32) -> QuietHoursResult {
        if let failure = try? JSONDecoder().decode([String: String].self, from: stdout),
           let reason = failure["error"] {
            return .failed(reason)
        }
        if status == 0, let snapshot = try? JSONDecoder().decode(QuietHoursSnapshot.self, from: stdout) {
            return .snapshot(snapshot)
        }
        return .failed("quiet_hours.py exited with status \(status)")
    }
}

enum QuietHoursCopy {
    /// Main switch subtitle: the effect, what still happens and that nothing replays. — Claude Opus 5.5
    static let quietHoursCaption =
        "No spoken notifications from bedtime until wake up. Banners still appear, and skipped speech isn't replayed."
    static let soundCaption = "Only during quiet hours."

    /// Status under the schedule; nil while quiet hours are off. — Claude Opus 5.5
    static func status(_ snapshot: QuietHoursSnapshot, locale: Locale = .current) -> String? {
        if snapshot.error != nil {
            return "Saved quiet hours couldn't be read, so notifications still speak. Change any setting to replace them."
        }
        guard snapshot.enabled else { return nil }
        if snapshot.quietNow, let until = clock(snapshot.quietUntil, zone: snapshot.timeZone, locale: locale) {
            return "Quiet until \(until)."
        }
        if let from = clock(snapshot.nextQuietStart, zone: snapshot.timeZone, locale: locale) {
            return "Quiet from \(from)."
        }
        return nil
    }

    /// A rejected save, led by its consequence. Known reasons get plain words. — Claude Opus 5.5
    static func saveFailure(_ reason: String) -> String {
        switch reason {
        case "bedtime and wake_up must be different times":
            return "Not saved: bedtime and wake up need different times."
        default:
            return "Not saved: \(reason)."
        }
    }

    /// Shown only when this Mac's time zone differs from the schedule's. — Claude Opus 5.5
    static func zoneNote(scheduleZone: String, macZone: TimeZone = .current) -> String? {
        guard let zone = TimeZone(identifier: scheduleZone), zone.identifier != macZone.identifier else { return nil }
        return zone.identifier == "Europe/London" ? "Times are UK time." : "Times are \(zone.identifier) time."
    }

    /// An ISO instant from `show`, as a short clock time in the schedule's zone. — Claude Opus 5.5
    static func clock(_ iso: String?, zone: String, locale: Locale) -> String? {
        guard let iso, let instant = isoInstant(iso), let timeZone = TimeZone(identifier: zone) else { return nil }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        return formatter.string(from: instant)
    }

    static func isoInstant(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: text)
    }
}

/// "HH:MM" in the schedule's zone <-> the Date a time picker edits. — Claude Opus 5.5
enum ClockTime {
    static func date(_ clock: String, zone: String) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone) ?? .current
        let parts = clock.split(separator: ":").compactMap { Int($0) }
        // A fixed winter day keeps every HH:MM representable (no clock change).
        let components = DateComponents(year: 2001, month: 1, day: 1,
                                        hour: parts.first ?? 0, minute: parts.count > 1 ? parts[1] : 0)
        return calendar.date(from: components) ?? Date(timeIntervalSinceReferenceDate: 0)
    }

    static func clock(_ date: Date, zone: String) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone) ?? .current
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }
}
