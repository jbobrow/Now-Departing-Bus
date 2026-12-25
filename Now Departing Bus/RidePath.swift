//
//  RidePath.swift
//  Now Departing Bus
//
//  The road a ride follows, measured: how far along it each stop is, and how far
//  along it you are. Straight lines between stops won't do for this, since an
//  express bus can be kilometres from one for most of the ride.
//

import Foundation
import CoreLocation

struct RidePath {
    /// Distance along the road to each stop, in metres
    let toStop: [Double]
    private let legs: [RouteShapes.Leg]
    /// Distance along the road to each point of each leg
    private let toPoint: [[Double]]

    /// Where a route runs back along the same street, one fix fits two places on it.
    /// The first within this many metres of the best fit wins, so you don't skip ahead.
    private static let sameFit: Double = 20
    /// How far behind the last known place still counts as here, for GPS wobble
    private static let wobble: Double = 50

    init(legs: [RouteShapes.Leg]) {
        self.legs = legs
        var total = 0.0
        var toStop = [0.0], toPoint: [[Double]] = []
        for leg in legs {
            var distances = [total]
            for (a, b) in zip(leg, leg.dropFirst()) {
                let (x, y) = Self.offset(from: a, to: b)
                total += (x * x + y * y).squareRoot()
                distances.append(total)
            }
            toPoint.append(distances)
            toStop.append(total)
        }
        self.toStop = toStop
        self.toPoint = toPoint
    }

    /// Straight from stop to stop, until the streets are read
    init(line: [BusStop]) {
        self.init(legs: zip(line, line.dropFirst()).map { [$0.coordinate, $1.coordinate] })
    }

    /// How far along the road a place is, looking only between two stops, or nil
    /// when it's more than `reach` metres from that stretch
    func distance(to place: CLLocationCoordinate2D, from first: Int, to last: Int,
                  after position: Double, within reach: Double) -> Double? {
        guard first >= 0, first < last, last <= legs.count else { return nil }
        // Every place where the road stops getting nearer and starts getting further away
        var nearest: [(offset: Double, along: Double)] = []
        var approaching: (offset: Double, along: Double)?
        for l in first..<last {
            for i in legs[l].indices.dropLast() {
                let (bx, by) = Self.offset(from: legs[l][i], to: legs[l][i + 1])
                let (px, py) = Self.offset(from: legs[l][i], to: place)
                let length2 = bx * bx + by * by
                guard length2 > 0 else { continue }
                let t = (px * bx + py * by) / length2
                let clamped = max(0, min(1, t))
                let dx = px - clamped * bx, dy = py - clamped * by
                let here = (offset: (dx * dx + dy * dy).squareRoot(),
                            along: toPoint[l][i] + clamped * (toPoint[l][i + 1] - toPoint[l][i]))
                if t <= 0 {
                    // Moving away from the start: the corner behind was the nearest, or this is the first piece
                    if approaching != nil || nearest.isEmpty { nearest.append(here) }
                    approaching = nil
                } else if t < 1 {
                    nearest.append(here)
                    approaching = nil
                } else {
                    approaching = here
                }
            }
        }
        if let approaching { nearest.append(approaching) }
        guard let best = nearest.map(\.offset).min(), best <= reach else { return nil }
        let fits = nearest.filter { $0.offset <= min(best + Self.sameFit, reach) }.map(\.along)
        return fits.first { $0 >= position - Self.wobble } ?? fits.last
    }

    /// East and north metres from one point to another, on a flat grid: fine over a few kilometres
    private static func offset(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) -> (Double, Double) {
        let metresPerDegree = 111_320.0
        return ((b.longitude - a.longitude) * metresPerDegree * cos(a.latitude * .pi / 180),
                (b.latitude - a.latitude) * metresPerDegree)
    }
}
