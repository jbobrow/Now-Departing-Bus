//
//  StopIndex.swift
//  Now Departing Bus
//
//  Every stop and route, from the weekly index on GitHub Pages. Loads the
//  cached copy (or the one bundled for first launch) at once, then checks
//  version.json at most once a day and downloads a new index when it changed.
//

import Foundation
import CoreLocation
import Combine

final class StopIndex: ObservableObject {
    static let shared = StopIndex()

    @Published private(set) var stops: [BusStop] = []
    @Published private(set) var routes: [String: BusRoute] = [:]
    @Published private(set) var isLoaded = false

    private(set) var stopsByCode: [String: BusStop] = [:]

    private let refreshInterval: TimeInterval = 24 * 60 * 60
    private let lastCheckKey = "stopIndexLastCheck"
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
        load()
    }

    // MARK: - Lookup

    func stop(_ code: String) -> BusStop? { stopsByCode[code] }

    func route(_ id: String) -> BusRoute? { routes[id] }

    func style(for routeID: String) -> RouteStyle {
        RouteStyle.forRoute(routeID, type: routes[routeID]?.type)
    }

    /// Stops sorted by straight-line distance from `location`, nearest first
    func nearestStops(to location: CLLocation, limit: Int = 20, within maxMeters: Double? = nil) -> [(stop: BusStop, meters: Double)] {
        let lat = location.coordinate.latitude
        let lon = location.coordinate.longitude
        let metersPerDegreeLat = 111_132.0
        let metersPerDegreeLon = 111_320.0 * cos(lat * .pi / 180)
        // A quick flat-earth pass to pick candidates, then real distances for them
        var candidates: [(BusStop, Double)] = []
        candidates.reserveCapacity(256)
        let cutoff = (maxMeters ?? 3000) * 1.2
        for stop in stops {
            let dy = (stop.latitude - lat) * metersPerDegreeLat
            let dx = (stop.longitude - lon) * metersPerDegreeLon
            let d = (dx * dx + dy * dy).squareRoot()
            if d <= cutoff { candidates.append((stop, d)) }
        }
        if candidates.count < limit, maxMeters == nil {
            // Far from any stop (or out of the city): fall back to everything
            candidates = stops.map { stop in
                let dy = (stop.latitude - lat) * metersPerDegreeLat
                let dx = (stop.longitude - lon) * metersPerDegreeLon
                return (stop, (dx * dx + dy * dy).squareRoot())
            }
        }
        var result = candidates
            .map { (stop: $0.0, meters: location.distance(from: $0.0.location)) }
            .sorted { $0.meters < $1.meters }
        if let maxMeters { result = result.filter { $0.meters <= maxMeters } }
        return Array(result.prefix(limit))
    }

    // MARK: - Loading

    private static let files = ["stops.json", "routes.json", "shapes.json", "version.json"]

    private func cachedURL(_ name: String) -> URL {
        BusConfiguration.cacheDirectory.appendingPathComponent(name)
    }

    private func bundledURL(_ name: String) -> URL? {
        let parts = name.split(separator: ".")
        return Bundle.main.url(forResource: String(parts[0]), withExtension: String(parts[1]))
    }

    /// The downloaded index when there's a complete one, else the bundled copy
    private func sourceURLs() -> (stops: URL, routes: URL)? {
        let cachedStops = cachedURL("stops.json"), cachedRoutes = cachedURL("routes.json")
        if FileManager.default.fileExists(atPath: cachedStops.path),
           FileManager.default.fileExists(atPath: cachedRoutes.path) {
            return (cachedStops, cachedRoutes)
        }
        guard let s = bundledURL("stops.json"), let r = bundledURL("routes.json") else { return nil }
        return (s, r)
    }

    func load() {
        guard let urls = sourceURLs() else { return }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            do {
                let parsed = try Self.parse(stopsData: Data(contentsOf: urls.stops),
                                            routesData: Data(contentsOf: urls.routes))
                DispatchQueue.main.async { self.apply(parsed) }
            } catch {
                print("StopIndex: couldn't read the index: \(error)")
                // A damaged download: drop it, and use the bundled copy
                if urls.stops.path.hasPrefix(BusConfiguration.cacheDirectory.path) {
                    Self.files.forEach { try? FileManager.default.removeItem(at: self.cachedURL($0)) }
                    DispatchQueue.main.async { self.load() }
                }
            }
        }
    }

    private func apply(_ parsed: (stops: [BusStop], routes: [String: BusRoute])) {
        stops = parsed.stops
        stopsByCode = Dictionary(parsed.stops.map { ($0.code, $0) }, uniquingKeysWith: { a, _ in a })
        routes = parsed.routes
        isLoaded = true
    }

    private struct StopsFile: Decodable {
        let fields: [String]
        let stops: [[JSONValue]]
    }

    private struct RoutesFile: Decodable {
        let routes: [BusRoute]
    }

    static func parse(stopsData: Data, routesData: Data) throws -> (stops: [BusStop], routes: [String: BusRoute]) {
        let file = try JSONDecoder().decode(StopsFile.self, from: stopsData)
        // Look fields up by name, so a column added later doesn't break older apps
        func index(_ name: String) -> Int? { file.fields.firstIndex(of: name) }
        guard let iCode = index("code"), let iName = index("name"),
              let iLat = index("lat"), let iLon = index("lon") else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let iHeading = index("heading"), iRoutes = index("routes"), iOpposite = index("opposite")
        let stops: [BusStop] = file.stops.compactMap { row in
            func at(_ i: Int?) -> JSONValue? {
                guard let i, i < row.count else { return nil }
                return row[i]
            }
            guard let code = at(iCode)?.string, let lat = at(iLat)?.double, let lon = at(iLon)?.double else {
                return nil
            }
            let opposite = at(iOpposite)?.string
            return BusStop(
                code: code,
                name: at(iName)?.string ?? code,
                latitude: lat,
                longitude: lon,
                heading: at(iHeading)?.string ?? "",
                routes: at(iRoutes)?.strings ?? [],
                opposite: (opposite?.isEmpty ?? true) ? nil : opposite
            )
        }
        let routes = try JSONDecoder().decode(RoutesFile.self, from: routesData).routes
        return (stops, Dictionary(routes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }))
    }

    // MARK: - Refresh

    /// Checks for a new index at most once a day, and downloads it when version.json changed
    func refreshIfNeeded(force: Bool = false) {
        let defaults = BusConfiguration.defaults
        if !force, let last = defaults.object(forKey: lastCheckKey) as? Date,
           Date().timeIntervalSince(last) < refreshInterval {
            return
        }
        Task.detached(priority: .utility) { [weak self] in
            await self?.refresh()
        }
    }

    private func refresh() async {
        let base = BusConfiguration.indexBaseURL
        do {
            let (versionData, response) = try await session.data(from: base.appendingPathComponent("version.json"))
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return }
            BusConfiguration.defaults.set(Date(), forKey: lastCheckKey)

            let current = (try? Data(contentsOf: cachedURL("version.json")))
                ?? bundledURL("version.json").flatMap { try? Data(contentsOf: $0) }
            if let current, Self.versionKey(current) == Self.versionKey(versionData) { return }

            async let stopsResult = session.data(from: base.appendingPathComponent("stops.json"))
            async let routesResult = session.data(from: base.appendingPathComponent("routes.json"))
            let (stopsData, stopsResponse) = try await stopsResult
            let (routesData, routesResponse) = try await routesResult
            guard (stopsResponse as? HTTPURLResponse)?.statusCode == 200,
                  (routesResponse as? HTTPURLResponse)?.statusCode == 200 else { return }

            // Only keep files that parse, so a bad publish can't break the app
            let parsed = try Self.parse(stopsData: stopsData, routesData: routesData)
            #if os(iOS)
            // The streets between stops, for the iPhone's stops map. The app copes with
            // older ones or none, so they never hold up the rest.
            if let (shapesData, shapesResponse) = try? await session.data(from: base.appendingPathComponent("shapes.json")),
               (shapesResponse as? HTTPURLResponse)?.statusCode == 200 {
                try? shapesData.write(to: cachedURL("shapes.json"), options: .atomic)
            }
            #endif
            try stopsData.write(to: cachedURL("stops.json"), options: .atomic)
            try routesData.write(to: cachedURL("routes.json"), options: .atomic)
            try versionData.write(to: cachedURL("version.json"), options: .atomic)
            await MainActor.run { self.apply(parsed) }
        } catch {
            print("StopIndex: refresh failed: \(error)")
        }
    }

    /// What identifies an index: its feed versions and build time
    private static func versionKey(_ data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let feeds = (object["feeds"] as? [String: String])?.sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value)" }.joined(separator: ",") ?? ""
        return "\(object["schema"] ?? "")|\(feeds)|\(object["built"] ?? "")"
    }
}

// MARK: - Mixed JSON rows

/// One cell of a stops.json row: a string, a number or a list of strings
enum JSONValue: Decodable {
    case string(String)
    case number(Double)
    case strings([String])
    case null

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else if let d = try? c.decode(Double.self) { self = .number(d) }
        else if let a = try? c.decode([String].self) { self = .strings(a) }
        else { self = .null }
    }

    var string: String? {
        switch self {
        case .string(let s): return s
        case .number(let d): return String(Int(d))
        default: return nil
        }
    }

    var double: Double? {
        switch self {
        case .number(let d): return d
        case .string(let s): return Double(s)
        default: return nil
        }
    }

    var strings: [String]? {
        if case .strings(let a) = self { return a }
        return nil
    }
}
