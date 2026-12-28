// Ethan’s “it's always different because I like looking at it”, without a sky that
// jumps, a cloud that teleports or a wave that repeats. Dates are invented and no
// window is opened. — Claude Opus 5.6
import AppKit
import Testing
@testable import VoiceInkPlusPlus

@MainActor @Suite(.serialized)
struct SurfDayTests {
    /// A chosen height of the sun on a chosen day, in the evening unless asked.
    private func light(_ elevation: Double, day: Int = 20_448, moment: Double = 1_766_760_000,
                       morning: Bool = false) -> SurfDaylight {
        SurfDaylight.cycle(angle: morning ? -1.3 : 1.3, halfDay: .pi / 2, elevation: elevation, day: day,
                           date: Date(timeIntervalSince1970: moment))
    }

    private func numbers(_ tones: [SurfTone]) -> [CGFloat] { tones.flatMap { [$0.r, $0.g, $0.b] } }

    private func colours(_ light: SurfDaylight) -> [CGFloat] {
        let hour = SurfHour.at(light)
        return numbers(hour.dark + hour.light + hour.sea + hour.land + hour.lamp) + [hour.rise]
    }

    private func step(_ a: [CGFloat], _ b: [CGFloat]) -> CGFloat { zip(a, b).map { abs($0 - $1) }.max() ?? 0 }

    private func find(_ name: String, in layer: CALayer) -> CALayer? {
        if layer.name == "surf." + name { return layer }
        for child in layer.sublayers ?? [] {
            if let found = find(name, in: child) { return found }
        }
        return nil
    }

    private func hasMotion(_ layer: CALayer) -> Bool {
        !(layer.animationKeys() ?? []).isEmpty || (layer.sublayers ?? []).contains { hasMotion($0) }
    }

    private func elements(_ path: CGPath) -> [CGPathElementType] {
        var result: [CGPathElementType] = []
        path.applyWithBlock { result.append($0.pointee.type) }
        return result
    }

    // MARK: Skies

    @Test func everyDayHasItsOwnSunsetAndSunrise() {
        for morning in [false, true] {
            let days = (20_440...20_806).map { colours(light(0.8, day: $0, morning: morning)) }
            for (today, tomorrow) in zip(days, days.dropFirst()) { #expect(step(today, tomorrow) > 0.03) }
            // Opening the window again must not deal a second sunset.
            #expect(days[7] == colours(light(0.8, day: 20_447, morning: morning)))
        }
        // The title sits on the zenith, so that stays put whatever the evening does.
        let zeniths = (20_440..<20_470).map { numbers([SurfHour.at(light(0.8, day: $0)).dark[0]]) }
        #expect(zeniths.allSatisfy { $0 == zeniths[0] })
    }

    @Test func noonAndDeepNightAreTheSameEveryDay() {
        for elevation in [40.0, 14, -13, -30] {
            #expect(colours(light(elevation, day: 100)) == colours(light(elevation, day: 101)))
        }
    }

    @Test func aSunsetPassesThroughManyColoursWithoutAStep() {
        for day in 20_440..<20_446 {
            let evening = stride(from: 12.0, through: -14, by: -0.25).map { colours(light($0, day: day)) }
            for (now, next) in zip(evening, evening.dropFirst()) {
                #expect(step(now, next) < 0.09)
                #expect(now != next)
            }
            #expect(step(evening[0], evening[evening.count / 2]) > 0.2)
        }
    }

    @Test func skiesNeverJumpAtMidnightOrWhenTheNextDayTakesOver() throws {
        let start = try #require(ISO8601DateFormatter().date(from: "2026-06-20T00:00:00Z"))
        // A dark night, a night that never gets dark, and the far side of the date line.
        for city in ["Europe/London", "Arctic/Longyearbyen", "Pacific/Auckland"] {
            let zone = try #require(TimeZone(identifier: city))
            var last = SurfDaylight.at(start, in: zone)
            var shown = colours(last)
            var days = Set([last.day])
            // At the pace of the scene's own updates.
            for minute in 1...(2 * 1440) {
                let next = SurfDaylight.at(start.addingTimeInterval(Double(minute) * 60), in: zone)
                let fresh = colours(next)
                #expect(step(shown, fresh) < 0.07, "\(city) at \(minute)")
                #expect(next.day == last.day || next.day == last.day + 1)
                days.insert(next.day)
                last = next
                shown = fresh
            }
            #expect(days.count == 3)
        }
    }

    @Test func aLayoutPassKeepsTheSunMovingUntilTheWindowReallyChangesShape() throws {
        let renderer = AstraSurf()
        let sun = try #require(find("sun", in: renderer.root))
        let glide = CABasicAnimation(keyPath: "position")
        glide.fromValue = NSValue(point: .zero)
        glide.toValue = NSValue(point: sun.position)
        glide.duration = 63
        sun.add(glide, forKey: "position")
        renderer.layout(extraSky: 0)
        #expect(sun.animation(forKey: "position")?.duration == glide.duration)
        renderer.layout(extraSky: 250)
        #expect(sun.animation(forKey: "position") == nil)
    }

    // MARK: Clouds

    @Test func cloudsChangeOnlyOutOfSight() {
        var kinds = Set<String>(), gaps = 0, count = 0
        for lane in SurfCloudLane.all {
            let first = lane.pass(at: 1_766_760_000)
            var widths: [CGFloat] = []
            for pass in first..<(first + 40) {
                let enter = lane.start(pass), leave = enter + lane.crossing
                #expect(lane.x(at: enter, in: pass) == lane.entrance)
                #expect(abs(lane.x(at: leave, in: pass) - lane.exit) < 0.001)
                // One of the scene's minute updates always finds the next cloud
                // before it enters, and none can take away the one crossing.
                #expect(lane.pass(at: enter - 62) == pass)
                #expect(lane.pass(at: leave - 1) == pass)
                count += 1
                guard let cloud = lane.cloud(pass) else { gaps += 1; continue }
                #expect(lane.entrance - 0.62 * cloud.width > 950 && lane.exit + 0.62 * cloud.width < 0)
                kinds.insert("\(cloud.kind)")
                widths.append(cloud.width)
            }
            #expect(Set(widths).count == widths.count)
        }
        #expect(kinds.count == 4)
        #expect(gaps > 0 && gaps < count / 2)
    }

    @Test func aStillSceneHoldsItsCloudsUntilItComesBackIntoView() throws {
        let renderer = AstraSurf()
        let moment = 1_766_760_000.0
        renderer.setLighting(light(25, moment: moment), animated: false)
        let sky = try #require(find("clouds", in: renderer.root))
        let layers = Array((sky.sublayers ?? []).reversed())
        #expect(layers.count == SurfCloudLane.all.count)
        func places() -> [CGFloat] { layers.map { $0.position.x } }
        let composed = places()
        for minute in 1...5 {
            renderer.setLighting(light(25, moment: moment + 60 * Double(minute)), animated: false)
            #expect(places() == composed)
        }
        // Back after an hour: the clouds have been drifting all along.
        let later = moment + 3900
        renderer.setLighting(light(20, moment: later), animated: false)
        for (place, lane) in zip(places(), SurfCloudLane.all) {
            #expect(abs(place - lane.x(at: later, in: lane.pass(at: later))) < 0.001)
        }
        #expect(places() != composed)
        #expect(!hasMotion(renderer.root))
    }

    @Test func minuteUpdatesNeverRestartACloudOnItsWayAcross() throws {
        let renderer = AstraSurf()
        let moment = 1_766_760_000.0
        renderer.setLighting(light(25, moment: moment), animated: false)
        renderer.start()
        defer { renderer.stop() }
        let sky = try #require(find("clouds", in: renderer.root))
        let lanes = zip((sky.sublayers ?? []).reversed(), SurfCloudLane.all).filter { _, lane in
            lane.pass(at: moment) == lane.pass(at: moment + 70) && lane.cloud(lane.pass(at: moment)) != nil
        }
        #expect(!lanes.isEmpty)
        for (layer, lane) in lanes {
            #expect(layer.animation(forKey: SurfClouds.key)?.duration == lane.crossing)
            // Anything that restarts the crossing replaces this marked one.
            let marked = CABasicAnimation(keyPath: "position.x")
            marked.duration = 777_777
            layer.add(marked, forKey: SurfClouds.key)
        }
        renderer.setLighting(light(24.8, moment: moment + 60), animated: true)
        renderer.setDark(true)
        renderer.layout(extraSky: 300)
        for (layer, _) in lanes { #expect(layer.animation(forKey: SurfClouds.key)?.duration == 777_777) }
    }

    // MARK: Birds and boats

    @Test func everyFlockComesFromOutOfSightAndLeaves() throws {
        var sizes = Set<Int>()
        for slot in 0..<80 {
            let visit = try #require(SurfVisits.flocks.visit(slot))
            #expect(visit.start >= Double(slot) * SurfVisits.flocks.period)
            #expect(visit.end < Double(slot + 1) * SurfVisits.flocks.period)
            var dice = visit.dice
            let flock = SurfFlock(&dice)
            sizes.insert(flock.birds.count)
            for bird in flock.birds {
                for end: CGFloat in [0, 1] {
                    let x = flock.place(bird, end).x
                    #expect(x < -bird.size || x > 950 + bird.size)
                }
                // Clear of the title above and the sea below, all the way over.
                let heights = (0...60).map { flock.place(bird, CGFloat($0) / 60).y }
                #expect(heights.allSatisfy { $0 > 90 && $0 < 566 })
            }
        }
        #expect(sizes.count > 5)
    }

    @Test func boatsAreOccasionalAndNeverAppearOnOpenWater() {
        var boats: [SurfBoat] = []
        for slot in 0..<400 {
            guard let visit = SurfVisits.boats.visit(slot) else { continue }
            #expect(visit.end < Double(slot + 1) * SurfVisits.boats.period)
            var dice = visit.dice
            let boat = SurfBoat(&dice)
            // Both ends are behind the breaking waves.
            #expect(min(boat.x(0), boat.x(1)) < 80 && max(boat.x(0), boat.x(1)) > 890)
            #expect((578...590).contains(boat.y) && boat.scale < 1.1)
            boats.append(boat)
        }
        #expect((220...340).contains(boats.count))
        #expect(Set(boats.map { "\($0.rig) \($0.eastward)" }).count == 6)
    }

    @Test func aBoatIsOutAtItsHourLitAtNightAndHomeInAStorm() throws {
        let slots = 1_280_000..<1_280_050
        let visit = try #require(slots.lazy.compactMap { SurfVisits.boats.visit($0) }.first)
        var dice = visit.dice
        let boat = SurfBoat(&dice)
        let renderer = AstraSurf()
        let middle = visit.start + visit.stay / 2
        renderer.setLighting(light(30, moment: middle), animated: false)
        let vessel = try #require(find("boat", in: renderer.root))
        #expect(abs(vessel.position.x - boat.x(0.5)) < 0.01 && vessel.position.y == boat.y)
        #expect(find("boat.lamp", in: vessel)?.opacity == 0)

        renderer.setLighting(light(-20, moment: middle + 1), animated: false)
        #expect(find("boat.lamp", in: renderer.root)?.opacity == 1)
        #expect(find("gulls", in: renderer.root)?.opacity == 0)
        renderer.setWeather(SurfWeather(kind: .storm, cloudCover: 1, intensity: 1, wind: 1), animated: false)
        #expect(find("boats", in: renderer.root)?.opacity == 0)
        renderer.setWeather(nil, animated: false)
        #expect(find("boats", in: renderer.root)?.opacity == 1)

        // In motion it sails the same passage. The next boat may be waiting too.
        renderer.start()
        func courses(_ layer: CALayer) -> [Double] {
            let own = layer.animation(forKey: "course").map { [$0.duration] } ?? []
            return own + (layer.sublayers ?? []).flatMap(courses)
        }
        let harbour = try #require(find("boats", in: renderer.root))
        #expect(courses(harbour).contains(visit.stay))
        renderer.stop()
        #expect(!hasMotion(renderer.root))
        renderer.setLighting(light(-20, moment: visit.end + 400), animated: false)
        let next = SurfVisits.boats.visit(SurfVisits.boats.slot(at: visit.end + 400))
        let out = next.map { ($0.start...$0.end).contains(visit.end + 400) } ?? false
        #expect((find("boat", in: renderer.root) != nil) == out)
    }

    // MARK: Water

    @Test func swellsLoopSmoothlyWithoutMatchingScallops() {
        func shapes(_ frame: SurfSwell.Frame) -> [[CGPathElementType]] {
            let light = frame.glow + [frame.crest].compactMap { $0 }
            return ([frame.face] + light).map { elements($0) }
        }
        #expect(SurfSwell.phases.first == SurfSwell.phases.last)
        for swell in SurfSwell.all {
            let first = swell.paths(0, base: 800)
            for frame in stride(from: 9, to: SurfSwell.frames, by: 9) {
                let next = swell.paths(SurfSwell.phases[frame], base: 800)
                #expect(shapes(next) == shapes(first))
                #expect(next.face != first.face)
            }
            for x: CGFloat in [40, 333, 871] { #expect(abs(swell.level(x, 0) - swell.level(x, 1)) < 0.0001) }

            // Even the classic rolling rows vary their crest height and spacing.
            var crests: [CGFloat] = [], heights: [CGFloat] = []
            for i in 1..<3000 {
                let x = CGFloat(i) * 2
                let here = swell.level(x, 0)
                guard here > swell.level(x - 2, 0), here >= swell.level(x + 2, 0) else { continue }
                crests.append(x)
                heights.append(here)
            }
            let spacing = zip(crests, crests.dropFirst()).map { $1 - $0 }
            #expect((spacing.max() ?? 0) > 1.4 * (spacing.min() ?? .infinity))
            #expect((heights.max() ?? 0) - (heights.min() ?? 0) > 0.3)
        }
        #expect(Set(SurfSwell.all.map(\.period)).count == SurfSwell.all.count)
    }

    // Two points on each original curve, sampled before the sky redesign.
    // Restore the distinctive roll without straightening the newer bank. — GPT-6.3 Astra
    @Test func originalRollsReturnAtTheFrontAndBack() throws {
        for (row, period, height, first, second): (SurfSwell, Double, CGFloat, CGFloat, CGFloat) in [
            (.inside, 13.7, 8.5, -0.576827713, -0.050092588),
            (.nearest, 9.1, 23, 1.170399210, -0.424539277)
        ] {
            #expect(row.period == period)
            #expect(row.height == height)
            #expect(abs(row.level(390, 0.25) - first) < 0.00001)
            #expect(abs(row.level(635, 0.60) - second) < 0.00001)
            let frame = row.paths(0.25, base: 810)
            let lip = try #require(frame.crest)
            #expect(!lip.isEmpty && frame.glow.count == 1)
            let x = CGFloat(390)
            let surface = row.restHeight(x) - row.height * first
            #expect(lip.contains(CGPoint(x: x, y: surface + 0.35)))
            #expect(!lip.contains(CGPoint(x: x, y: surface - 0.35)))
        }
    }

    @Test func distantRollStaysLowAcrossItsWholeLoop() throws {
        // Keep the distant crest out of the outer breakers, even at its highest.
        let highest = try #require(SurfSwell.phases.map {
            SurfSwell.inside.paths($0, base: 664).face.boundingBoxOfPath.minY
        }.min())
        #expect(highest >= 603)
        #expect(SurfSwell.nearest.baseline == 761)
    }

    /// Visits the open water at moments spread over a whole loop.
    private func survey(_ swell: SurfSwell, _ measure: (CGFloat, CGFloat) -> CGFloat) -> CGFloat {
        var total: CGFloat = 0, count: CGFloat = 0
        for x in stride(from: CGFloat(100), to: 850, by: 25) {
            for phase in stride(from: CGFloat(0), to: 1, by: 0.05) {
                total += measure(x, phase)
                count += 1
            }
        }
        return total / count
    }

    // Ethan’s “now there's like no animation. It's just still”. The rows that carry the
    // two edges used to move about two points in this time, which nobody notices.
    @Test func bothEdgesOfTheSeaRiseAndFallWithinMoments() {
        for (swell, least): (SurfSwell, CGFloat) in [(.near, 4.5), (.inside, 3)] {
            let later = CGFloat(1.5 / swell.period)
            let moved = survey(swell) { x, phase in
                swell.height * abs(swell.level(x, phase + later) - swell.level(x, phase))
            }
            #expect(moved > least)
        }
    }

    // Bobbing up and down on the spot is not a wave. A second later the crests are
    // further left, by about the distance given here.
    @Test func crestsTravelAsWellAsRise() {
        for (swell, distance): (SurfSwell, CGFloat) in [(.near, 85), (.inside, 40)] {
            let later = CGFloat(1 / swell.period)
            func mismatch(_ shift: CGFloat) -> CGFloat {
                survey(swell) { x, phase in
                    let gap = swell.level(x, phase + later) - swell.level(x + shift, phase)
                    return gap * gap
                }
            }
            #expect(mismatch(distance) < 0.6 * mismatch(-distance))
        }
    }

    @Test func foregroundFollowsTheShoreWhileTheHorizonStaysLevel() {
        for swell: SurfSwell in [.near, .nearest] {
            #expect(swell.restHeight(290) > swell.restHeight(865) + 15)
            for x: CGFloat in [0, 255, 650, 840, 944] {
                for phase: CGFloat in [0, 0.15, 0.6, 0.95] {
                    let foam = swell.carry(x, depth: 6, phase)
                    let expected = swell.restHeight(foam.m41) - swell.height * swell.level(foam.m41, phase)
                    #expect(abs(foam.m42 - expected - 6) < 0.001)
                    let water = swell.paths(phase, base: 790).face
                    #expect(water.contains(CGPoint(x: foam.m41, y: expected + 3)))
                    #expect(!water.contains(CGPoint(x: foam.m41, y: expected - 3)))
                }
            }
        }
        for swell: SurfSwell in [.horizon, .outside, .inside] {
            #expect(swell.restHeight(155) == swell.restHeight(780))
        }
    }

    @Test func foamIsCarriedBackAndForthOnItsOwnWave() throws {
        let renderer = AstraSurf()
        func afloat(_ layer: CALayer) -> [CALayer] {
            (layer.name == "surf.afloat" ? [layer] : []) + (layer.sublayers ?? []).flatMap(afloat)
        }
        func waves(_ layer: CALayer) -> [CAAnimation] {
            let own = layer.animation(forKey: "rollingWave").map { [$0] } ?? []
            return own + (layer.sublayers ?? []).flatMap(waves)
        }
        let patches = afloat(renderer.root)
        #expect(patches.count > 10 && !hasMotion(renderer.root))
        renderer.start()
        let swells: [SurfSwell] = [.near, .inside]
        let rolling = waves(renderer.root)
        for patch in patches {
            let clip = try #require(patch.animation(forKey: "afloat") as? CAKeyframeAnimation)
            let swell = try #require(swells.first { $0.period == clip.duration })
            // Any other clock would slide the foam off the water it lies on.
            #expect(rolling.contains { $0.duration == clip.duration && abs($0.beginTime - clip.beginTime) < 0.001 })
            let values = try #require(clip.values as? [NSValue])
            let places = values.map { $0.caTransform3DValue }
            #expect(places.count == SurfSwell.phases.count)
            // Under Reduce Motion the patch rests where its loop begins.
            #expect(CATransform3DEqualToTransform(places[0], patch.transform))

            let xs = places.map { $0.m41 }
            // Compare the same 32 seconds of motion on both rows. The original
            // distant wave completes its entire loop in just 13.7 seconds.
            let frameCount = xs.count - 1
            let last = Int(32 / clip.duration * Double(frameCount))
            let trace = (0...last).map { xs[$0 % frameCount] }
            let steps = zip(trace, trace.dropFirst()).map { $1 - $0 }
            let turns = zip(steps, steps.dropFirst()).filter { $0 * $1 < 0 }.count
            #expect(xs.first == xs.last && turns > 6)
            #expect((xs.max() ?? 0) - (xs.min() ?? 0) > swell.height)
            for frame in stride(from: 0, to: SurfSwell.frames, by: 9) {
                let water = swell.paths(SurfSwell.phases[frame], base: 800).face
                #expect(water.contains(CGPoint(x: places[frame].m41, y: places[frame].m42)))
            }
        }
        renderer.stop()
        #expect(!hasMotion(renderer.root))
    }

    @Test func lightOnACrestIsBrokenAndKeepsMoving() {
        let edge = SurfEdge(0, 100, [(300, 100, 600, 100, 900, 100)])
        // Flat water lies below its edge, whichever way the curve was drawn from.
        #expect(edge.normals.allSatisfy { abs($0.y - 1) < 0.001 && abs($0.x) < 0.001 })
        func lit(_ phase: CGFloat) -> [Bool] {
            let path = edge.glimmer(phase, seed: 9) { _ in 4 }
            #expect(path.boundingBoxOfPath.height <= 4.001)
            return stride(from: CGFloat(5), to: 895, by: 5).map { path.contains(CGPoint(x: $0, y: 101)) }
        }
        let now = lit(0)
        // Never the unbroken band that ran along the bottom of the window.
        #expect(now.contains(true) && now.contains(false))
        #expect(lit(0.3) != now)
        #expect(elements(edge.glimmer(0, seed: 9) { _ in 4 }) == elements(edge.glimmer(0.61, seed: 9) { _ in 4 }))
    }

    @Test func crestLightRunsOnBothWavesAndRestsWithTheScene() throws {
        let renderer = AstraSurf()
        func glimmers(_ layer: CALayer) -> [CALayer] {
            (layer.name == "surf.glimmer" ? [layer] : []) + (layer.sublayers ?? []).flatMap(glimmers)
        }
        let crests = glimmers(renderer.root)
        #expect(crests.count == 2 && !hasMotion(renderer.root))
        renderer.start()
        let clips = crests.compactMap { $0.animation(forKey: "glimmer") as? CAKeyframeAnimation }
        #expect(Set(clips.map(\.duration)).count == 2)
        for clip in clips {
            let paths = try #require(clip.values as? [CGPath])
            #expect(paths.first == paths.last && paths[0] != paths[20])
        }
        renderer.stop()
        #expect(!hasMotion(renderer.root))
    }
}
