// How each forecast is drawn. SurfWeatherTests covers where it comes from, and
// SurfThemeTests the scene without one. No window or network. — Claude Opus 5.6
import AppKit
import Testing
@testable import VoiceInkPlusPlus

@MainActor @Suite(.serialized)
struct SurfWeatherRenderingTests {
    private func sky(_ moment: String) throws -> SurfDaylight {
        let date = try #require(ISO8601DateFormatter().date(from: moment))
        return SurfDaylight.at(date, in: try #require(TimeZone(identifier: "Europe/London")))
    }

    private func noon() throws -> SurfDaylight { try sky("2026-12-23T12:00:00Z") }
    private func midnight() throws -> SurfDaylight { try sky("2026-12-23T00:00:00Z") }

    private func weather(_ kind: SurfWeather.Kind, cloud: CGFloat = 0.9, intensity: CGFloat = 0.7,
                         wind: CGFloat = 0.3) -> SurfWeather {
        SurfWeather(kind: kind, cloudCover: cloud, intensity: intensity, wind: wind)
    }

    private func find(_ name: String, in layer: CALayer) -> CALayer? {
        if layer.name == "surf." + name { return layer }
        for child in layer.sublayers ?? [] {
            if let found = find(name, in: child) { return found }
        }
        return nil
    }

    private func all(_ name: String, in layer: CALayer) -> [CALayer] {
        (layer.name == "surf." + name ? [layer] : []) + (layer.sublayers ?? []).flatMap { all(name, in: $0) }
    }

    private func hasMotion(_ layer: CALayer) -> Bool {
        !(layer.animationKeys() ?? []).isEmpty || (layer.sublayers ?? []).contains { hasMotion($0) }
    }

    /// The layer a falling or drifting sheet actually moves.
    private func sheet(_ name: String, in renderer: AstraSurf) throws -> CALayer {
        let body = try #require(find("weather." + name, in: renderer.root))
        return try #require(body.sublayers?.first?.sublayers?.first)
    }

    /// Every opacity and colour in the scene, in drawing order.
    private func look(_ layer: CALayer) -> [CGFloat] {
        var values: [CGFloat] = [CGFloat(layer.opacity)]
        if let gradient = layer as? CAGradientLayer {
            for color in gradient.colors ?? [] { values += (color as! CGColor).components ?? [] }
        }
        if let shape = layer as? CAShapeLayer {
            values += shape.fillColor?.components ?? []
            values += shape.strokeColor?.components ?? []
        }
        // Painted sheets stay in memory once used; only their visibility counts.
        if layer.name?.hasPrefix("surf.weather.") == true { return values }
        for child in layer.sublayers ?? [] { values += look(child) }
        return values
    }

    @Test func clearNightKeepsMoonAndStarsWithoutPaintedClouds() throws {
        let renderer = AstraSurf()
        for dark in [false, true] {
            renderer.setDark(dark)
            renderer.setLighting(try noon(), animated: false)
            let cloud = try #require(find("clouds.day", in: renderer.root))
            #expect(cloud.opacity > 0)
            renderer.setWeather(weather(.storm), animated: false)
            renderer.setLighting(try midnight(), animated: false)
            renderer.setWeather(nil, animated: false)
            #expect(find("clouds.night", in: renderer.root) == nil)
            for name in ["clouds.day", "clouds.dawn", "clouds.dusk", "clouds.ember", "wisps", "weather.clouds"] {
                // Every cloud in the sky, not only the first one of its kind.
                let layers = all(name, in: renderer.root)
                #expect(!layers.isEmpty && layers.allSatisfy { $0.opacity == 0 })
            }
            for name in ["moon", "stars"] {
                let layer = try #require(find(name, in: renderer.root))
                #expect(layer.opacity > 0)
            }
        }
    }

    @Test func noForecastRestoresTheDaylightSceneExactly() throws {
        let renderer = AstraSurf()
        for light in [try noon(), try midnight()] {
            for dark in [false, true] {
                renderer.setDark(dark)
                renderer.setLighting(light, animated: false)
                let plain = look(renderer.root)
                for kind in SurfWeather.Kind.allCases {
                    renderer.setWeather(weather(kind), animated: false)
                    if kind != .clear { #expect(look(renderer.root) != plain) }
                    renderer.setWeather(nil, animated: false)
                    #expect(look(renderer.root) == plain)
                }
            }
        }
    }

    @Test func eachConditionIsPaintedByDayAndNightWithoutMotion() throws {
        let expected: [SurfWeather.Kind: Set<String>] = [
            .clear: [], .cloudy: ["clouds"], .fog: ["fog.near", "fog.far"],
            .rain: ["clouds", "rain.far", "rain.mid", "rain.near", "rings"],
            .snow: ["clouds", "snow.far", "snow.mid", "snow.near"],
            .storm: ["clouds", "rain.far", "rain.mid", "rain.near", "rings", "whitecaps"]
        ]
        let marks = ["clouds", "fog.near", "rain.far", "rain.mid", "rain.near", "rings",
                     "snow.far", "snow.mid", "snow.near"]
        let renderer = AstraSurf()
        for light in [try noon(), try midnight()] {
            renderer.setLighting(light, animated: false)
            for kind in SurfWeather.Kind.allCases {
                // Asking for animation must not start any in a still scene.
                renderer.setWeather(weather(kind), animated: true)
                let shown = try #require(expected[kind])
                for name in shown {
                    let layer = try #require(find("weather." + name, in: renderer.root))
                    #expect(layer.opacity > 0.15, "\(kind) hides \(name)")
                }
                for name in marks where !shown.contains(name) && !(kind == .fog && name == "clouds") {
                    #expect(find("weather." + name, in: renderer.root)?.opacity == 0, "\(kind) shows \(name)")
                }
                for name in shown where name.hasPrefix("rain") || name.hasPrefix("snow") || name == "clouds" {
                    let tiles = try sheet(name, in: renderer).sublayers ?? []
                    #expect(!tiles.isEmpty && tiles.allSatisfy { $0.contents != nil })
                }
                #expect(!hasMotion(renderer.root))
            }
        }
    }

    @Test func weatherKeepsTheHourItFallsIn() throws {
        let day = SurfHour.at(try noon()), night = SurfHour.at(try midnight())
        for kind in SurfWeather.Kind.allCases {
            let air = SurfAir(weather(kind))
            let atNoon = day.under(air, night: 0), atMidnight = night.under(air, night: 1)
            for stop in 0..<6 {
                #expect(atNoon.dark[stop].level > atMidnight.dark[stop].level)
                #expect(atNoon.light[stop].level > atMidnight.light[stop].level)
            }
        }
        // A thicker sky hides more of the stars and the sun, and a storm the most.
        let sunny = SurfAir(weather(.clear, cloud: 0)), grey = SurfAir(weather(.cloudy)), storm = SurfAir(weather(.storm))
        #expect(sunny.sunlight == 1 && sunny.starlight == 1)
        #expect(grey.sunlight < sunny.sunlight && storm.sunlight < grey.sunlight && storm.sunlight > 0)
    }

    @Test func repeatedUpdatesNeverRestartTheRainOrTheWaves() throws {
        let renderer = AstraSurf()
        renderer.setLighting(try noon(), animated: false)
        renderer.start()
        defer { renderer.stop() }
        renderer.setWeather(weather(.rain), animated: true)
        let falling = try sheet("rain.mid", in: renderer)
        #expect(falling.animation(forKey: "course") != nil)
        // Swap in a marked clip. Anything that restarts the loop replaces it.
        let marked = CABasicAnimation(keyPath: "position.y")
        marked.duration = 777
        marked.repeatCount = .infinity
        falling.add(marked, forKey: "course")

        renderer.setWeather(weather(.rain), animated: true)
        renderer.setWeather(weather(.rain, intensity: 1, wind: 1), animated: true)
        renderer.setWeather(weather(.storm), animated: false)
        renderer.setLighting(try midnight(), animated: true)
        renderer.setDark(true)
        renderer.layout(extraSky: 400)
        #expect(falling.animation(forKey: "course")?.duration == 777)
        #expect(renderer.isAnimating)
    }

    @Test func weatherClocksRestWhenItClearsOrTheSceneStops() throws {
        let renderer = AstraSurf()
        renderer.setWeather(weather(.storm), animated: false)
        renderer.start()
        let lightning = try #require(find("weather.lightning", in: renderer.root))
        let falling = try sheet("rain.far", in: renderer)
        #expect(hasMotion(lightning) && hasMotion(falling))
        renderer.setWeather(weather(.clear), animated: false)
        #expect(!hasMotion(lightning) && !hasMotion(falling))
        #expect(renderer.isAnimating)

        // It survives a hidden window, and only the current weather resumes.
        renderer.setWeather(weather(.snow), animated: true)
        renderer.stop()
        #expect(!hasMotion(renderer.root))
        renderer.start()
        #expect(hasMotion(try sheet("snow.far", in: renderer)))
        #expect(!hasMotion(lightning) && !hasMotion(falling))
        renderer.stop()
        #expect(!hasMotion(renderer.root))
    }

    @Test func precipitationReachesEveryCornerAtAnySizeAndWind() throws {
        let renderer = AstraSurf()
        for (extra, top): (CGFloat, CGFloat) in [(0, 0), (0, 300), (900, -900), (0, 120)] {
            renderer.layout(extraSky: extra, visibleTop: top)
            for wind: CGFloat in [0, 1] {
                for (kind, name) in [(SurfWeather.Kind.rain, "rain.mid"), (.snow, "snow.near")] {
                    renderer.setWeather(weather(kind, wind: wind), animated: false)
                    let falling = try sheet(name, in: renderer)
                    let tiles = falling.sublayers ?? []
                    let travel = try #require(tiles.first).frame.height
                    for corner in [CGPoint(x: 0, y: top), CGPoint(x: 950, y: top), CGPoint(x: 0, y: 768),
                                   CGPoint(x: 950, y: 768), CGPoint(x: 475, y: (top + 768) / 2)] {
                        let point = falling.convert(corner, from: renderer.root)
                        // At both ends of its loop, one tile of travel apart.
                        for shift in [0, travel] {
                            let covered = tiles.contains { $0.frame.contains(CGPoint(x: point.x, y: point.y - shift)) }
                            #expect(covered, "\(name) misses \(corner)")
                        }
                    }
                }
            }
        }
    }

    @Test func lightningIsRareAndSoft() throws {
        let renderer = AstraSurf()
        renderer.setWeather(weather(.storm, intensity: 1), animated: false)
        renderer.start()
        defer { renderer.stop() }
        let lightning = try #require(find("weather.lightning", in: renderer.root))
        let strikes = (lightning.sublayers ?? []).compactMap { $0.animation(forKey: "strike") as? CAKeyframeAnimation }
        #expect(strikes.count == 3)
        for strike in strikes {
            let levels = try #require(strike.values as? [CGFloat])
            let times = try #require(strike.keyTimes).map { $0.doubleValue * strike.duration }
            #expect(strike.duration >= 20 && levels.first == 0 && levels.last == 0)
            // One swell and one echo in each long cycle, neither of them instant.
            let peaks = levels.indices.dropFirst().dropLast().filter {
                levels[$0] > levels[$0 - 1] && levels[$0] > levels[$0 + 1]
            }
            #expect(peaks.count == 2)
            for index in 1..<levels.count where levels[index] != levels[index - 1] {
                #expect(times[index] - times[index - 1] > 0.15)
            }
        }
    }
}
