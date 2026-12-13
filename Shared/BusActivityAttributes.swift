//
//  BusActivityAttributes.swift
//  Now Departing Bus
//
//  What the Live Activity shows, shared by the app (which starts and updates
//  it) and the widget extension (which draws it). One shape covers both
//  waiting for a bus at a stop and riding one to a stop.
//

#if os(iOS)
import ActivityKit
import Foundation

struct BusActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        enum Phase: String, Codable {
            /// At the stop, the bus on its way
            case waiting
            /// The followed bus has left the stop
            case departed
            /// On the bus, counting stops to the destination
            case riding
            /// One stop to go
            case getOffNext
            /// At the destination
            case arrived
        }

        var phase: Phase
        /// Waiting: when the next buses reach the stop, soonest first
        var arrivals: [Date] = []
        /// Waiting: how far back the next bus is
        var stopsAway: Int?
        /// Waiting: the most stops away seen since following, so the bar fills as it comes
        var stopsAwayStart: Int?
        /// Waiting: Bus Time's number for the bus being followed, so an app that was
        /// quit and relaunched still knows which bus to watch for at the stop
        var vehicle: String?
        /// Waiting: `Occupancy` raw value of the next bus
        var occupancy: String?
        /// Riding: stops still to go, and from boarding to destination
        var stopsLeft: Int?
        var stopsTotal: Int?
        /// Riding: the next stop the bus reaches
        var nextStop: String?
        /// Riding: when Bus Time expects the bus at your stop, once it has matched your bus
        var eta: Date?
        var updated: Date
        /// When following or riding began, so a relaunched app knows how long it has run
        var started: Date?

        /// How far along the bar is, 0 to 1
        var progress: Double {
            switch phase {
            case .waiting:
                guard let away = stopsAway, let start = stopsAwayStart, start > 0 else { return 0 }
                return min(1, max(0, 1 - Double(away) / Double(start)))
            case .departed, .arrived:
                return 1
            case .riding, .getOffNext:
                guard let left = stopsLeft, let total = stopsTotal, total > 0 else { return 0 }
                return min(1, max(0, Double(total - left) / Double(total)))
            }
        }
    }

    var routeID: String
    /// `RouteType` raw value, for the tile's colour and tag
    var routeType: String?
    /// "East Harlem 125 St"
    var headsign: String
    /// Waiting: the stop. Riding: where you got on.
    var stopName: String
    var stopCode: String
    var direction: Int?
    /// Riding only: where you're getting off
    var destinationName: String?
    var destinationCode: String?

    var isRide: Bool { destinationCode != nil }

    /// Opens the countdown for this bus at this stop
    var url: URL? {
        var parts = URLComponents()
        parts.scheme = "nowdepartingbus"
        parts.host = "favorite"
        parts.queryItems = [
            URLQueryItem(name: "stop", value: stopCode),
            URLQueryItem(name: "route", value: routeID),
            URLQueryItem(name: "direction", value: direction.map(String.init)),
        ].filter { $0.value != nil }
        return parts.url
    }
}
#endif
