// Exercises Ethan's shared typing/recognised-speech "charge" with synthetic text
// and controlled dates. No microphone, shortcuts, media or delivery. — GPT-6.1 Sol
import Combine
import Foundation
import Testing
@testable import VoiceInkPlusPlus

struct RecorderOutlineActivityTests {
    private let start = Date(timeIntervalSinceReferenceDate: 12_345)

    @Test @MainActor func wandRateFollowsTheRenderedLapInBothModes() {
        let duration = 0.0001
        var activity = RecorderOutlineActivity(at: start)
        for i in 0..<30 {
            activity.addText(units: 12, at: start.addingTimeInterval(Double(i) * 0.1))
        }
        for offset in [3.0, 3.5, 4.0, 8.0] {
            let date = start.addingTimeInterval(offset)
            for crazy in [false, true] {
                let delta = activity.phase(at: date.addingTimeInterval(duration), crazyModeEnabled: crazy)
                    - activity.phase(at: date, crazyModeEnabled: crazy)
                let rendered = RecorderCaptureOutlineTrace.wrapped(delta) / duration
                let shared = activity.lapsPerSecond(at: date.addingTimeInterval(duration / 2),
                                                    crazyModeEnabled: crazy)
                #expect(abs(rendered - shared) < 0.001)
            }
        }
        #expect(activity.lapsPerSecond(at: start.addingTimeInterval(3), crazyModeEnabled: false) == 2)
        #expect(activity.lapsPerSecond(at: start.addingTimeInterval(3), crazyModeEnabled: true) > 2)
    }

    @Test @MainActor func wandHasOneSpeedOnlyHeartbeatAndNoIdleClock() throws {
        let suite = "WandRate-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: RecorderCaptureOutlinePreference.preferenceKey)
        defaults.set(false, forKey: RecorderOutlineCrazyModePreference.key)
        let clock = PassthroughSubject<Date, Never>()
        var subscriptions = 0
        let ticks = clock.handleEvents(receiveSubscription: { _ in subscriptions += 1 },
                                       receiveCancel: { subscriptions -= 1 }).eraseToAnyPublisher()
        var notes = [Notification]()
        var reduced = false
        let relay = RecorderOutlineSpeedRelay(defaults: defaults, ticks: ticks,
                                             reduceMotion: { reduced }) { notes.append($0) }
        let session = RecordingSession()
        let date = Date().addingTimeInterval(1)
        session.liveRecordingState = .starting
        relay.follow(session)
        session.liveRecordingState = .recording
        session.microphoneOff = true
        relay.follow(session)
        #expect(subscriptions == 0)
        session.microphoneOff = false
        for _ in 0..<10 { relay.follow(session) }
        #expect(subscriptions == 1)
        #expect(RecorderOutlineSpeedRelay.interval == 0.25)
        for i in 0..<4 { clock.send(date.addingTimeInterval(Double(i) * 0.25)) }
        #expect(notes.count == 4)
        for note in notes {
            #expect(note.name.rawValue == "com.ethansk.voiceink.recordingOutlineSpeed.v1")
            #expect(note.object == nil && note.userInfo?.count == 1)
            let rate = try #require(note.userInfo?["lapsPerSecond"] as? NSNumber)
            #expect(rate.doubleValue == RecorderOutlineActivity.idleSpeed / RecorderCaptureOutlineStyle.lapDuration)
        }
        for i in 1...20 {
            session.recordSpeechActivity(String(repeating: "a", count: 32 * i),
                                         at: date.addingTimeInterval(1 + Double(i) * 0.1))
        }
        clock.send(date.addingTimeInterval(3.25))
        let capped = try #require(notes.last?.userInfo?["lapsPerSecond"] as? NSNumber)
        #expect(capped.doubleValue == 2)
        defaults.set(true, forKey: RecorderOutlineCrazyModePreference.key)
        clock.send(date.addingTimeInterval(3.5))
        let fast = try #require(notes.last?.userInfo?["lapsPerSecond"] as? NSNumber)
        #expect(fast.doubleValue > 2)
        defaults.set(false, forKey: RecorderCaptureOutlinePreference.preferenceKey)
        clock.send(date.addingTimeInterval(3.75))
        #expect(notes.count == 6)
        defaults.set(true, forKey: RecorderCaptureOutlinePreference.preferenceKey)
        reduced = true
        clock.send(date.addingTimeInterval(4))
        #expect(notes.count == 6)
        reduced = false
        session.liveRecordingState = .paused
        relay.follow(session)
        #expect(subscriptions == 0)
        session.liveRecordingState = .recording
        relay.follow(session)
        clock.send(date.addingTimeInterval(4))
        #expect(notes.count == 7)
        session.acknowledgeCaptureFinish()
        clock.send(date.addingTimeInterval(4.25))
        #expect(subscriptions == 0 && notes.count == 7)
        let next = RecordingSession()
        relay.follow(next)
        session.phase = .transcribing
        session.liveRecordingState = .transcribing
        clock.send(date.addingTimeInterval(4.5))
        #expect(notes.count == 8 && subscriptions == 1)
        next.phase = .transcribing
        clock.send(date.addingTimeInterval(4.75))
        #expect(subscriptions == 0 && notes.count == 8)
        relay.follow(nil)
        clock.send(date.addingTimeInterval(5))
        #expect(subscriptions == 0 && notes.count == 8)
    }

    @Test @MainActor func wandLevelUsesFreshMeterOnlyWhileCapturing() throws {
        let session = RecordingSession()
        var notes: [Notification] = []
        var available = false
        let relay = WandRecordingLevelRelay(receiverAvailable: { available }, send: { notes.append($0) })
        func tick(_ time: Double, _ db: Float = -33) {
            relay.observe(.init(duration: 0.033, rmsDecibels: db), now: time)
        }
        tick(0)
        relay.follow(session)
        tick(1)
        available = true
        relay.observe(.empty, now: 2)
        tick(3, .nan)
        tick(4, .infinity)
        #expect(notes.isEmpty)
        for i in 0..<300 {
            relay.follow(session)
            tick(5 + Double(i) * 0.033)
        }
        #expect((98...100).contains(notes.count))
        for note in notes {
            #expect(note.name.rawValue == "com.ethansk.voiceink.recordingLevel.v1")
            #expect(note.object == nil && note.userInfo?.count == 1)
            let level = try #require(note.userInfo?["level"] as? NSNumber)
            #expect(level.floatValue == 0.5)
        }
        notes.removeAll()
        tick(20, -90)
        tick(21, 2)
        #expect(notes.compactMap { ($0.userInfo?["level"] as? NSNumber)?.floatValue } == [0, 1])
        session.liveRecordingState = .paused
        tick(22)
        session.liveRecordingState = .starting
        tick(23)
        session.liveRecordingState = .recording
        session.microphoneOff = true
        tick(24)
        session.microphoneOff = false
        session.microphoneTransitionPending = true
        tick(25)
        session.microphoneTransitionPending = false
        session.shouldCancel = true
        tick(26)
        session.shouldCancel = false
        session.acknowledgeCaptureFinish()
        tick(27)
        session.phase = .transcribing
        tick(28)
        relay.follow(nil)
        tick(29)
        #expect(notes.count == 2)
        let next = RecordingSession()
        relay.follow(next)
        tick(30)
        available = false
        tick(31)
        #expect(notes.count == 3)
    }

    @Test func cappedActivityFollowsOrdinarySpeedAndCoastsAfterSustainedInput() {
        let style = RecorderCaptureOutlineStyle.self
        var activity = RecorderOutlineActivity(at: start)
        activity.addText(units: 8, at: start)
        let quietInput = start.addingTimeInterval(0.10)
        #expect(abs(activity.phase(at: quietInput, crazyModeEnabled: false) - activity.phase(at: quietInput)) < 1e-10)

        for index in 1...600 {
            let date = start.addingTimeInterval(Double(index) / 10)
            let phaseBefore = activity.phase(at: date, crazyModeEnabled: false)
            activity.addText(units: 4, at: date)
            #expect(abs(phaseBefore - activity.phase(at: date, crazyModeEnabled: false)) < 1e-12)
        }
        let last = start.addingTimeInterval(60)
        // At the new ceiling the rainbow covers a quarter lap in 125 ms.
        let quarterLap = RecorderCaptureOutlineTrace.wrapped(
            activity.phase(at: last.addingTimeInterval(0.125), crazyModeEnabled: false)
                - activity.phase(at: last, crazyModeEnabled: false))
        #expect(abs(quarterLap - 0.25) < 1e-8)
        let interval = 0.001
        for offset in stride(from: 0.0, through: 15, by: 0.01) {
            let date = last.addingTimeInterval(offset)
            let delta = RecorderCaptureOutlineTrace.wrapped(
                activity.phase(at: date.addingTimeInterval(interval), crazyModeEnabled: false)
                    - activity.phase(at: date, crazyModeEnabled: false)
            )
            let renderedSpeed = delta * style.lapDuration / interval
            // Travel gives the average over this interval. Sample the middle so
            // braking during that millisecond does not look like a speed error.
            let midpoint = date.addingTimeInterval(interval / 2)
            let expectedSpeed = min(style.maximumCappedSpeed, activity.speed(at: midpoint))
            #expect(renderedSpeed <= style.maximumCappedSpeed + 1e-7)
            #expect(abs(renderedSpeed - expectedSpeed) < 0.01)
        }
        #expect(activity.speed(at: last) > style.maximumCappedSpeed)
    }

    @Test func idleIsSlowAndSustainedFasterInputBuildsMoreSpeedWithoutACap() {
        var fast = RecorderOutlineActivity(at: start)
        var slow = fast
        #expect(fast.speed(at: start) == RecorderOutlineActivity.idleSpeed)
        for index in 0..<1_000 {
            fast.addText(units: 1, at: start.addingTimeInterval(Double(index) / 10))
            slow.addText(units: 1, at: start.addingTimeInterval(Double(index) * 2))
        }
        // The fixed input trace reached about791x before565. The requested
        // gentler build-up puts it near593x; the upper bound rejects the old gain
        // while the lower bound still protects an uncapped long chain. — GPT-6.1 Sol
        let fastSpeed = fast.speed(at: start.addingTimeInterval(99.9))
        #expect(fastSpeed > 585 && fastSpeed < 610)
        #expect(slow.speed(at: start.addingTimeInterval(1_998)) < 1)
    }

    @Test func aPauseEasesToIdleAndTheNextBurstStartsWithoutAPhaseJump() {
        var activity = RecorderOutlineActivity(at: start)
        activity.addText(units: 20, at: start)
        #expect(activity.speed(at: start) == RecorderOutlineActivity.idleSpeed)
        let charged = activity.speed(at: start.addingTimeInterval(0.2))
        #expect(activity.speed(at: start.addingTimeInterval(0.1)) < charged)
        #expect(activity.speed(at: start.addingTimeInterval(0.5)) < charged)
        #expect(activity.speed(at: start.addingTimeInterval(2)) < charged)
        #expect(abs(activity.speed(at: start.addingTimeInterval(20)) - RecorderOutlineActivity.idleSpeed) < 0.000_001)
        let next = start.addingTimeInterval(2)
        let phase = activity.phase(at: next)
        activity.addText(units: 3, at: next)
        #expect(activity.phase(at: next) == phase)
        #expect(activity.phase(at: next.addingTimeInterval(86_400)).isFinite)
    }

    @Test func shortGapsCoastAndResumedTypingKeepsItsSpeedPhaseAndCharge() {
        var activity = RecorderOutlineActivity(at: start)
        for index in 0..<20 {
            activity.addText(units: 4, at: start.addingTimeInterval(Double(index) / 10))
        }
        let lastKey = start.addingTimeInterval(1.9)
        let brake = lastKey.addingTimeInterval(0.2)
        #expect(activity.speed(at: brake) > activity.speed(at: lastKey.addingTimeInterval(0.1)))
        let initial = activity.speed(at: brake) - RecorderOutlineActivity.idleSpeed
        let quiet = lastKey.addingTimeInterval(0.5)
        let remaining = activity.speed(at: quiet) - RecorderOutlineActivity.idleSpeed
        #expect(remaining > initial * 0.50 && remaining < initial * 0.57)
        #expect(activity.speed(at: quiet) > RecorderOutlineActivity.idleSpeed)
        let speed = activity.speed(at: quiet)
        let phase = activity.phase(at: quiet)
        activity.addText(units: 1, at: quiet)
        #expect(activity.speed(at: quiet) == speed)
        #expect(activity.phase(at: quiet) == phase)
        #expect(activity.speed(at: quiet.addingTimeInterval(0.1)) > speed)
        var fresh = RecorderOutlineActivity(at: quiet)
        fresh.addText(units: 1, at: quiet)
        #expect(activity.speed(at: quiet.addingTimeInterval(0.1))
            > fresh.speed(at: quiet.addingTimeInterval(0.1)))
    }

    @Test func slowerContinuousTypingStillBuildsAnUncappedChainWhileItCoastsBetweenKeys() {
        var activity = RecorderOutlineActivity(at: start)
        for index in 0..<1_000 {
            activity.addText(units: 1, at: start.addingTimeInterval(Double(index) / 3))
        }
        // Three characters per second is a continuous chain under the existing
        // 800 ms allowance, even though 200 ms visual braking starts between its keys.
        // A shared 200 ms charge deadline would plateau below 1x here.
        // Found and fixed by GPT-6.1 Sol.
        #expect(activity.speed(at: start.addingTimeInterval(999.0 / 3)) > 250)
    }

    @Test func brakingBeginsQuicklyAndNearlyMatchesBuildUpWithoutPhaseJumps() {
        var activity = RecorderOutlineActivity(at: start)
        activity.addText(units: 32, at: start)
        let brake = start.addingTimeInterval(0.2)
        let before = activity.speed(at: brake.addingTimeInterval(-0.000_001))
        let at = activity.speed(at: brake)
        let after = activity.speed(at: brake.addingTimeInterval(0.000_001))
        #expect(abs(at - before) < 0.0001 && abs(after - at) < 0.0001)
        #expect(activity.speed(at: brake.addingTimeInterval(0.01)) < at)
        let momentum = at - RecorderOutlineActivity.idleSpeed
        let firstRise = activity.speed(at: start.addingTimeInterval(0.1)) - RecorderOutlineActivity.idleSpeed
        let riseRetention = (momentum - firstRise) / firstRise
        let fallRetention = (activity.speed(at: brake.addingTimeInterval(0.1))
            - RecorderOutlineActivity.idleSpeed) / momentum
        // Compare the actual visible easing rates; don't merely repeat the two
        // implementation constants. Ethan wants them nearly matched. — GPT-6.1 Sol
        let relativeBrakingRate = log(fallRetention) / log(riseRetention)
        #expect(relativeBrakingRate > 1 && relativeBrakingRate < 1.1)
        let halfSecond = activity.speed(at: brake.addingTimeInterval(0.5)) - RecorderOutlineActivity.idleSpeed
        #expect(halfSecond / momentum > 0.33 && halfSecond / momentum < 0.37)
        let oneSecond = activity.speed(at: brake.addingTimeInterval(1)) - RecorderOutlineActivity.idleSpeed
        #expect(oneSecond > momentum * 0.10 && oneSecond < momentum * 0.15)
        let twoSeconds = activity.speed(at: brake.addingTimeInterval(2)) - RecorderOutlineActivity.idleSpeed
        #expect(twoSeconds > momentum * 0.014 && twoSeconds < momentum * 0.016)
        let phaseBefore = activity.phase(at: brake.addingTimeInterval(-0.000_001))
        let phaseAfter = activity.phase(at: brake.addingTimeInterval(0.000_001))
        #expect(abs(RecorderCaptureOutlineTrace.wrapped(phaseAfter - phaseBefore)) < 0.0001)
    }

    @Test func resumingALongChargedCoastNeverMakesNewTypingSlowItDown() {
        var activity = RecorderOutlineActivity(at: start)
        for index in 0..<2_000 {
            activity.addText(units: 1, at: start.addingTimeInterval(Double(index) / 10))
        }
        let resume = start.addingTimeInterval(199.9 + 3)
        let speed = activity.speed(at: resume)
        let phase = activity.phase(at: resume)
        #expect(speed > RecorderOutlineActivity.idleSpeed)
        activity.addText(units: 1, at: resume)
        #expect(activity.speed(at: resume) == speed)
        #expect(activity.phase(at: resume) == phase)
        #expect(activity.speed(at: resume.addingTimeInterval(0.1)) > speed)
    }

    @Test func phaseDerivativeMatchesSpeedThroughTheDecayAndFramesDoNotMutateIt() {
        var activity = RecorderOutlineActivity(at: start)
        activity.addText(units: 24, at: start)
        let copy = activity
        for elapsed in [0.1, 0.7, 0.9, 1.5, 4, 20] {
            let date = start.addingTimeInterval(elapsed)
            let delta = RecorderCaptureOutlineTrace.wrapped(
                activity.phase(at: date.addingTimeInterval(0.0001)) - activity.phase(at: date))
            #expect(abs(delta * RecorderCaptureOutlineStyle.lapDuration / 0.0001 - activity.speed(at: date)) < 0.001)
        }
        #expect(activity == copy)
    }

    @Test func aLargePasteIsOneBoundedBurstButSuccessiveBurstsKeepAdding() {
        var paste = RecorderOutlineActivity(at: start)
        var burst = paste
        paste.addText(units: 1_000_000, at: start)
        burst.addText(units: 32, at: start)
        #expect(paste == burst)
        let before = paste.speed(at: start.addingTimeInterval(0.5))
        paste.addText(units: 32, at: start)
        #expect(paste.speed(at: start) == RecorderOutlineActivity.idleSpeed)
        #expect(paste.speed(at: start.addingTimeInterval(0.5)) > before)
        let original = paste
        paste.addText(units: 0, at: start)
        #expect(paste == original)
    }

    @Test @MainActor func typingAndRecognisedSpeechShareMomentumWhileDuplicatesAndRevisionsDoNotCharge() throws {
        let typed = RecordingSession()
        typed.microphoneOff = true
        let voice = RecordingSession()
        let date = Date().addingTimeInterval(1)
        let probe = date.addingTimeInterval(0.5)
        typed.updateTypedInput("hello", at: date)
        voice.recordSpeechActivity("hello", at: date)
        voice.partialTranscript = "hello"
        let provider: any RecorderStateProvider = voice
        #expect(try #require(typed.outlineActivity).speed(at: probe) > RecorderOutlineActivity.idleSpeed)
        #expect(try #require(typed.outlineActivity).speed(at: probe)
            == #require(provider.outlineActivity).speed(at: probe))
        let previous = voice.outlineActivity
        voice.recordSpeechActivity("hello", at: date)
        voice.recordSpeechActivity("hi", at: date)
        voice.partialTranscript = "hi"
        voice.recordSpeechActivity("hello", at: date)
        #expect(voice.outlineActivity == previous)
        voice.partialTranscript = "hello"
        voice.recordSpeechActivity("hello there", at: date)
        typed.updateTypedInput("hello there", at: date)
        #expect(try #require(typed.outlineActivity).speed(at: probe)
            == #require(voice.outlineActivity).speed(at: probe))
        voice.flushSpeechTiming()
    }

    @Test @MainActor func recognisedSpeechAndTypingCoastAndResumeThroughTheSameMotion() throws {
        let typed = RecordingSession()
        typed.microphoneOff = true
        let voice = RecordingSession()
        defer { voice.flushSpeechTiming() }
        let start = Date().addingTimeInterval(1)
        var text = ""
        for index in 0..<20 {
            text += "word "
            let date = start.addingTimeInterval(Double(index) / 10)
            typed.updateTypedInput(text, at: date)
            voice.recordSpeechActivity(text, at: date)
            voice.partialTranscript = text
        }
        let last = start.addingTimeInterval(1.9)
        let typedActivity = try #require(typed.outlineActivity)
        let speechActivity = try #require(voice.outlineActivity)
        let peak = speechActivity.speed(at: last.addingTimeInterval(0.2))
        for quiet in [0.0, 0.1, 0.2, 0.3, 0.5, 1.0, 2.0, 20.0] {
            let date = last.addingTimeInterval(quiet)
            #expect(typedActivity.speed(at: date) == speechActivity.speed(at: date))
            #expect(abs(RecorderCaptureOutlineTrace.wrapped(
                typedActivity.phase(at: date) - speechActivity.phase(at: date))) < 1e-6)
        }
        let resume = last.addingTimeInterval(0.5)
        let before = speechActivity.speed(at: resume)
        #expect(before > RecorderOutlineActivity.idleSpeed && before < peak)
        text += "resumed"
        typed.updateTypedInput(text, at: resume)
        voice.recordSpeechActivity(text, at: resume)
        voice.partialTranscript = text
        let resumedTyping = try #require(typed.outlineActivity)
        let resumedSpeech = try #require(voice.outlineActivity)
        #expect(resumedSpeech.speed(at: resume) == before)
        #expect(resumedSpeech.speed(at: resume.addingTimeInterval(0.1)) > before)
        #expect(resumedTyping.speed(at: resume.addingTimeInterval(0.1))
            == resumedSpeech.speed(at: resume.addingTimeInterval(0.1)))
    }

    @Test func textBurstsEaseInWithoutResettingColourOrVisibleSpeed() {
        var activity = RecorderOutlineActivity(at: start)
        activity.addText(units: 32, at: start)
        #expect(activity.speed(at: start) == RecorderOutlineActivity.idleSpeed)
        #expect(activity.speed(at: start.addingTimeInterval(0.05))
            < activity.speed(at: start.addingTimeInterval(0.2)))
        let next = start.addingTimeInterval(0.2)
        let speed = activity.speed(at: next)
        let phase = activity.phase(at: next)
        activity.addText(units: 32, at: next)
        #expect(activity.phase(at: next) == phase)
        #expect(activity.speed(at: next) == speed)
        #expect(activity.speed(at: next.addingTimeInterval(0.2)) > speed)
        #expect(abs(activity.speed(at: next.addingTimeInterval(0.8001))
            - activity.speed(at: next.addingTimeInterval(0.7999))) < 0.002)
    }

    @Test func enteringLoadingKeepsAccumulatedInputSpeedInsteadOfResettingIt() {
        var activity = RecorderOutlineActivity(at: start)
        for index in 0..<30 {
            activity.addText(units: 10, at: start.addingTimeInterval(Double(index) / 10))
        }
        let boundary = start.addingTimeInterval(3)
        let speed = activity.speed(at: boundary)
        #expect(speed > RecorderCaptureOutlineStyle.initialProcessingSpeed)
        let interval = 0.0001
        let initial = RecorderCaptureOutlineStyle.flowPhase(at: boundary, isProcessing: true,
            processingStartedAt: boundary, activity: activity)
        let next = RecorderCaptureOutlineStyle.flowPhase(at: boundary.addingTimeInterval(interval),
            isProcessing: true, processingStartedAt: boundary, activity: activity)
        let rate = -RecorderCaptureOutlineTrace.wrapped(next - initial)
            * RecorderCaptureOutlineStyle.lapDuration / interval
        #expect(abs(rate - speed) < 0.002)
    }

    @Test @MainActor func internalClearsSilenceAndBlockedEditsDoNotChargeOrChangeDelivery() throws {
        let session = RecordingSession()
        let date = Date().addingTimeInterval(1)
        let initial = session.outlineActivity
        session.recordSpeechActivity(" \n", at: date)
        session.partialTranscript = ""
        #expect(session.outlineActivity == initial)
        session.updateTypedInput("hello", at: date)
        let charged = session.outlineActivity
        session.updateTypedInput("hello", at: date)
        session.endTypingRun()
        #expect(session.outlineActivity == charged)
        session.phase = .transcribing
        session.updateTypedInput("blocked", at: date)
        session.recordSpeechActivity("blocked", at: date)
        #expect(session.outlineActivity == charged)
        #expect(session.completionDisposition == .normalDelivery)
        #expect(session.autoSendDisposition == .configured)
        #expect(session.outlineProcessingStartedAt == nil)
    }

    @Test @MainActor func tailKeepsTheLivePhaseAndLoadingReversesFromItsExactColour() throws {
        let session = RecordingSession()
        let date = Date().addingTimeInterval(1)
        session.updateTypedInput("chain", at: date)
        let activity = try #require(session.outlineActivity)
        session.acknowledgeCaptureFinish()
        #expect(session.outlineActivity == activity && session.outlineProcessingStartedAt == nil)
        #expect(session.recordingState == .recording && !session.microphoneOff)
        let style = RecorderCaptureOutlineStyle.self
        #expect(style.flowPhase(at: date, activity: activity)
            == style.flowPhase(at: date, isProcessing: true, processingStartedAt: date, activity: activity))
        let later = date.addingTimeInterval(0.1)
        #expect(RecorderCaptureOutlineTrace.wrapped(style.flowPhase(at: later, isProcessing: true,
            processingStartedAt: date, activity: activity) - activity.phase(at: date)) < 0)
        session.liveRecordingState = .paused
        #expect(try #require(session.outlineActivity).speed(at: Date()) == RecorderOutlineActivity.idleSpeed)
        #expect(!session.showsRecordingActivityOutline)
    }
}
