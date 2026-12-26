// Ethan's surf follows his waking hours. These tests use invented mornings,
// no real sleep events, helper changes or live notification settings. — GPT-6.3 Astra
import Foundation
import Testing
@testable import VoiceInkPlusPlus

@MainActor @Suite(.serialized)
struct SurfRoutineTests {
    private var hours: QuietHoursSnapshot {
        .init(enabled: true, bedtime: "02:00", wakeUp: "11:00", timeZone: "Europe/London",
              silenceCompletionSound: false, configured: true, quietNow: false)
    }

    private func stamp(_ value: String) throws -> Date {
        try #require(ISO8601DateFormatter().date(from: value))
    }

    @Test func sunsetMovesIntoTheEveningAndBedtimeIsDeepestNight() throws {
        let schedule = try #require(SurfRoutine(hours))
        let morning = try stamp("2026-12-26T11:00:00Z")
        let evening = try stamp("2026-12-26T21:38:00Z")
        let cycle = try #require(schedule.cycle(containing: evening, estimate: nil))
        let sunset = try stamp("2026-12-26T22:42:00Z")
        let bed = try stamp("2026-12-27T02:00:00Z")
        #expect(cycle.sunrise == morning && cycle.sunset == sunset && cycle.bedtime == bed)
        #expect(cycle.light(at: morning).dayProgress == 0)
        #expect(cycle.light(at: evening).solarElevation > 0)
        #expect(cycle.light(at: evening).dayProgress > 0.8)
        #expect(abs(cycle.light(at: sunset).solarElevation) < 0.001)
        #expect(cycle.light(at: bed).nightProgress == 0.5)
        #expect(cycle.light(at: bed.addingTimeInterval(-60)).nightProgress < 0.5)
        #expect(cycle.light(at: bed.addingTimeInterval(60)).nightProgress > 0.5)
    }

    @Test func handlesDayShiftsMidnightAndBothClockChanges() throws {
        for (start, end) in [("11:00","02:00"), ("06:00","22:00"), ("00:00","16:00"), ("01:30","18:00")] {
            var s = hours
            s.wakeUp = start
            s.bedtime = end
            let schedule = try #require(SurfRoutine(s))
            for moment in ["2026-12-27T00:00:00Z","2026-03-29T01:00:00Z","2026-10-25T01:00:00Z"] {
                let date = try stamp(moment)
                let before = date.addingTimeInterval(-1)
                let c = try #require(schedule.cycle(containing: date, estimate: nil))
                let a = try #require(schedule.cycle(containing: before, estimate: nil))
                #expect(c.sunrise <= date && date < c.nextSunrise)
                #expect(c.sunset < c.bedtime && c.bedtime < c.nextSunrise)
                #expect(abs(a.light(at: before).solarElevation - c.light(at: date).solarElevation) < 0.02)
            }
        }
    }

    @Test func onlyLongSleepsNearWakeTimeAdjustTheNextSunrise() throws {
        let key = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: key))
        defer { defaults.removePersistentDomain(forName: key) }
        let sky = SurfRoutineStore(defaults: defaults)
        sky.apply(hours)
        let wake = try stamp("2026-12-26T12:00:00Z")
        sky.wake(at: wake)
        sky.sleep(at: wake.addingTimeInterval(-3600))
        sky.wake(at: wake)
        sky.sleep(at: wake.addingTimeInterval(-12 * 3600))
        sky.wake(at: wake.addingTimeInterval(-7 * 3600))
        #expect(sky.estimate == nil)
        sky.sleep(at: wake.addingTimeInterval(-10 * 3600))
        sky.wake(at: wake)
        let cycle = try #require(sky.cycle(at: wake))
        #expect(cycle.sunrise == wake.addingTimeInterval(-45 * 60))
        let restarted = SurfRoutineStore(defaults: defaults)
        restarted.apply(hours)
        #expect(restarted.cycle(at: wake)?.sunrise == cycle.sunrise)
        #expect(restarted.estimate == sky.estimate)
        restarted.setEnabled(false)
        #expect(restarted.estimate == nil && restarted.cycle(at: wake) == nil)
        #expect(restarted.light(at: wake) == SurfDaylight.at(wake, in: .autoupdatingCurrent))
        #expect(!SurfRoutineStore(defaults: defaults).followsSchedule)
        #expect(defaults.data(forKey: SurfRoutineStore.estimateKey) == nil)
    }

    @Test func learnsOncePerMorningEvenAcrossMidnightAndForgetsOnEdit() throws {
        var s = hours
        s.wakeUp = "00:15"
        s.bedtime = "16:00"
        let routine = try #require(SurfRoutine(s))
        let wake = try stamp("2026-12-26T23:15:00Z")
        let learned = try #require(routine.learning(from: wake, previous: nil))
        #expect(routine.offset(learned) == -15)
        #expect(routine.learning(from: wake.addingTimeInterval(7200), previous: learned) == learned)
        #expect(routine.cycle(containing: wake, estimate: learned)?.nextSunrise == wake.addingTimeInterval(2700))
        let next = routine.learning(from: wake.addingTimeInterval(86400), previous: learned)
        #expect(routine.offset(next) < -15)
        let edited = try #require(SurfRoutine(hours))
        #expect(edited.offset(learned) == 0)
    }

    @Test func localDaylightWhenHoursAreDisabledMissingOrBroken() {
        var s = hours
        s.enabled = false
        #expect(SurfRoutine(s) == nil)
        s = hours
        s.configured = false
        #expect(SurfRoutine(s) == nil)
        s = hours
        s.error = "Unavailable"
        #expect(SurfRoutine(s) == nil)
        s = hours
        s.bedtime = s.wakeUp
        #expect(SurfRoutine(s) == nil)
        s = hours
        s.wakeUp = "24:00"
        #expect(SurfRoutine(s) == nil)
        s = hours
        s.timeZone = "Missing"
        #expect(SurfRoutine(s) == nil)
    }
}
