import Foundation

/// Ethan's "mimic the outside weather" uses city conditions, never a device
/// position, microphone data or the contents of a recording. — GPT-6.3 Astra
struct SurfWeather: Equatable, Sendable {
    enum Kind: String, CaseIterable, Sendable {
        case clear, cloudy, fog, rain, snow, storm
    }
    let kind: Kind
    let cloudCover: CGFloat
    let intensity: CGFloat
    let wind: CGFloat
}

struct SurfWeatherCity: Equatable, Codable, Sendable {
    let name: String
    let latitude: Double
    let longitude: Double

    var isValid: Bool {
        !name.isEmpty && name.count <= 256 && !name.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
            && (-90...90).contains(latitude) && (-180...180).contains(longitude)
    }

    static func automatic(_ zone: TimeZone) -> Self? {
        guard let place = SurfPlace.byTimeZone[zone.identifier],
              let city = zone.identifier.split(separator: "/").last else { return nil }
        return Self(name: city.replacingOccurrences(of: "_", with: " "),
                    latitude: place.latitude, longitude: place.longitude)
    }
}

// Open-Meteo's current conditions are model estimates. Keep only the current
// report in memory. A code describes the type even when a trace rounds to 0 mm.
struct SurfWeatherReport: Equatable, Sendable {
    let weather: SurfWeather
    let observedAt: Date

    func isRecent(at now: Date) -> Bool {
        (-900...5400).contains(now.timeIntervalSince(observedAt))
    }

    static func decode(_ data: Data) throws -> Self {
        struct Response: Decodable {
            struct Current: Decodable {
                let time: Double
                let weather_code: Int
                let cloud_cover, precipitation, wind_speed_10m: Double
            }
            let current: Current
        }
        let sample = try JSONDecoder().decode(Response.self, from: data).current
        guard (0...100).contains(sample.cloud_cover), sample.wind_speed_10m >= 0,
              sample.precipitation >= 0 else { throw URLError(.cannotParseResponse) }
        // https://open-meteo.com/en/docs — WMO weather interpretation codes.
        let kind: SurfWeather.Kind
        let base: CGFloat
        switch sample.weather_code {
        case 0, 1: kind = .clear; base = 0
        case 2, 3: kind = .cloudy; base = 0
        case 45, 48: kind = .fog; base = 0
        case 51, 53, 55, 56, 57: kind = .rain; base = 0.16
        case 61, 66, 80: kind = .rain; base = 0.32
        case 63, 81: kind = .rain; base = 0.58
        case 65, 67, 82: kind = .rain; base = 0.89
        case 71, 77, 85: kind = .snow; base = 0.30
        case 73: kind = .snow; base = 0.56
        case 75, 86: kind = .snow; base = 0.86
        case 95, 96, 97, 99: kind = .storm; base = 0.8
        default: throw URLError(.cannotParseResponse)
        }
        let intensity: CGFloat = base == 0 ? 0 : min(1, max(base, sqrt(sample.precipitation / 3)))
        let weather = SurfWeather(kind: kind, cloudCover: sample.cloud_cover / 100,
                                  intensity: intensity, wind: min(1, sample.wind_speed_10m / 15))
        return Self(weather: weather, observedAt: Date(timeIntervalSince1970: sample.time))
    }
}

enum SurfWeatherClient {
    private final class LocalSession: NSObject, URLSessionTaskDelegate {
        // Neither search text nor the public city's coordinates should be
        // forwarded to an unexpected redirect or saved in the system cache.
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForRequest = 8
        configuration.timeoutIntervalForResource = 12
        return URLSession(configuration: configuration, delegate: LocalSession(), delegateQueue: nil)
    }()

    static func forecastURL(for city: SurfWeatherCity) throws -> URL {
        guard city.isValid else { throw URLError(.badURL) }
        func cityGrid(_ value: Double) -> String {
            String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), value)
        }
        return try url(host: "api.open-meteo.com", path: "/v1/forecast", fields: [
            ("latitude", cityGrid(city.latitude)), ("longitude", cityGrid(city.longitude)),
            ("current", "weather_code,cloud_cover,precipitation,wind_speed_10m"),
            ("timeformat", "unixtime"), ("wind_speed_unit", "ms")
        ])
    }

    static func current(_ city: SurfWeatherCity) async throws -> SurfWeatherReport {
        try await SurfWeatherReport.decode(fetch(forecastURL(for: city)))
    }

    static func cities(_ query: String) async throws -> [SurfWeatherCity] {
        let location = try url(host: "geocoding-api.open-meteo.com", path: "/v1/search",
                               fields: [("name", query), ("count", "6")])
        return try await decodeCities(fetch(location))
    }

    static func decodeCities(_ data: Data) throws -> [SurfWeatherCity] {
        struct Search: Decodable {
            struct Result: Decodable {
                let name: String
                let admin1, country: String?
                let latitude, longitude: Double
            }
            let results: [Result]?
        }
        return try (JSONDecoder().decode(Search.self, from: data).results ?? []).prefix(6).compactMap { result in
            var parts = [result.name]
            for part in [result.admin1, result.country].compactMap({ $0 })
                where !part.isEmpty && !parts.contains(part) { parts.append(part) }
            let city = SurfWeatherCity(name: parts.joined(separator: ", "), latitude: result.latitude,
                                       longitude: result.longitude)
            return city.isValid ? city : nil
        }
    }

    private static func url(host: String, path: String, fields: [(String, String)]) throws -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = path
        components.queryItems = fields.map { URLQueryItem(name: $0.0, value: $0.1) }
        guard let url = components.url else { throw URLError(.badURL) }
        return url
    }

    private static func fetch(_ url: URL) async throws -> Data {
        let (bytes, response) = try await session.bytes(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 64 * 1024 else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        return data
    }
}
