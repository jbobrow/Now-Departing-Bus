//
//  RideTracker.swift
//  Now Departing Bus
//
//  Riding mode: on the bus, counting the stops to yours with the phone's own
//  location. Your position is matched along the route's stops in order, only
//  ever forwards, so GPS wobble near a stop can't make the count go back up.
//  One stop before yours you get a time-sensitive notification; at yours the
//  ride ends. Location runs in the background through a background activity
//  session, so only When In Use permission is needed, and iOS shows the blue
//  location indicator while it runs.
//
//  Location must never outlive the ride. The ride ends, and location with it,
//  when you tap End (in the app or on the Live Activity), swipe the activity
//  away, wander off the route for a few minutes, go 12 minutes without
//  reaching a stop, or after 90 minutes. A relaunch clears any leftovers.
//

import ActivityKit
import CoreLocation
import UIKit
import UserNotifications

@MainActor
final class RideTracker: NSObject, ObservableObject {
    static let shared = RideTracker()

    typealias State = BusActivityAttributes.ContentState

    struct Ride: Equatable {
        let routeID: String
        let routeType: RouteType?
        let direction: Int
        let headsign: String
        /// From where you got on to where you get off, in order
        let stops: [BusStop]
        /// The furthest stop reached: 0 is where you got on
        var reached = 0
        let startedAt = Date()
        var notified = false

        var destination: BusStop { stops[stops.count - 1] }
        var stopsLeft: Int { stops.count - 1 - reached }
        var nextStop: BusStop? { reached + 1 < stops.count ? stops[reached + 1] : nil }

        static func == (a: Ride, b: Ride) -> Bool {
            a.routeID == b.routeID && a.direction == b.direction && a.reached == b.reached
                && a.stops.map(\.code) == b.stops.map(\.code) && a.notified == b.notified
        }
    }

    @Published private(set) var ride: Ride?

    private let manager = CLLocationManager()
    private var session: CLBackgroundActivitySession?
    private var activity: Activity<BusActivityAttributes>?
    private var timeout: Task<Void, Never>?
    private var watcher: Task<Void, Never>?
    /// Last time a stop was reached, and since when good fixes have been off the route
    private var progressAt = Date()
    private var offRouteSince: Date?
    /// Distance along the route to each stop, in metres
    private var along: [Double] = []

    static let maxDuration: TimeInterval = 90 * 60
    /// No new stop for this long, or off the route for this long, and the ride ends
    static let noProgress: TimeInterval = 12 * 60
    static let offRouteFor: TimeInterval = 3 * 60
    /// How close counts as at a stop, and how far a fix may sit off the route
    static let atStop: CLLocationDistance = 60
    static let offRoute: CLLocationDistance = 150

    private override init() {
        super.init()
        manager.delegate = self
        manager.activityType = .otherNavigation
        manager.pausesLocationUpdatesAutomatically = false
        UNUserNotificationCenter.current().delegate = self
        // A ride can't carry on after the app was quit: make sure location is off and clear
        // its activity. This runs on every launch, including one iOS makes in the background.
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        let orphans = Activity<BusActivityAttributes>.activities.filter { $0.attributes.isRide }
        Task { for activity in orphans { await activity.end(nil, dismissalPolicy: .immediate) } }
    }

    var isRiding: Bool { ride != nil }

    func isRiding(routeID: String, direction: Int?) -> Bool {
        guard let ride else { return false }
        return ride.routeID == routeID && (direction == nil || ride.direction == direction)
    }

    // MARK: - Last destination per route

    private static func destinationKey(_ routeID: String, _ direction: Int) -> String {
        "ride.destination.\(routeID).\(direction)"
    }

    static func lastDestination(routeID: String, direction: Int) -> String? {
        BusConfiguration.defaults.string(forKey: destinationKey(routeID, direction))
    }

    // MARK: - Starting and ending

    /// Start riding from one stop to a later one on the same direction of a route
    func start(route: BusRoute, direction: RouteDirection, from boarding: String, to destination: String) {
        let index = StopIndex.shared
        guard let first = direction.stops.firstIndex(of: boarding),
              let last = direction.stops.lastIndex(of: destination), last > first else { return }
        let stops = direction.stops[first...last].compactMap { index.stop($0) }
        guard stops.count == last - first + 1 else { return }

        end()
        BusActivityManager.shared.stop()
        BusConfiguration.defaults.set(destination, forKey: Self.destinationKey(route.id, direction.id))

        along = [0]
        for i in 1..<stops.count {
            along.append(along[i - 1] + stops[i - 1].location.distance(from: stops[i].location))
        }
        let ride = Ride(routeID: route.id, routeType: route.type, direction: direction.id,
                        headsign: direction.displayHeadsign, stops: stops)
        self.ride = ride
        progressAt = Date()
        offRouteSince = nil

        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }

        // Keep getting location with the app in the background
        session = CLBackgroundActivitySession()
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        setAccuracy(for: ride)
        manager.startUpdatingLocation()

        let attributes = BusActivityAttributes(
            routeID: route.id,
            routeType: route.type.rawValue,
            headsign: direction.displayHeadsign,
            stopName: stops[0].name,
            stopCode: stops[0].code,
            direction: direction.id,
            destinationName: ride.destination.name,
            destinationCode: ride.destination.code
        )
        activity = try? Activity.request(
            attributes: attributes,
            content: ActivityContent(state: state(for: ride), staleDate: nil),
            pushType: nil
        )
        if let activity { watch(activity) }

        // Check once a minute that the ride is still going somewhere
        timeout?.cancel()
        timeout = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 60 * 1_000_000_000)
                guard !Task.isCancelled, let self, let ride = self.ride else { return }
                let now = Date()
                if now.timeIntervalSince(ride.startedAt) > Self.maxDuration
                    || now.timeIntervalSince(self.progressAt) > Self.noProgress
                    || self.offRouteSince.map({ now.timeIntervalSince($0) > Self.offRouteFor }) == true {
                    self.end()
                    return
                }
            }
        }
    }

    /// Ending the activity from outside the app (End, or a swipe) ends the ride
    private func watch(_ activity: Activity<BusActivityAttributes>) {
        watcher?.cancel()
        watcher = Task { [weak self] in
            for await state in activity.activityStateUpdates {
                guard state == .ended || state == .dismissed else { continue }
                guard let self, self.activity?.id == activity.id else { return }
                self.activity = nil
                self.end()
                return
            }
        }
    }

    /// Stop tracking. With a last state, the activity shows it for a couple of minutes.
    func end(finalState: State? = nil) {
        timeout?.cancel()
        timeout = nil
        watcher?.cancel()
        watcher = nil
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        session?.invalidate()
        session = nil
        ride = nil
        let ending = Activity<BusActivityAttributes>.activities.filter { $0.attributes.isRide }
        activity = nil
        Task {
            for activity in ending {
                if let finalState {
                    await activity.end(ActivityContent(state: finalState, staleDate: nil),
                                       dismissalPolicy: .after(Date().addingTimeInterval(30)))
                } else {
                    await activity.end(nil, dismissalPolicy: .immediate)
                }
            }
        }
    }

    // MARK: - Following along

    /// Coarse while far, which saves battery; full accuracy for the last two stops
    private func setAccuracy(for ride: Ride) {
        if ride.stopsLeft <= 2 {
            manager.desiredAccuracy = kCLLocationAccuracyBest
            manager.distanceFilter = kCLDistanceFilterNone
        } else {
            manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
            manager.distanceFilter = 40
        }
    }

    /// How far along the route a fix is, or nil when it's nowhere near the next few stops
    private func distanceAlong(_ location: CLLocation, from reached: Int, stops: [BusStop]) -> Double? {
        var best: (offset: Double, along: Double)?
        let end = min(reached + 4, stops.count - 1)
        guard reached < end else { return nil }
        for i in reached..<end {
            let a = stops[i].location, b = stops[i + 1].location
            // Project onto the segment on a local flat grid: fine over a few hundred metres
            let ax = 0.0, ay = 0.0
            let (bx, by) = Self.offset(from: a, to: b)
            let (px, py) = Self.offset(from: a, to: location)
            let length2 = bx * bx + by * by
            let t = length2 > 0 ? max(0, min(1, ((px - ax) * bx + (py - ay) * by) / length2)) : 0
            let dx = px - t * bx, dy = py - t * by
            let offset = (dx * dx + dy * dy).squareRoot()
            if best == nil || offset < best!.offset {
                best = (offset, along[i] + t * (along[i + 1] - along[i]))
            }
        }
        guard let best, best.offset <= Self.offRoute else { return nil }
        return best.along
    }

    /// East and north metres from one point to another
    private static func offset(from a: CLLocation, to b: CLLocation) -> (Double, Double) {
        let metresPerDegree = 111_320.0
        let x = (b.coordinate.longitude - a.coordinate.longitude) * metresPerDegree * cos(a.coordinate.latitude * .pi / 180)
        let y = (b.coordinate.latitude - a.coordinate.latitude) * metresPerDegree
        return (x, y)
    }

    fileprivate func process(_ location: CLLocation) {
        guard var ride, location.horizontalAccuracy >= 0, location.horizontalAccuracy < 100 else { return }
        guard let position = distanceAlong(location, from: ride.reached, stops: ride.stops) else {
            if offRouteSince == nil { offRouteSince = Date() }
            return
        }
        offRouteSince = nil

        // The furthest stop within reach of where you are, never going back
        var reached = ride.reached
        while reached + 1 < ride.stops.count, along[reached + 1] <= position + Self.atStop {
            reached += 1
        }
        guard reached != ride.reached else { return }
        ride.reached = reached
        progressAt = Date()

        if ride.stopsLeft == 0 {
            let last = state(for: ride, phase: .arrived)
            end(finalState: last)
            Task { @MainActor in ReviewMoments.rideCompleted() }
            return
        }
        if ride.stopsLeft == 1 && !ride.notified {
            ride.notified = true
            notifyGetOff(at: ride.destination)
        }
        self.ride = ride
        setAccuracy(for: ride)
        let next = state(for: ride)
        if let activity {
            Task { await activity.update(ActivityContent(state: next, staleDate: nil)) }
        }
    }

    private func state(for ride: Ride, phase: State.Phase? = nil) -> State {
        State(
            phase: phase ?? (ride.stopsLeft <= 1 ? .getOffNext : .riding),
            stopsLeft: ride.stopsLeft,
            stopsTotal: ride.stops.count - 1,
            nextStop: ride.nextStop?.name,
            updated: Date(),
            started: ride.startedAt
        )
    }

    private func notifyGetOff(at stop: BusStop) {
        let content = UNMutableNotificationContent()
        content.title = "Get off at the next stop"
        content.body = stop.name
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        let request = UNNotificationRequest(identifier: "ride.getOff", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
        // A strong buzz too when the app is open
        let haptic = UINotificationFeedbackGenerator()
        haptic.notificationOccurred(.warning)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { haptic.notificationOccurred(.warning) }
    }
}

extension RideTracker: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in
            for location in locations { self.process(location) }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}

extension RideTracker: UNUserNotificationCenterDelegate {
    /// Show the get-off alert as a banner even with the app open
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }
}
