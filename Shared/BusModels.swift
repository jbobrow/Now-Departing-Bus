//
//  BusModels.swift
//  Now Departing Bus
//
//  Stops and routes from the static index (stops.json, routes.json).
//

import Foundation
import CoreLocation

// MARK: - Stop

/// One side of one street: each direction of a route has its own stop.
struct BusStop: Identifiable, Hashable {
    /// The 6-digit code printed on the stop's sign
    let code: String
    let name: String
    let latitude: Double
    let longitude: Double
    /// The way buses travel past the stop: N, NE, E, SE, S, SW, W or NW
    let heading: String
    /// Route ids that serve it, e.g. "M15", "M15+"
    let routes: [String]
    /// The stop across the street, if there is one
    let opposite: String?

    init(code: String, name: String, latitude: Double, longitude: Double, heading: String,
         routes: [String], opposite: String?) {
        self.code = code
        // "South Ferry Term / South Ferry Term" reads once
        let parts = name.components(separatedBy: " / ")
        self.name = parts.count == 2 && parts[0] == parts[1] ? parts[0] : name
        self.latitude = latitude
        self.longitude = longitude
        self.heading = heading
        self.routes = routes
        self.opposite = opposite
    }

    var id: String { code }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var location: CLLocation {
        CLLocation(latitude: latitude, longitude: longitude)
    }

    /// The street the stop is on, e.g. "1 Av" for "1 Av / E 14 St"
    var street: String {
        name.components(separatedBy: " / ").first ?? name
    }

    /// The cross street, e.g. "E 14 St" for "1 Av / E 14 St"
    var crossStreet: String {
        let parts = name.components(separatedBy: " / ")
        return parts.count > 1 ? parts[1] : name
    }

    /// Which way buses go from here. In Manhattan, where the grid is turned
    /// about 29°, avenues read as uptown and downtown and streets as east and
    /// west; elsewhere the compass word.
    var sideLabel: String {
        let manhattan = routes.contains { $0.hasPrefix("M") }
        if manhattan {
            switch heading {
            case "N", "NE": return "Uptown"
            case "S", "SW": return "Downtown"
            case "NW", "W": return "Westbound"
            case "SE", "E": return "Eastbound"
            default: break
            }
        }
        switch heading {
        case "N": return "Northbound"
        case "NE": return "Northeastbound"
        case "E": return "Eastbound"
        case "SE": return "Southeastbound"
        case "S": return "Southbound"
        case "SW": return "Southwestbound"
        case "W": return "Westbound"
        case "NW": return "Northwestbound"
        default: return ""
        }
    }
}

// MARK: - Route

enum RouteType: String, Codable, Hashable {
    case local, limited, sbs, express, rush
}

struct RouteDirection: Codable, Hashable {
    let id: Int
    let headsign: String
    /// Stop codes in the order the bus serves them
    let stops: [String]

    /// The destination, tidied and spelled out: "Washington Heights Cloisters"
    var displayHeadsign: String {
        HeadsignFormatter.format(headsign)
    }
}

struct BusRoute: Codable, Identifiable, Hashable {
    /// The app's id, e.g. "M15", "M15+" for SBS
    let id: String
    /// Bus Time's line, e.g. "MTA NYCT_M15+"
    let lineRef: String
    /// The name riders see, e.g. "M15-SBS"
    let name: String
    let type: RouteType
    let borough: String
    let longName: String
    let via: String?
    let directions: [RouteDirection]
    /// First and last trip ("HH:MM", hours can pass 24) by day type
    let hours: [String: [String]]?

    /// The number on the badge, without the type's tag: "M15" for "M15+"
    var shortName: String {
        BusRoute.shortName(for: id)
    }

    static func shortName(for routeID: String) -> String {
        var s = routeID
        while s.hasSuffix("+") { s.removeLast() }
        return s
    }

    /// The direction that serves `stopCode`, preferring `directionID` when both do
    func direction(serving stopCode: String, preferring directionID: Int?) -> RouteDirection? {
        let serving = directions.filter { $0.stops.contains(stopCode) }
        if let directionID, let match = serving.first(where: { $0.id == directionID }) {
            return match
        }
        return serving.first ?? directions.first { $0.id == directionID }
    }

    // MARK: - Service hours

    /// Whether a trip runs between now and `window` from now, by the first
    /// and last trips in routes.json. Late trips past midnight count on the
    /// day they started. Holidays aren't known, so they follow the weekday.
    func runs(within window: TimeInterval = 3600, at date: Date = Date()) -> Bool {
        guard let hours, !hours.isEmpty else { return true }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        let startOfDay = calendar.startOfDay(for: date)
        let now = date.timeIntervalSince(startOfDay) / 60
        let end = now + window / 60

        func span(for day: Date) -> (Double, Double)? {
            let key: String
            switch calendar.component(.weekday, from: day) {
            case 1: key = "sunday"
            case 7: key = "saturday"
            default: key = "weekday"
            }
            guard let pair = hours[key], pair.count == 2,
                  let first = Self.minutes(pair[0]), let last = Self.minutes(pair[1]) else { return nil }
            return (first, last)
        }

        // Today's service, and yesterday's trips that run past midnight
        if let (first, last) = span(for: date), first <= end, last >= now { return true }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: date),
           let (first, last) = span(for: yesterday), last - 1440 >= now, first - 1440 <= end {
            return true
        }
        return false
    }

    /// "25:15" to minutes after midnight
    static func minutes(_ hhmm: String) -> Double? {
        let parts = hhmm.split(separator: ":")
        guard parts.count == 2, let h = Double(parts[0]), let m = Double(parts[1]) else { return nil }
        return h * 60 + m
    }

    /// Sorts "M2" before "M10", and "BxM1" after "Bx40"
    static func naturalOrder(_ a: BusRoute, _ b: BusRoute) -> Bool {
        a.id.localizedStandardCompare(b.id) == .orderedAscending
    }
}
