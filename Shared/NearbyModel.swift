//
//  NearbyModel.swift
//  Now Departing Bus
//
//  The stops within about a five-minute walk and their next buses.
//

import Foundation
import CoreLocation
import Combine

@MainActor
final class NearbyModel: ObservableObject {
    struct StopEntry: Identifiable {
        let stop: BusStop
        let meters: Double
        var groups: [ArrivalGroup] = []
        var alerts: [ServiceAlert] = []
        var loaded = false
        var failed = false

        var id: String { stop.code }
    }

    @Published private(set) var entries: [StopEntry] = []
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var isRefreshing = false

    /// Every stop tried and none answered: no connection, or Bus Time is down
    var isOffline: Bool {
        !entries.isEmpty && entries.allSatisfy { $0.loaded && $0.failed }
    }

    /// About five minutes on foot, by the same estimate WalkTime uses
    static let walkRadius: Double = 5 * 60 * 1.4 / 1.3
    /// Show at least this many stops, reaching farther when few are close
    static let minimumStops = 3
    static let maximumStops = 10
    /// The watch asks less often: its radio costs more battery than a phone's
    #if os(watchOS)
    static let refreshInterval: TimeInterval = 30
    #else
    static let refreshInterval: TimeInterval = 20
    #endif

    private var origin: CLLocation?
    private let index: StopIndex
    private let service: BusTimeService

    init(index: StopIndex = .shared, service: BusTimeService = .shared) {
        self.index = index
        self.service = service
    }

    /// Picks the stops around `location`. Small moves keep the list as it is.
    func update(location: CLLocation?) {
        guard let location, index.isLoaded else { return }
        if let origin, origin.distance(from: location) < 40, !entries.isEmpty { return }
        origin = location
        var nearby = index.nearestStops(to: location, limit: Self.maximumStops, within: Self.walkRadius)
        if nearby.count < Self.minimumStops {
            nearby = index.nearestStops(to: location, limit: Self.minimumStops + 1)
        }
        let previous = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        entries = nearby.map { item in
            var entry = previous[item.stop.code] ?? StopEntry(stop: item.stop, meters: item.meters)
            entry = StopEntry(stop: item.stop, meters: item.meters, groups: entry.groups,
                              alerts: entry.alerts, loaded: entry.loaded, failed: entry.failed)
            return entry
        }
    }

    /// Fetches every stop's arrivals at once
    func refresh() async {
        guard !entries.isEmpty else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        let codes = entries.map(\.stop.code)
        let service = self.service
        var answered = 0
        await withTaskGroup(of: (String, StopArrivals?).self) { group in
            for code in codes {
                group.addTask {
                    (code, try? await service.arrivals(at: code))
                }
            }
            for await (code, result) in group {
                // A refresh cut short (the page went away) failed nothing: leave the stops as they were
                if Task.isCancelled { return }
                guard let i = entries.firstIndex(where: { $0.stop.code == code }) else { continue }
                if let result {
                    answered += 1
                    entries[i].groups = ArrivalGroup.group(result.arrivals, at: code)
                    entries[i].alerts = result.alerts
                    entries[i].failed = false
                } else {
                    entries[i].failed = entries[i].groups.isEmpty
                }
                entries[i].loaded = true
            }
        }
        // "Updated" only when something was: offline, the age of the times on screen keeps growing
        if !Task.isCancelled, answered > 0 { lastUpdated = Date() }
    }

    /// Refreshes every `refreshInterval` until the task is cancelled (the view goes away)
    func keepRefreshing() async {
        while !Task.isCancelled {
            await refresh()
            try? await Task.sleep(nanoseconds: UInt64(Self.refreshInterval * 1_000_000_000))
        }
    }
}
