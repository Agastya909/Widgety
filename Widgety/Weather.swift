import CoreLocation
import MapKit
import Observation

/// Current weather from Open-Meteo for the city Location Services reports.
@Observable
final class Weather: NSObject, CLLocationManagerDelegate {
    private(set) var report: WeatherReport?
    private(set) var access = Access.notAsked

    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var lastUpdate = Date.distantPast

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyReduced
    }

    func requestAccess() {
        UserDefaults.standard.set(true, forKey: "usesWeather")
        manager.requestWhenInUseAuthorization()
    }

    /// Safe to call often; does nothing until the last reading is 30 minutes old.
    func refresh() {
        guard access == .allowed, Date().timeIntervalSince(lastUpdate) > 30 * 60 else { return }
        lastUpdate = Date()
        manager.requestLocation()
    }

    func locationManagerDidChangeAuthorization(_: CLLocationManager) {
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse: access = .allowed
        case .notDetermined: access = .notAsked
        default: access = .denied
        }
        if access != .allowed { report = nil }
        lastUpdate = .distantPast
        refresh()
    }

    func locationManager(_: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        Task { @MainActor in
            let city = try? await MKReverseGeocodingRequest(location: location)?.mapItems.first?.addressRepresentations?.cityName
            guard let url = Self.url(for: location.coordinate),
                  let (data, _) = try? await URLSession.shared.data(from: url),
                  let report = WeatherReport(json: data, city: city ?? nil) else { return failed() }
            self.report = report
        }
    }

    func locationManager(_: CLLocationManager, didFailWithError _: Error) { failed() }

    /// Hides a stale reading and tries again in a minute.
    private func failed() {
        report = nil
        lastUpdate = Date().addingTimeInterval(-29 * 60)
    }

    /// One decimal is about 10 km, so the exact location never leaves the Mac.
    static func url(for coordinate: CLLocationCoordinate2D) -> URL? {
        let latitude = String(format: "%.1f", coordinate.latitude), longitude = String(format: "%.1f", coordinate.longitude)
        return URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(latitude)&longitude=\(longitude)&current=temperature_2m,apparent_temperature,weather_code&daily=temperature_2m_max,temperature_2m_min&forecast_days=1&timezone=auto")
    }

}

struct WeatherReport: Equatable {
    let temperature: Double
    let feelsLike: Double
    let high: Double
    let low: Double
    let code: Int
    let city: String?

    init?(json: Data, city: String?) {
        struct Response: Decodable {
            struct Current: Decodable { let temperature_2m, apparent_temperature: Double; let weather_code: Int }
            struct Daily: Decodable { let temperature_2m_max, temperature_2m_min: [Double] }
            let current: Current
            let daily: Daily
        }
        guard let response = try? JSONDecoder().decode(Response.self, from: json),
              let high = response.daily.temperature_2m_max.first, let low = response.daily.temperature_2m_min.first else { return nil }
        temperature = response.current.temperature_2m
        feelsLike = response.current.apparent_temperature
        code = response.current.weather_code
        self.high = high
        self.low = low
        self.city = city
    }

    /// Stands in for the real weather in previews.
    static let sample = WeatherReport(json: Data(#"{"current":{"temperature_2m":18,"apparent_temperature":17,"weather_code":2},"daily":{"temperature_2m_max":[21],"temperature_2m_min":[12]}}"#.utf8), city: "Lisbon")

    var line: String { [Self.degrees(temperature, showsScale: true), city].compactMap { $0 }.joined(separator: "  ") }

    var details: String {
        "\(condition.name)  ·  Feels like \(Self.degrees(feelsLike))  ·  H \(Self.degrees(high))  L \(Self.degrees(low))"
    }

    /// WMO weather codes, as Open-Meteo documents them.
    var condition: (name: String, symbol: String) {
        switch code {
        case 0: ("Clear", "sun.max.fill")
        case 1, 2: ("Partly cloudy", "cloud.sun.fill")
        case 3: ("Cloudy", "cloud.fill")
        case 45, 48: ("Fog", "cloud.fog.fill")
        case 51...57: ("Drizzle", "cloud.drizzle.fill")
        case 61...67, 80...82: ("Rain", "cloud.rain.fill")
        case 71...77, 85, 86: ("Snow", "cloud.snow.fill")
        case 95...99: ("Thunderstorm", "cloud.bolt.rain.fill")
        default: ("Weather", "cloud.fill")
        }
    }

    static func degrees(_ celsius: Double, showsScale: Bool = false, locale: Locale = .current) -> String {
        Measurement(value: celsius, unit: UnitTemperature.celsius).formatted(
            .measurement(width: showsScale ? .abbreviated : .narrow, usage: .weather, hidesScaleName: !showsScale, numberFormatStyle: .number.precision(.fractionLength(0))).locale(locale))
    }
}
