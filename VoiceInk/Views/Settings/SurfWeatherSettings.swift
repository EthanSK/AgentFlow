import SwiftUI

/// The sky is decorative. Keep the weather source and location controls in
/// Settings so they never cover the surf or intercept input. — GPT-6.3 Astra
struct SurfWeatherSettings: View {
    @ObservedObject var store: SurfWeatherStore = .shared
    @State private var choosing = false

    private var conditions: String? {
        guard let weather = store.weather else { return nil }
        switch weather.kind {
        case .clear: return "Clear"
        case .cloudy: return weather.cloudCover >= 0.9 ? "Overcast" : "Cloudy"
        case .fog: return "Fog"
        case .rain: return "Rain"
        case .snow: return "Snow"
        case .storm: return "Thunderstorms"
        }
    }

    var body: some View {
        Section("Weather") {
            Toggle("Show local weather in the background",
                   isOn: Binding(get: { store.enabled }, set: store.setEnabled))
                .help("Turn this off to show just the daylight and moonlight cycle.")
            if store.enabled {
                LabeledContent("Weather for") {
                    VStack(alignment: .trailing, spacing: 3) {
                        Text(verbatim: store.city?.name ?? "Choose a town or city")
                            .lineLimit(2).multilineTextAlignment(.trailing)
                        if store.city != nil {
                            let source = store.chosenCity == nil ? "From your Mac’s time zone" : nil
                            let caption = [conditions, source].compactMap { $0 }.joined(separator: " · ")
                            if !caption.isEmpty {
                                Text(verbatim: caption).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    Button("Change…") { choosing = true }
                        .help("Choose a town or switch back to your Mac’s time zone.")
                        .popover(isPresented: $choosing) { WeatherCityPicker(store: store) }
                }
                if store.unavailable {
                    Text(store.weather == nil
                         ? "Weather is unavailable. The background will follow the time of day."
                         : "Showing the last weather update. Agent Flow will try again shortly.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Text("Agent Flow sends the city’s approximate coordinates to [Open-Meteo](https://open-meteo.com/) for weather updates when this is on. It doesn’t use your precise location.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct WeatherCityPicker: View {
    @ObservedObject var store: SurfWeatherStore
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [SurfWeatherCity] = []
    @State private var message: String?
    @State private var search: Task<Void, Never>?
    private var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canSearch: Bool { (2...100).contains(term.count) && search == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button("Use Mac time zone") {
                store.select(nil)
                dismiss()
            }
            .help("Use the city for the current time zone, even when you travel.")
            Divider()
            HStack {
                TextField("Town or city", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { findCity() }
                    .onChange(of: query) { _, _ in cancelSearch() }
                Button("Search") { findCity() }
                    .help("Search Open-Meteo for this town or city.")
                    .disabled(!canSearch)
                if search != nil { ProgressView().controlSize(.small) }
            }
            if let message { Text(message).font(.callout) }
            ForEach(results.indices, id: \.self) { index in
                let city = results[index]
                Button {
                    store.select(city)
                    dismiss()
                } label: {
                    Text(verbatim: city.name).frame(maxWidth: .infinity, alignment: .leading)
                        .multilineTextAlignment(.leading)
                }
                .help("Use this city for the background weather.")
            }
            Text("Search sends the name to [Open-Meteo](https://open-meteo.com/). City names from [GeoNames](https://www.geonames.org/).")
                .foregroundStyle(.secondary).font(.caption)
        }
        .padding(16).frame(width: 330)
        .onDisappear { cancelSearch() }
    }

    private func cancelSearch() {
        search?.cancel()
        search = nil
        results = []
        message = nil
    }

    private func findCity() {
        guard canSearch else { return }
        cancelSearch()
        search = Task { [term] in
            let found = try? await SurfWeatherClient.cities(term)
            guard !Task.isCancelled else { return }
            search = nil
            if let found {
                results = found
                if found.isEmpty { message = "No matches. Try a nearby town." }
            } else {
                message = "Couldn’t search for cities. Try again later."
            }
        }
    }
}
