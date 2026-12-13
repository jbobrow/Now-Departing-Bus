//
//  BusActivityManager.swift
//  Now Departing Bus
//
//  Follows one bus to your stop on the Lock Screen and in the Dynamic Island.
//  Updates are local (no push): the app refetches every 20 seconds while it
//  runs, which includes the background while a ride keeps location on. In
//  between, the minutes count down on their own and turn dim once stale.
//  The activity ends once the bus reaches the stop, after 20 minutes, or
//  when you end it (the End button, or swiping it away on the Lock Screen).
//  When the bus reaches the stop, `arrived` is set so the app can offer to
//  ride it.
//

import ActivityKit
import Foundation

@MainActor
final class BusActivityManager: ObservableObject {
    static let shared = BusActivityManager()

    typealias State = BusActivityAttributes.ContentState

    /// The bus being followed, by stop, route and direction
    @Published private(set) var followed: CountdownTarget?

    /// A bus you were waiting for, just reached your stop
    struct ArrivedBus: Identifiable, Equatable {
        let target: CountdownTarget
        let vehicle: String?
        let at = Date()
        var id: Date { at }
    }

    /// Set when the followed bus reaches the stop; the app offers to ride it
    @Published var arrived: ArrivedBus?

    private var activity: Activity<BusActivityAttributes>?
    private var loop: Task<Void, Never>?
    /// Watches the activity, so ending it from outside the app stops following
    private var watcher: Task<Void, Never>?
    private var startedAt = Date()
    /// The bus being followed, once known, so its leaving the stop ends the activity
    private var vehicle: String?
    private var stopsAwayStart: Int?

    static let refreshInterval: TimeInterval = 20
    static let maxDuration: TimeInterval = 20 * 60
    /// With no fresh times for this long the activity dims its minutes
    static let staleAfter: TimeInterval = 3 * 60

    private init() {
        // Pick up an activity this app started before it was last quit
        if let running = Activity<BusActivityAttributes>.activities.first(where: {
            !$0.attributes.isRide && $0.activityState == .active
        }) {
            activity = running
            let a = running.attributes
            followed = CountdownTarget(stopCode: a.stopCode, routeID: a.routeID, direction: a.direction)
            stopsAwayStart = running.content.state.stopsAwayStart
            vehicle = running.content.state.vehicle
            startedAt = running.content.state.started ?? running.content.state.updated
            watch(running)
            if !endIfExpired() { startLoop() }
        }
    }

    /// End a follow that has run too long; the app calls this whenever it comes forward,
    /// since nothing can run while it sits in the background
    @discardableResult
    func endIfExpired() -> Bool {
        guard activity != nil, Date().timeIntervalSince(startedAt) > Self.maxDuration else { return false }
        stop()
        return true
    }

    private func watch(_ activity: Activity<BusActivityAttributes>) {
        watcher?.cancel()
        watcher = Task { [weak self] in
            for await state in activity.activityStateUpdates {
                guard state == .ended || state == .dismissed else { continue }
                guard let self, self.activity?.id == activity.id else { return }
                self.loop?.cancel()
                self.loop = nil
                self.followed = nil
                self.vehicle = nil
                self.activity = nil
                return
            }
        }
    }

    static var isAvailable: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    func isFollowing(_ target: CountdownTarget) -> Bool {
        guard let followed else { return false }
        return followed.stopCode == target.stopCode && followed.routeID == target.routeID
            && followed.direction == target.direction
    }

    /// Start following the next bus on a route at a stop
    func follow(_ target: CountdownTarget, arrivals: [Arrival], stopName: String, headsign: String,
                routeType: RouteType?) {
        stop()
        let attributes = BusActivityAttributes(
            routeID: target.routeID,
            routeType: routeType?.rawValue,
            headsign: headsign,
            stopName: stopName,
            stopCode: target.stopCode,
            direction: target.direction
        )
        startedAt = Date()
        vehicle = arrivals.first(where: { $0.expected != nil })?.vehicle
        stopsAwayStart = nil
        let state = waitingState(arrivals)
        do {
            activity = try Activity.request(
                attributes: attributes,
                content: ActivityContent(state: state, staleDate: Date().addingTimeInterval(Self.staleAfter)),
                pushType: nil
            )
            followed = target
            if let activity { watch(activity) }
            startLoop()
        } catch {
            print("Live Activity didn't start: \(error.localizedDescription)")
        }
    }

    /// Stop following and take the activity away
    func stop() {
        loop?.cancel()
        loop = nil
        watcher?.cancel()
        watcher = nil
        followed = nil
        vehicle = nil
        let ending = Activity<BusActivityAttributes>.activities.filter { !$0.attributes.isRide }
        activity = nil
        Task {
            for activity in ending { await activity.end(nil, dismissalPolicy: .immediate) }
        }
    }

    // MARK: - Updating

    private func startLoop() {
        loop?.cancel()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(Self.refreshInterval * 1_000_000_000))
                guard !Task.isCancelled else { return }
                await self?.refresh()
            }
        }
    }

    /// Fetch and update now; the countdown screen also calls this with times it already has
    func refresh() async {
        guard let target = followed else { return }
        guard let result = try? await BusTimeService.shared.arrivals(at: target.stopCode, routes: [target.routeID]),
              isFollowing(target) else { return }
        let mine = result.arrivals.filter {
            $0.route == target.routeID && (target.direction == nil || $0.direction == target.direction)
        }
        update(ArrivalGroup.liveFirst(mine.sorted { ($0.time ?? .distantFuture) < ($1.time ?? .distantFuture) }))
    }

    func update(_ arrivals: [Arrival]) {
        guard let activity else { return }
        if Date().timeIntervalSince(startedAt) > Self.maxDuration {
            stop()
            return
        }
        // The followed bus no longer listed, at the stop, or due a minute ago: it's here
        if let vehicle {
            let mine = arrivals.first(where: { $0.vehicle == vehicle })
            let due = mine?.time.map { $0 < Date().addingTimeInterval(-60) } ?? false
            if mine == nil || mine?.stopsAway == 0 || due {
                if let followed { arrived = ArrivedBus(target: followed, vehicle: vehicle) }
                finish(.departed)
                return
            }
        }
        if vehicle == nil { vehicle = arrivals.first(where: { $0.expected != nil })?.vehicle }
        let state = waitingState(arrivals)
        Task {
            await activity.update(ActivityContent(state: state, staleDate: Date().addingTimeInterval(Self.staleAfter)))
        }
    }

    private func waitingState(_ arrivals: [Arrival]) -> State {
        let first = arrivals.first
        let away = first?.expected != nil ? first?.stopsAway : nil
        if let away { stopsAwayStart = max(stopsAwayStart ?? away, away) }
        return State(
            phase: .waiting,
            arrivals: arrivals.prefix(4).compactMap(\.time),
            stopsAway: away,
            stopsAwayStart: stopsAwayStart,
            vehicle: vehicle,
            occupancy: first?.occupancy?.rawValue,
            updated: Date(),
            started: startedAt
        )
    }

    /// End with a last word on the Lock Screen that clears itself a minute later
    private func finish(_ phase: State.Phase) {
        loop?.cancel()
        loop = nil
        watcher?.cancel()
        watcher = nil
        followed = nil
        vehicle = nil
        guard let activity else { return }
        self.activity = nil
        var last = activity.content.state
        last.phase = phase
        last.updated = Date()
        Task {
            await activity.end(ActivityContent(state: last, staleDate: nil),
                               dismissalPolicy: .after(Date().addingTimeInterval(20)))
        }
    }
}
