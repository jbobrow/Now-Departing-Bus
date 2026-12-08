//
//  ArrivalGroup.swift
//  Now Departing Bus
//
//  The buses of one route going one way from one stop: a row on Nearby,
//  a favorite, a countdown screen.
//

import Foundation

struct ArrivalGroup: Identifiable, Hashable {
    let stopCode: String
    let routeID: String
    let direction: Int?
    /// Soonest first
    let arrivals: [Arrival]

    var id: String { "\(stopCode)|\(routeID)|\(direction.map(String.init) ?? "-")" }

    var first: Arrival? { arrivals.first }

    /// The next bus's destination, which can differ trip to trip (short turns)
    var headsign: String { first?.displayHeadsign ?? "" }

    /// One group per route and direction, live buses first, then by time
    static func group(_ arrivals: [Arrival], at stopCode: String) -> [ArrivalGroup] {
        let sorted = arrivals.sorted { ($0.time ?? .distantFuture) < ($1.time ?? .distantFuture) }
        var order: [String] = []
        var buckets: [String: [Arrival]] = [:]
        for arrival in sorted {
            let key = "\(arrival.route)|\(arrival.direction.map(String.init) ?? "-")"
            if buckets[key] == nil { order.append(key) }
            buckets[key, default: []].append(arrival)
        }
        return order.compactMap { key in
            guard let list = buckets[key], let first = list.first else { return nil }
            return ArrivalGroup(stopCode: stopCode, routeID: first.route, direction: first.direction,
                                arrivals: liveFirst(list))
        }
        .sorted { a, b in
            // Live buses before scheduled-only ones, then by time
            let aLive = a.first?.expected != nil, bLive = b.first?.expected != nil
            if aLive != bLive { return aLive }
            return (a.first?.time ?? .distantFuture) < (b.first?.time ?? .distantFuture)
        }
    }

    /// Live predictions only, so a schedule-only bus doesn't sit among them;
    /// the schedule when there's no live bus at all
    static func liveFirst(_ arrivals: [Arrival]) -> [Arrival] {
        let live = arrivals.filter { $0.expected != nil }
        return live.isEmpty ? arrivals : live
    }

    /// Two of the next few buses within two minutes of each other: they've
    /// bunched, and the wait after them will be long
    var isBunched: Bool {
        ArrivalGroup.isBunched(arrivals)
    }

    static func isBunched(_ arrivals: [Arrival], within seconds: TimeInterval = 120) -> Bool {
        let times = arrivals.compactMap(\.expected).prefix(3)
        return zip(times, times.dropFirst()).contains { abs($1.timeIntervalSince($0)) <= seconds }
    }
}
