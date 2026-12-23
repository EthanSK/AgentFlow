import Foundation
import Testing
@testable import VoiceInkPlusPlus

@MainActor @Suite(.serialized)
struct SurfWeatherTests {
    private let london = SurfWeatherCity(name: "London", latitude: 51.505, longitude: -0.125)
    private let oslo = SurfWeatherCity(name: "Oslo", latitude: 59.91, longitude: 10.75)

    private func sample(_ code: Int, cloud: Double = 98, mm: Double = 0, wind: Double = 5) throws -> SurfWeatherReport {
        try SurfWeatherReport.decode(Data("""
            {"current":{"time":1798050600,"weather_code":\(code),"cloud_cover":\(cloud),
                        "precipitation":\(mm),"wind_speed_10m":\(wind)}}
            """.utf8))
    }

    @Test func daylightAndWeatherUseTheSameTimeZoneCity() throws {
        let zone = try #require(TimeZone(identifier: "Europe/London"))
        let city = try #require(SurfWeatherCity.automatic(zone))
        #expect(city.name == "London")
        #expect(SurfWeatherCity.automatic(TimeZone(secondsFromGMT: 0)!) == nil)
        let request = try SurfWeatherClient.forecastURL(for: city)
        let rounded = try SurfWeatherClient.forecastURL(for: london)
        #expect(request == rounded)
        #expect(request.absoluteString == "https://api.open-meteo.com/v1/forecast?latitude=51.5&longitude=-0.1&current=weather_code,cloud_cover,precipitation,wind_speed_10m&timeformat=unixtime&wind_speed_unit=ms")
    }

    @Test func distinguishesCloudFogDrizzleSnowAndStorms() throws {
        for (codes, kind) in [([0, 1], SurfWeather.Kind.clear), ([2,3], .cloudy), ([45,48], .fog),
            ([51,53,55,56,57,61,63,65,66,67,80,81,82], .rain),
            ([71,73,75,77,85,86], .snow), ([95,96,97,99], .storm)] {
            for code in codes {
                let weather = try sample(code).weather
                #expect(weather.kind == kind)
                #expect(weather.cloudCover == 0.98)
            }
        }
        let trace = try sample(51).weather
        let shower = try sample(82).weather
        let blizzard = try sample(75, mm: 30, wind: 42).weather
        #expect(trace.intensity > 0 && trace.intensity < shower.intensity)
        #expect(blizzard.wind == 1 && blizzard.intensity == 1)
    }

    @Test func invalidAndOldWeatherCannotMasqueradeAsSunshine() throws {
        #expect(throws: URLError.self) { try sample(111) }
        #expect(throws: URLError.self) { try sample(3, cloud: 105) }
        #expect(throws: URLError.self) { try sample(80, mm: -1) }
        #expect(throws: URLError.self) { try sample(1, wind: -1) }
        #expect(throws: DecodingError.self) { try SurfWeatherReport.decode(Data("{}".utf8)) }
        let report = try sample(0)
        #expect(!report.isRecent(at: report.observedAt.addingTimeInterval(-901)))
        #expect(!report.isRecent(at: report.observedAt.addingTimeInterval(5401)))
    }

    @Test func citySearchRejectsInvalidCoordinatesAndSurvivesRelaunch() throws {
        let results = try SurfWeatherClient.decodeCities(Data("""
          {"results":[{"name":"Oslo","admin1":"Oslo","country":"Norway","latitude":59.91,"longitude":10.75},
                      {"name":"Invalid","latitude":-93,"longitude":0}]}
          """.utf8))
        #expect(results.map(\.name) == ["Oslo, Norway"])
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = SurfWeatherStore(defaults: defaults)
        #expect(!first.enabled)
        first.select(results.first)
        first.setEnabled(true)
        #expect(first.request == nil)
        let next = SurfWeatherStore(defaults: defaults, automaticCity: { london })
        #expect(next.enabled && next.city == results.first)
        next.select(nil)
        #expect(next.city == london)
        #expect(defaults.object(forKey: SurfWeatherStore.cityKey) == nil)
    }

    @Test func visibilityDeduplicationAndOfflineAgeLimits() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let rain = try sample(80)
        var now = rain.observedAt
        var count = 0
        let store = SurfWeatherStore(defaults: defaults, now: { now }, automaticCity: { london }) { _ in
            count += 1
            guard count == 1 else { throw URLError(.notConnectedToInternet) }
            return rain
        }
        let first = store.observe { _ in }
        #expect(store.request == nil)
        store.setEnabled(true)
        let second = store.observe { _ in }
        await store.request?.value
        #expect(count == 1 && store.weather == rain.weather)
        first.cancel()
        now.addTimeInterval(1199)
        store.refresh()
        #expect(store.request == nil)
        now.addTimeInterval(1)
        store.refresh()
        await store.request?.value
        #expect(store.unavailable && store.weather == rain.weather)
        now.addTimeInterval(299)
        store.refresh()
        #expect(store.request == nil && count == 2)
        now.addTimeInterval(3902)
        store.refresh()
        await store.request?.value
        #expect(store.unavailable && store.weather == nil && count == 3)
        second.cancel()
        now.addTimeInterval(400)
        store.refresh()
        #expect(store.request == nil)
        let visible = store.observe { _ in }
        let pending = try #require(store.request)
        visible.cancel()
        #expect(pending.isCancelled && store.request == nil)
        await pending.value
    }

    @Test func travelAndChangingCityDiscardOldOrCancelledResponses() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let sun = try sample(0), snow = try sample(75)
        var automatic: SurfWeatherCity? = london
        let store = SurfWeatherStore(defaults: defaults, now: { snow.observedAt }, automaticCity: { automatic }) {
            $0 == london ? sun : snow
        }
        store.setEnabled(true)
        let token = store.observe { _ in }
        defer { token.cancel() }
        let superseded = try #require(store.request)
        store.select(oslo)
        await store.request?.value
        await superseded.value
        #expect(superseded.isCancelled && store.weather == snow.weather)
        store.select(nil)
        #expect(store.weather == nil)
        await store.request?.value
        #expect(store.weather == sun.weather)
        automatic = oslo
        store.refresh()
        await store.request?.value
        #expect(store.weather == snow.weather)
        automatic = nil
        store.refresh()
        #expect(store.request == nil && store.weather == nil)
        automatic = london
        store.refresh()
        let pending = try #require(store.request)
        store.setEnabled(false)
        await pending.value
        #expect(pending.isCancelled && store.weather == nil && store.request == nil)
    }
}
