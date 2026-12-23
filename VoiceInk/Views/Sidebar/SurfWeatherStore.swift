import Foundation
import Combine

/// The visible ocean already has a clock. Share one forecast between windows
/// and stop fetching when the last scene disappears. — GPT-6.3 Astra
@MainActor
final class SurfWeatherStore: ObservableObject {
    typealias Fetch = (SurfWeatherCity) async throws -> SurfWeatherReport
    static let shared = SurfWeatherStore()
    static let enabledKey = "AgentFlowLocalWeatherEnabled"
    static let cityKey = "AgentFlowWeatherCity"
    @Published private(set) var enabled: Bool
    @Published private(set) var chosenCity: SurfWeatherCity?
    @Published private(set) var city: SurfWeatherCity?
    @Published private(set) var weather: SurfWeather?
    @Published private(set) var unavailable = false

    private let defaults: UserDefaults
    private let fetch: Fetch
    private let now: () -> Date
    private let automaticCity: () -> SurfWeatherCity?
    private var observers = 0
    private var report: SurfWeatherReport?
    private var lastAttempt: Date?
    private(set) var request: Task<Void, Never>?
    private var generation = 0

    init(defaults: UserDefaults = .standard, now: @escaping () -> Date = Date.init,
         automaticCity: @escaping () -> SurfWeatherCity? = { .automatic(.autoupdatingCurrent) },
         fetch: @escaping Fetch = SurfWeatherClient.current) {
        self.defaults = defaults
        self.now = now
        self.automaticCity = automaticCity
        self.fetch = fetch
        enabled = defaults.bool(forKey: Self.enabledKey)
        if let data = defaults.data(forKey: Self.cityKey),
           let saved = try? JSONDecoder().decode(SurfWeatherCity.self, from: data), saved.isValid {
            chosenCity = saved
        }
        city = chosenCity ?? automaticCity()
    }

    func setEnabled(_ value: Bool) {
        guard value != enabled else { return }
        defaults.set(value, forKey: Self.enabledKey)
        enabled = value
        reset()
        refresh()
    }

    func select(_ value: SurfWeatherCity?) {
        guard value != chosenCity else { return }
        if let value {
            guard value.isValid, let encoded = try? JSONEncoder().encode(value) else { return }
            defaults.set(encoded, forKey: Self.cityKey)
        } else {
            defaults.removeObject(forKey: Self.cityKey)
        }
        chosenCity = value
        reset()
        city = value ?? automaticCity()
        refresh()
    }

    func observe(_ receive: @escaping (SurfWeather?) -> Void) -> AnyCancellable {
        observers += 1
        refresh()
        let token = $weather.removeDuplicates().sink(receiveValue: receive)
        return AnyCancellable { [weak self] in
            token.cancel()
            // AppKit hides and restores windows on the main thread. Detach
            // there immediately, even if the view comes back in the same turn.
            if Thread.isMainThread {
                MainActor.assumeIsolated { self?.detach() }
            } else {
                Task { @MainActor in self?.detach() }
            }
        }
    }

    private func detach() {
        observers -= 1
        if observers == 0 { cancel() }
    }

    private func cancel() {
        guard request != nil else { return }
        generation += 1
        request?.cancel()
        request = nil
        lastAttempt = nil
    }

    private func reset() {
        cancel()
        lastAttempt = nil
        report = nil
        weather = nil
        unavailable = false
    }

    func refresh() {
        guard observers > 0, enabled else { return }
        let current = chosenCity ?? automaticCity()
        if current != city {
            reset()
            city = current
        }
        guard let city = current else { return }
        let date = now()
        if let report, !report.isRecent(at: date) {
            self.report = nil
            self.weather = nil
        }
        guard request == nil else { return }
        if let lastAttempt {
            let elapsed = date.timeIntervalSince(lastAttempt)
            if elapsed >= 0 && elapsed < (unavailable ? 300 : 1200) { return }
        }
        lastAttempt = date
        let id = generation
        request = Task { [weak self, fetch] in
            let response = try? await fetch(city)
            guard let self, !Task.isCancelled, id == self.generation else { return }
            self.request = nil
            if let response, response.isRecent(at: self.now()) {
                self.report = response
                self.weather = response.weather
                self.unavailable = false
            } else {
                if self.report?.isRecent(at: self.now()) != true {
                    self.report = nil
                    self.weather = nil
                }
                self.unavailable = true
            }
        }
    }
}
