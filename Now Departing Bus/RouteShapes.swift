//
//  RouteShapes.swift
//  Now Departing Bus
//
//  The streets each route takes, from shapes.json in the weekly index: the road
//  from each stop to the next. The stops map draws them and a ride follows them,
//  so they're read the first time either needs them. StopIndex downloads a new copy with the rest.
//

import Foundation
import CoreLocation

@MainActor
final class RouteShapes: ObservableObject {
    static let shared = RouteShapes()

    /// The road between a stop and the next, both ends included
    typealias Leg = [CLLocationCoordinate2D]

    /// Reading has finished, whether or not it found anything
    @Published private(set) var isLoaded = false
    /// Route -> direction -> one encoded polyline per pair of stops, in order
    private var shapes: [String: [String: [String]]] = [:]
    private var loading: Task<Void, Never>?

    /// A road whose ends are further than this from its stops is from another version of the route
    private static let endReach: CLLocationDistance = 200

    func loadIfNeeded() async {
        guard !isLoaded else { return }
        // Anyone who asks while it's being read waits for the same read
        let task = loading ?? Task {
            shapes = await Task.detached(priority: .userInitiated) { Self.read() }.value
            isLoaded = true
        }
        loading = task
        await task.value
    }

    private struct ShapesFile: Decodable {
        let shapes: [String: [String: [String]]]
    }

    /// The downloaded copy when there's one that reads, else the bundled one
    nonisolated private static func read() -> [String: [String: [String]]] {
        let cached = BusConfiguration.cacheDirectory.appendingPathComponent("shapes.json")
        let bundled = Bundle.main.url(forResource: "shapes", withExtension: "json")
        for url in [cached, bundled].compactMap({ $0 }) {
            if let data = try? Data(contentsOf: url), let file = try? JSONDecoder().decode(ShapesFile.self, from: data) {
                return file.shapes
            }
        }
        return [:]
    }

    /// The road from each stop of `line` to the next. `line` runs to the end of the
    /// direction. Where there's no road for a pair of stops, it's a straight line.
    func legs(routeID: String, direction: Int, line: [BusStop]) -> [Leg] {
        let roads = shapes[routeID]?[String(direction)] ?? []
        // Both end at the last stop, so count back from there to where you got on
        let skipped = roads.count - (line.count - 1)
        return line.indices.dropLast().map { i in
            let a = line[i], b = line[i + 1]
            if roads.indices.contains(i + skipped) {
                let road = Self.decode(roads[i + skipped])
                if let first = road.first, let last = road.last, road.count > 1,
                   Self.metres(first, a.coordinate) < Self.endReach, Self.metres(last, b.coordinate) < Self.endReach {
                    return road
                }
            }
            return [a.coordinate, b.coordinate]
        }
    }

    /// The place a share of the way along a leg, from 0 to 1
    static func point(along leg: Leg, at share: Double) -> CLLocationCoordinate2D? {
        guard let first = leg.first else { return nil }
        let lengths = zip(leg, leg.dropFirst()).map { metres($0, $1) }
        var left = lengths.reduce(0, +) * max(0, min(1, share))
        for (i, length) in lengths.enumerated() where length > 0 {
            if left <= length {
                let a = leg[i], b = leg[i + 1], t = left / length
                return CLLocationCoordinate2D(latitude: a.latitude + t * (b.latitude - a.latitude),
                                              longitude: a.longitude + t * (b.longitude - a.longitude))
            }
            left -= length
        }
        return leg.last ?? first
    }

    private static func metres(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> CLLocationDistance {
        CLLocation(latitude: a.latitude, longitude: a.longitude)
            .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
    }

    /// Google's encoded polyline format, to five decimal places. Empty if it's cut short.
    private static func decode(_ text: String) -> Leg {
        var result: Leg = []
        var latitude = 0, longitude = 0
        var bytes = text.utf8.makeIterator()

        func next() -> Int? {
            var value = 0, shift = 0
            while let byte = bytes.next() {
                let bits = Int(byte) - 63
                guard bits >= 0, shift < 32 else { return nil }
                value |= (bits & 0x1F) << shift
                shift += 5
                if bits < 0x20 { return value & 1 == 1 ? ~(value >> 1) : value >> 1 }
            }
            return nil
        }

        while let dLat = next() {
            guard let dLon = next() else { return [] }
            latitude += dLat
            longitude += dLon
            result.append(CLLocationCoordinate2D(latitude: Double(latitude) / 1e5, longitude: Double(longitude) / 1e5))
        }
        return result
    }
}
