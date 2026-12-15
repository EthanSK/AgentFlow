import Foundation
import Testing
@testable import VoiceInkPlusPlus

/// Agent Flow's Settings must speak the shared notification helper's contract.
/// The helper remains the only schedule and validation owner. — GPT-6.1 Sol
struct NotificationQuietHoursTests {
    @Test func sharedScheduleDecodesWithoutAnotherPreferenceStore() throws {
        let json = #"{"enabled":true,"bedtime":"02:00","wake_up":"11:00","time_zone":"Europe/London","silence_completion_sound":true,"configured":true,"quiet_now":false,"next_quiet_start":"2026-12-08T02:00:00+00:00"}"#
        let value = try JSONDecoder().decode(QuietHoursSnapshot.self, from: Data(json.utf8))
        #expect(value.enabled)
        #expect(value.onlyWhenDocked == nil)
        #expect(value.bedtime == "02:00")
        #expect(value.wakeUp == "11:00")
        #expect(value.timeZone == "Europe/London")
        #expect(value.silenceCompletionSound)
        #expect(QuietHoursChoice(value).setArguments == ["set", "--enabled", "on", "--bedtime", "02:00", "--wake-up", "11:00", "--silence-completion-sound", "on", "--time-zone", "Europe/London"])
    }

    @Test func dockedSpeechStaysIndependentOfDisabledQuietHours() throws {
        let json = #"{"enabled":false,"bedtime":"02:00","wake_up":"11:00","time_zone":"Europe/London","silence_completion_sound":false,"configured":true,"quiet_now":false,"only_when_docked":true}"#
        let value = try JSONDecoder().decode(QuietHoursSnapshot.self, from: Data(json.utf8))
        var choice = QuietHoursChoice(value)
        #expect(choice.onlyWhenDocked == true)
        #expect(!choice.enabled)
        #expect(choice.setArguments(for: [.docking]) == ["set", "--only-when-docked", "on"])
        #expect(!choice.setArguments(for: [.schedule]).contains("--only-when-docked"))
        choice.onlyWhenDocked = false
        #expect(choice.setArguments(for: [.docking]) == ["set", "--only-when-docked", "off"])
        choice.bedtime = "03:00"
        #expect(choice.setArguments == ["set", "--enabled", "off", "--bedtime", "03:00", "--wake-up", "11:00",
                                       "--silence-completion-sound", "off", "--time-zone", "Europe/London",
                                       "--only-when-docked", "off"])
        let invalid = json.replacingOccurrences(of: "true}", with: "1}")
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(QuietHoursSnapshot.self, from: Data(invalid.utf8))
        }
    }

    @Test func rejectedTimeKeepsTheSharedValidationMessage() {
        let result = QuietHoursResult.decode(stdout: Data(#"{"error":"bedtime and wake_up must be different times"}"#.utf8), status: 1)
        #expect(result == .failed("bedtime and wake_up must be different times"))
        #expect(QuietHoursCopy.saveFailure("bedtime and wake_up must be different times") == "Not saved: bedtime and wake up need different times.")
    }

    @Test func timeControlsKeepTheSavedHoursInTheScheduleZone() {
        for clock in ["00:00", "02:00", "11:00", "23:59"] {
            #expect(ClockTime.clock(ClockTime.date(clock, zone: "Europe/London"), zone: "Europe/London") == clock)
        }
    }
}
