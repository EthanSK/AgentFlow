import AppKit
import Combine

/// Ethan's “start the day when I wake up”. Only the illustration uses this
/// clock. Bedtime and Wake up are still owned by Quiet Hours. — GPT-6.3 Astra
struct SurfRoutine: Equatable {
    let zone: TimeZone
    let wake: Int
    let bed: Int

    init?(_ snapshot: QuietHoursSnapshot) {
        func minutes(_ clock: String) -> Int? {
            let fields = clock.split(separator: ":", omittingEmptySubsequences: false)
            guard fields.count == 2, let h = Int(fields[0]), (0..<24).contains(h),
                  let m = Int(fields[1]), (0..<60).contains(m) else { return nil }
            return 60 * h + m
        }
        guard snapshot.configured, snapshot.enabled, snapshot.error == nil,
              let zone = TimeZone(identifier: snapshot.timeZone),
              let wake = minutes(snapshot.wakeUp), let bed = minutes(snapshot.bedtime),
              wake != bed else { return nil }
        self.zone = zone
        self.wake = wake
        self.bed = bed
    }

    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        return cal
    }

    /// A single local estimate, never a log of computer use. A long display
    /// sleep is a clue, not proof of when someone woke up. — GPT-6.3 Astra
    struct Estimate: Codable, Equatable {
        let schedule: String
        let day: Date
        let shift: Int
    }

    fileprivate var signature: String { "\(zone.identifier)/\(wake)/\(bed)" }

    func offset(_ estimate: Estimate?) -> Int {
        guard let estimate, estimate.schedule == signature else { return 0 }
        let gap = abs(wake - bed)
        let limit = min(90, min(gap, 1440 - gap) / 2)
        return max(-limit, min(limit, estimate.shift))
    }

    func learning(from date: Date, previous: Estimate?) -> Estimate? {
        let cal = calendar
        let local = cal.component(.hour, from: date) * 60 + cal.component(.minute, from: date)
        let delta = (local - wake + 2160) % 1440 - 720
        guard abs(delta) <= 120 else { return previous }
        // Bucket by the scheduled morning, even when it straddles midnight.
        let day = cal.startOfDay(for: date.addingTimeInterval(Double(-delta * 60)))
        if let previous, previous.schedule == signature, previous.day >= day { return previous }
        let shift = min(90, max(-90, (3 * offset(previous) + delta) / 4))
        return Estimate(schedule: signature, day: day, shift: shift)
    }

    struct Cycle {
        let sunrise: Date
        let bedtime: Date
        let nextSunrise: Date
        // The calendar day this sunrise belongs to. Its evening keeps one sky
        // past midnight and through to the following dawn.
        let day: Int
        // Leave the last part of the evening for sunset, twilight and moonrise.
        var sunset: Date { sunrise.addingTimeInterval(bedtime.timeIntervalSince(sunrise) * 0.78) }

        func light(at date: Date) -> SurfDaylight {
            func progress(_ start: Date, _ end: Date) -> Double {
                date.timeIntervalSince(start) / end.timeIntervalSince(start)
            }
            let angle: Double
            if date < sunset {
                angle = (progress(sunrise, sunset) - 0.5) * .pi
            } else if date < bedtime {
                angle = (1 + progress(sunset, bedtime)) * .pi / 2
            } else {
                angle = (progress(bedtime, nextSunrise) - 2) * .pi / 2
            }
            return SurfDaylight.cycle(angle: angle, halfDay: .pi / 2, elevation: 43 * cos(angle),
                                      day: date < bedtime ? day : day + 1, date: date)
        }
    }

    func cycle(containing date: Date, estimate: Estimate?) -> Cycle? {
        let cal = calendar
        let start = (wake + offset(estimate) + 1440) % 1440
        // Resolve each wall-clock anchor once on its own calendar day, then
        // interpolate elapsed time. A repeated hour cannot reverse the tide.
        func anchor(_ minutes: Int, day: Date) -> Date? {
            cal.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0,
                     of: day, matchingPolicy: .nextTime, repeatedTimePolicy: .first)
        }
        guard let today = anchor(start, day: date),
              let first = cal.date(byAdding: .day, value: date < today ? -1 : 0,
                                   to: cal.startOfDay(for: date)),
              let second = cal.date(byAdding: .day, value: 1, to: first),
              let sunrise = anchor(start, day: first),
              let bedtime = anchor(bed, day: start < bed ? first : second),
              let next = anchor(start, day: second),
              sunrise <= date, date < next, sunrise < bedtime, bedtime < next else { return nil }
        let local = first.timeIntervalSince1970 + Double(zone.secondsFromGMT(for: first))
        return Cycle(sunrise: sunrise, bedtime: bedtime, nextSunrise: next, day: Int((local / 86400).rounded()))
    }
}

@MainActor
final class SurfRoutineStore: ObservableObject {
    static let shared = SurfRoutineStore()
    static let enabledKey = "AgentFlowSurfFollowWakeTime"
    static let estimateKey = "AgentFlowSurfWakeEstimate"
    let hours: QuietHoursStore
    private let defaults: UserDefaults
    private var subscriptions = Set<AnyCancellable>()
    private var asleepSince: Date?
    private var lastRead: Date?
    @Published private(set) var followsSchedule: Bool
    @Published private(set) var routine: SurfRoutine?
    @Published private(set) var estimate: SurfRoutine.Estimate?

    init(hours: QuietHoursStore = .fromBundle(), defaults: UserDefaults = .standard) {
        self.hours = hours
        self.defaults = defaults
        followsSchedule = defaults.object(forKey: Self.enabledKey) as? Bool ?? true
        if let data = defaults.data(forKey: Self.estimateKey) {
            estimate = try? JSONDecoder().decode(SurfRoutine.Estimate.self, from: data)
        }
        hours.$snapshot.compactMap { $0 }.sink { [weak self] in self?.apply($0) }.store(in: &subscriptions)
    }

    func start() {
        guard hours.isAvailable else { return }
        let center = NSWorkspace.shared.notificationCenter
        center.publisher(for: NSWorkspace.screensDidSleepNotification)
            .merge(with: center.publisher(for: NSWorkspace.willSleepNotification))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.sleep(at: Date()) }.store(in: &subscriptions)
        center.publisher(for: NSWorkspace.screensDidWakeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.wake(at: Date())
                self?.refresh()
            }.store(in: &subscriptions)
        refresh()
    }

    func refresh() {
        guard followsSchedule, hours.isAvailable,
              ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        if let lastRead, abs(lastRead.timeIntervalSinceNow) < 60 { return }
        lastRead = Date()
        hours.load()
    }

    func apply(_ snapshot: QuietHoursSnapshot) {
        let updated = SurfRoutine(snapshot)
        if updated != routine {
            asleepSince = nil
            routine = updated
        }
        if let estimate, snapshot.error == nil, updated?.signature != estimate.schedule {
            clearEstimate()
        }
    }

    func setEnabled(_ enabled: Bool) {
        followsSchedule = enabled
        defaults.set(enabled, forKey: Self.enabledKey)
        if enabled { refresh() } else { clearEstimate() }
    }

    private func clearEstimate() {
        asleepSince = nil
        estimate = nil
        defaults.removeObject(forKey: Self.estimateKey)
    }

    func sleep(at date: Date) {
        guard followsSchedule, routine != nil, asleepSince == nil else { return }
        asleepSince = date
    }

    func wake(at date: Date) {
        defer { asleepSince = nil }
        guard let asleepSince, date.timeIntervalSince(asleepSince) >= 3 * 3600,
              followsSchedule, let routine,
              let next = routine.learning(from: date, previous: estimate),
              next != estimate, let data = try? JSONEncoder().encode(next) else { return }
        estimate = next
        defaults.set(data, forKey: Self.estimateKey)
    }

    func cycle(at date: Date) -> SurfRoutine.Cycle? {
        followsSchedule ? routine?.cycle(containing: date, estimate: estimate) : nil
    }

    func light(at date: Date) -> SurfDaylight {
        cycle(at: date)?.light(at: date) ?? SurfDaylight.at(date, in: .autoupdatingCurrent)
    }
}
