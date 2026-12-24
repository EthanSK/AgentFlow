/// Ethan's "charging up a chained together attack": typing and newly recognised
/// speech feed the same visual momentum. This is a session-owned value, never an
/// audio detector or a ticking publisher. Mirrored outlines evaluate its integrated
/// travel on their existing clock. Pauses let charge ease away without a timer.
/// — GPT-6.1 Sol
import Foundation

struct RecorderOutlineActivity: Equatable {
    private var anchor: Date
    private var anchorPhase: Double
    private var cappedAnchorPhase: Double
    private var anchorSpeed: Double
    private var charge = 0.0

    init(at date: Date = Date()) {
        anchor = date
        anchorSpeed = Self.idleSpeed
        anchorPhase = (date.timeIntervalSinceReferenceDate * Self.idleSpeed
            / RecorderCaptureOutlineStyle.lapDuration).truncatingRemainder(dividingBy: 1)
        cappedAnchorPhase = anchorPhase
    }

    mutating func addText(units: Int, at date: Date) {
        guard units > 0 else { return }
        // Late timestamps never rewind the shared phase or resurrect older charge.
        let date = max(anchor, date)
        let current = motion(at: date)
        cappedAnchorPhase = phase(at: date, crazyModeEnabled: false)
        anchorPhase = (anchorPhase + current.travel / RecorderCaptureOutlineStyle.lapDuration)
            .truncatingRemainder(dividingBy: 1)
        anchorSpeed = current.speed
        charge = remainingCharge(at: date) + Double(min(units, Self.maximumBurst))
        anchor = date
    }

    func speed(at date: Date) -> Double {
        motion(at: date).speed
    }

    func lapsPerSecond(at date: Date, crazyModeEnabled: Bool) -> Double {
        let speed = speed(at: date)
        let visible = crazyModeEnabled ? speed : min(speed, RecorderCaptureOutlineStyle.maximumCappedSpeed)
        return visible / RecorderCaptureOutlineStyle.lapDuration
    }

    func phase(at date: Date, crazyModeEnabled: Bool = true) -> Double {
        let phase = crazyModeEnabled ? anchorPhase : cappedAnchorPhase
        let travel = motion(at: date, limitsSpeed: !crazyModeEnabled).travel
        return (phase + travel / RecorderCaptureOutlineStyle.lapDuration)
            .truncatingRemainder(dividingBy: 1)
    }

    // Ethan reported occasional fast starts followed by a sudden slowdown, then
    // requested only a small, gentler build-up. Text changes the target speed;
    // the visible speed eases toward it and never jumps at an input event. This
    // exact integral keeps the existing clock, including between mirrored frames.
    // Found and fixed by GPT-6.1 Sol. — GPT-6.1 Sol
    private func motion(at date: Date, limitsSpeed: Bool = false) -> (speed: Double, travel: Double) {
        let elapsed = max(0, date.timeIntervalSince(anchor))
        let held = min(elapsed, Self.brakingDelay)
        let linear = Self.linearGain * charge
        let quadratic = Self.quadraticGain * charge * charge
        let target = Self.idleSpeed + linear + quadratic
        let difference = anchorSpeed - target
        let response = -expm1(-Self.responseRate * held)
        let speed = anchorSpeed - difference * response
        let heldTravel = target * held + difference * response / Self.responseRate
        let travel = limitsSpeed
            ? Self.cappedTravel(from: anchorSpeed, to: speed, toward: target,
                                rate: Self.responseRate, duration: held, uncappedTravel: heldTravel)
            : heldTravel
        guard elapsed > held else { return (speed, travel) }

        // Ethan wants a short typing debounce, then coasting rather than a stop.
        // Brake the actual visible speed directly: a decaying target could still
        // accelerate after the last key. Retain separate charge for a resumed
        // chain, and integrate travel so braking never jumps the rainbow's colour.
        // This is visual motion only, not a keyboard/capture wait. — GPT-6.1 Sol
        let quiet = elapsed - held
        let momentum = speed - Self.idleSpeed
        let coastSpeed = Self.idleSpeed + momentum * exp(-Self.brakingRate * quiet)
        let decayingTravel = momentum * Self.decayIntegral(Self.brakingRate, quiet)
        if !limitsSpeed {
            // Keep the original uncapped addition order. — GPT-6.2 Sol
            return (coastSpeed, travel + Self.idleSpeed * quiet + decayingTravel)
        }
        return (coastSpeed, travel + Self.cappedTravel(
            from: speed, to: coastSpeed, toward: Self.idleSpeed,
            rate: Self.brakingRate, duration: quiet, uncappedTravel: Self.idleSpeed * quiet + decayingTravel
        ))
    }

    /// Integrate the final speed ceiling across an exponential rise or coast.
    /// Splitting at the crossing keeps colour moving continuously. — GPT-6.2 Sol
    private static func cappedTravel(
        from startSpeed: Double, to endSpeed: Double, toward targetSpeed: Double,
        rate: Double, duration: TimeInterval, uncappedTravel: Double
    ) -> Double {
        let limit = RecorderCaptureOutlineStyle.maximumCappedSpeed
        if max(startSpeed, endSpeed) <= limit { return uncappedTravel }
        if min(startSpeed, endSpeed) >= limit { return limit * duration }
        let crossing = min(duration, max(0, -log((limit - targetSpeed) / (startSpeed - targetSpeed)) / rate))
        let travelBeforeCrossing = targetSpeed * crossing
            + (startSpeed - targetSpeed) * decayIntegral(rate, crossing)
        if startSpeed < limit {
            return travelBeforeCrossing + limit * (duration - crossing)
        }
        return limit * crossing + uncappedTravel - travelBeforeCrossing
    }

    private static func decayIntegral(_ rate: Double, _ seconds: Double) -> Double {
        -expm1(-rate * seconds) / rate
    }

    private func remainingCharge(at date: Date) -> Double {
        let elapsed = max(0, date.timeIntervalSince(anchor) - Self.chargeRetentionInterval)
        return charge * exp(-Self.decayRate * elapsed)
    }

    static let idleSpeed = 0.35
    // Ethan wants speed to build more gently for both typing and speech. Reduce
    // both gains by 25% from564, preserving the same uncapped shared charge curve.
    // Keep the preferred braking below independent of this build-up adjustment.
    // This changes visual momentum only; input/capture timing is untouched. — GPT-6.1 Sol
    private static let linearGain = 0.0255
    private static let quadraticGain = 0.00057375
    // Ethan preferred the faster pre-562 coast after trying the longer tail.
    // Restore that same easing for both typing and recognised speech: braking
    // stays only 5% faster than build-up, with one shared motion implementation.
    // Keep the prior 800 ms chaining allowance independent of that visual trigger:
    // slower continuous typing must not lose charge merely because braking starts.
    // Found and fixed by GPT-6.1 Sol.
    // Stored charge then fades more slowly, leaving a chance to resume the chain.
    // No timer, input wait or extra publisher is involved. — GPT-6.1 Sol
    private static let responseRate = 2.0
    private static let brakingRate = responseRate * 1.05
    private static let brakingDelay = 0.2
    private static let chargeRetentionInterval = 0.8
    // Charge drives a quadratic speed target. Retain the existing half-rate relation
    // explicitly, so a longer coast cannot leave resumed input chasing a target
    // below its visible momentum. Found and fixed by GPT-6.1 Sol.
    private static let decayRate = brakingRate / 2
    // One paste/model catch-up is a burst, not thousands of physical keystrokes.
    // Continuous input can still accumulate unlimited charge and speed. — GPT-6.1 Sol
    private static let maximumBurst = 32
}
