//
//  RideTracker.swift
//  Now Departing Bus
//
//  Riding mode: on the bus, counting the stops to yours with the phone's own
//  location. Your position is matched along the route's stops in order, only
//  ever forwards, so GPS wobble near a stop can't make the count go back up.
//  One stop before yours you get a time-sensitive notification; at yours the
//  ride ends. While you ride, Bus Time is asked every 30 seconds when your bus
//  reaches your stop, for the ride screen's arrival time. Location runs in the background through a background activity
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
        /// From where you got on to the end of the line, in order
        let line: [BusStop]
        /// Where you get off, as an index into `line`
        var destinationIndex: Int
        /// The furthest stop reached: 0 is where you got on
        var reached = 0
        let startedAt = Date()
        var notified = false
        /// Distance along the line to each stop, and to the bus's last known place, in metres
        var along: [Double] = []
        var position: Double = 0
        /// The bus you're on, once Bus Time has matched it
        var vehicle: String?
        /// When Bus Time expects the bus at your stop, and when it said so
        var eta: Date?
        var etaUpdated: Date?

        init(routeID: String, routeType: RouteType?, direction: Int, headsign: String,
             line: [BusStop], destinationIndex: Int, reached: Int = 0, vehicle: String? = nil) {
            self.routeID = routeID
            self.routeType = routeType
            self.direction = direction
            self.headsign = headsign
            self.line = line
            self.destinationIndex = destinationIndex
            self.reached = reached
            self.vehicle = vehicle
            along = [0]
            for i in line.indices.dropFirst() {
                along.append(along[i - 1] + line[i - 1].location.distance(from: line[i].location))
            }
            position = along[reached]
        }

        /// A ride that ends at the last of `stops`
        init(routeID: String, routeType: RouteType?, direction: Int, headsign: String,
             stops: [BusStop], reached: Int = 0) {
            self.init(routeID: routeID, routeType: routeType, direction: direction, headsign: headsign,
                      line: stops, destinationIndex: stops.count - 1, reached: reached)
        }

        /// From where you got on to where you get off
        var stops: [BusStop] { Array(line[0...destinationIndex]) }
        var destination: BusStop { line[destinationIndex] }
        var stopsLeft: Int { destinationIndex - reached }
        var nextStop: BusStop? { reached < destinationIndex ? line[reached + 1] : nil }
        /// Rides to the end of the line until you pick a stop
        var isToEndOfLine: Bool { destinationIndex == line.count - 1 }

        /// When the bus should reach a stop: Bus Time's time for yours, shared out
        /// over the stops before it by distance
        func eta(at index: Int, now: Date = Date()) -> Date? {
            guard let eta, index > reached, index <= destinationIndex, along.count == line.count else { return nil }
            if index == destinationIndex { return eta }
            let left = along[destinationIndex] - position
            guard left > 0 else { return nil }
            let share = max(0, min(1, (along[index] - position) / left))
            return now.addingTimeInterval(max(0, eta.timeIntervalSince(now)) * share)
        }

        static func == (a: Ride, b: Ride) -> Bool {
            a.routeID == b.routeID && a.direction == b.direction && a.reached == b.reached
                && a.destinationIndex == b.destinationIndex && a.line.map(\.code) == b.line.map(\.code)
                && a.notified == b.notified && a.eta == b.eta && a.vehicle == b.vehicle
        }
    }

    @Published private(set) var ride: Ride?
    /// The ride that just reached your stop, so the ride screen can say so before it closes
    @Published private(set) var arrived: Ride?
    /// The full ride screen is up. It opens when a ride starts, and the bar over the tabs brings it back.
    @Published var showsRideScreen = false

    private let manager = CLLocationManager()
    private var session: CLBackgroundActivitySession?
    private var activity: Activity<BusActivityAttributes>?
    private var timeout: Task<Void, Never>?
    private var watcher: Task<Void, Never>?
    private var etaLoop: Task<Void, Never>?
    /// Last time a stop was reached, and since when good fixes have been off the route
    private var progressAt = Date()
    private var offRouteSince: Date?
    /// No good fix yet: the first one may match anywhere along the line, so a ride
    /// started a few stops late still finds its place
    private var located = false

    static let maxDuration: TimeInterval = 90 * 60
    /// No new stop for this long, or off the route for this long, and the ride ends
    static let noProgress: TimeInterval = 12 * 60
    static let offRouteFor: TimeInterval = 3 * 60
    /// How close counts as at a stop, and how far a fix may sit off the route
    static let atStop: CLLocationDistance = 60
    static let offRoute: CLLocationDistance = 150
    /// How often to ask Bus Time when the bus will reach your stop
    static let etaInterval: TimeInterval = 30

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

    /// Where a ride from `boarding` would get off by default: the last stop used on
    /// this route and direction when it's still ahead, otherwise nil (the end of the line)
    static func defaultDestination(route: BusRoute, direction: RouteDirection, from boarding: String) -> String? {
        guard let last = lastDestination(routeID: route.id, direction: direction.id),
              let first = direction.stops.firstIndex(of: boarding),
              let index = direction.stops.lastIndex(of: last), index > first else { return nil }
        return last
    }

    // MARK: - Starting and ending

    /// Start riding from one stop to a later one on the same direction of a route. With no
    /// destination the ride runs to the end of the line until you pick a stop on the ride screen.
    func start(route: BusRoute, direction: RouteDirection, from boarding: String, to destination: String?,
               vehicle: String? = nil) {
        // Only from the app on screen. A ride turns on location in the background, and that has
        // to begin with something you can see: never with the app out of sight (the Ride this
        // bus countdown finishing in your pocket, say).
        guard UIApplication.shared.applicationState == .active else { return }
        let index = StopIndex.shared
        guard let first = direction.stops.firstIndex(of: boarding), first < direction.stops.count - 1 else { return }
        let line = direction.stops[first...].compactMap { index.stop($0) }
        guard line.count >= 2 else { return }
        let destinationIndex = destination.flatMap { code in
            line.lastIndex(where: { $0.code == code }).flatMap { $0 > 0 ? $0 : nil }
        } ?? line.count - 1

        end()
        BusActivityManager.shared.stop()
        if destination != nil {
            BusConfiguration.defaults.set(line[destinationIndex].code, forKey: Self.destinationKey(route.id, direction.id))
        }

        let ride = Ride(routeID: route.id, routeType: route.type, direction: direction.id,
                        headsign: direction.displayHeadsign, line: line, destinationIndex: destinationIndex,
                        vehicle: vehicle)
        self.ride = ride
        arrived = nil
        showsRideScreen = true
        progressAt = Date()
        offRouteSince = nil
        located = false

        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }

        // Keep getting location with the app in the background
        session = CLBackgroundActivitySession()
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        setAccuracy(for: ride)
        manager.startUpdatingLocation()

        startActivity(for: ride)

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

        // And keep the time to your stop fresh
        etaLoop?.cancel()
        etaLoop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refreshETA()
                try? await Task.sleep(nanoseconds: UInt64(Self.etaInterval * 1_000_000_000))
            }
        }
    }

    /// Get off somewhere else: any stop still ahead. The Live Activity names the
    /// destination, which can't change, so it starts over with the new one.
    func changeDestination(to code: String) {
        guard var ride, let index = ride.line.lastIndex(where: { $0.code == code }),
              index > ride.reached, index != ride.destinationIndex else { return }
        ride.destinationIndex = index
        ride.notified = false
        ride.eta = nil
        ride.etaUpdated = nil
        BusConfiguration.defaults.set(code, forKey: Self.destinationKey(ride.routeID, ride.direction))
        self.ride = ride
        setAccuracy(for: ride)
        if ride.stopsLeft == 1 {
            self.ride?.notified = true
            notifyGetOff(at: ride.destination)
        }

        let old = activity
        watcher?.cancel()
        watcher = nil
        activity = nil
        Task { await old?.end(nil, dismissalPolicy: .immediate) }
        startActivity(for: self.ride ?? ride)
        Task { await refreshETA() }
    }

    private func startActivity(for ride: Ride) {
        let attributes = BusActivityAttributes(
            routeID: ride.routeID,
            routeType: ride.routeType?.rawValue,
            headsign: ride.headsign,
            stopName: ride.line[0].name,
            stopCode: ride.line[0].code,
            direction: ride.direction,
            destinationName: ride.isToEndOfLine ? "End of the line" : ride.destination.name,
            destinationCode: ride.destination.code
        )
        activity = try? Activity.request(
            attributes: attributes,
            content: ActivityContent(state: state(for: ride), staleDate: nil),
            pushType: nil
        )
        if let activity { watch(activity) }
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
        etaLoop?.cancel()
        etaLoop = nil
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        session?.invalidate()
        session = nil
        ride = nil
        if finalState == nil { showsRideScreen = false }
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

    /// Close the ride screen after "You're here"
    func dismissArrival() {
        arrived = nil
        showsRideScreen = false
    }

    // MARK: - Time to your stop

    /// Ask Bus Time when your bus reaches your stop. It knows the bus by its number once
    /// matched; until then, the bus as many stops back from your stop as you have left.
    func refreshETA() async {
        guard let asked = ride, asked.stopsLeft > 0 else { return }
        guard let result = try? await BusTimeService.shared.arrivals(at: asked.destination.code, routes: [asked.routeID]),
              var ride, ride.destination.code == asked.destination.code else { return }
        let live = result.arrivals.filter {
            $0.route == ride.routeID && ($0.direction == nil || $0.direction == ride.direction)
                && $0.expected != nil
        }
        let mine: Arrival?
        if let vehicle = ride.vehicle, let match = live.first(where: { $0.vehicle == vehicle }) {
            mine = match
        } else {
            let close = live.compactMap { arrival -> (Arrival, Int)? in
                guard let away = arrival.stopsAway else { return nil }
                return (arrival, abs(away - ride.stopsLeft))
            }
            mine = close.filter { $0.1 <= 1 }.min(by: { $0.1 < $1.1 })?.0
        }
        guard let mine, let expected = mine.expected else { return }
        ride.vehicle = mine.vehicle ?? ride.vehicle
        ride.eta = expected
        ride.etaUpdated = Date()
        self.ride = ride
        if let activity {
            let next = state(for: ride)
            Task { await activity.update(ActivityContent(state: next, staleDate: nil)) }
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

    /// How far along the route a fix is, or nil when it's nowhere near the stops ahead.
    /// The first fix may land anywhere up to your stop; after that, the next few stops.
    private func distanceAlong(_ location: CLLocation, ride: Ride) -> Double? {
        let stops = ride.line, along = ride.along
        var best: (offset: Double, along: Double)?
        let end = located ? min(ride.reached + 4, ride.destinationIndex) : ride.destinationIndex
        guard ride.reached < end else { return nil }
        for i in ride.reached..<end {
            let a = stops[i].location, b = stops[i + 1].location
            // Project onto the segment on a local flat grid: fine over a few hundred metres
            let (bx, by) = Self.offset(from: a, to: b)
            let (px, py) = Self.offset(from: a, to: location)
            let length2 = bx * bx + by * by
            let t = length2 > 0 ? max(0, min(1, (px * bx + py * by) / length2)) : 0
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
        guard let position = distanceAlong(location, ride: ride) else {
            if offRouteSince == nil { offRouteSince = Date() }
            return
        }
        offRouteSince = nil
        located = true
        ride.position = max(ride.position, position)

        // The furthest stop within reach of where you are, never going back
        var reached = ride.reached
        while reached < ride.destinationIndex, ride.along[reached + 1] <= position + Self.atStop {
            reached += 1
        }
        guard reached != ride.reached else {
            self.ride = ride
            return
        }
        ride.reached = reached
        progressAt = Date()

        if ride.stopsLeft == 0 {
            let last = state(for: ride, phase: .arrived)
            arrived = ride
            end(finalState: last)
            Haptics.arrived()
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
            stopsTotal: ride.destinationIndex,
            nextStop: ride.nextStop?.name,
            eta: ride.eta,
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
