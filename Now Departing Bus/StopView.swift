//
//  StopView.swift
//  Now Departing Bus
//
//  One stop and its next buses, opened from search.
//

import SwiftUI
import CoreLocation

@MainActor
final class StopModel: ObservableObject {
    let code: String
    @Published private(set) var groups: [ArrivalGroup] = []
    @Published private(set) var alerts: [ServiceAlert] = []
    @Published private(set) var loaded = false
    @Published private(set) var failed = false
    @Published private(set) var lastUpdated: Date?

    /// Only these routes, when given (a route peek wants just its own)
    let routes: [String]

    init(code: String, routes: [String] = []) {
        self.code = code
        self.routes = routes
    }

    func refresh() async {
        do {
            let result = try await BusTimeService.shared.arrivals(at: code, routes: routes)
            groups = ArrivalGroup.group(result.arrivals, at: code)
            alerts = result.alerts
            failed = false
            lastUpdated = Date()
        } catch {
            failed = groups.isEmpty
        }
        loaded = true
    }

    func keepRefreshing() async {
        while !Task.isCancelled {
            await refresh()
            try? await Task.sleep(nanoseconds: UInt64(NearbyModel.refreshInterval * 1_000_000_000))
        }
    }

    func entry(meters: Double) -> NearbyModel.StopEntry? {
        guard let stop = StopIndex.shared.stop(code) else { return nil }
        return NearbyModel.StopEntry(stop: stop, meters: meters, groups: groups, alerts: alerts,
                                     loaded: loaded, failed: failed)
    }
}

struct StopView: View {
    @StateObject private var model: StopModel
    @EnvironmentObject private var locationManager: LocationManager

    init(code: String) {
        _model = StateObject(wrappedValue: StopModel(code: code))
    }

    private var meters: Double {
        guard let location = locationManager.location, let stop = StopIndex.shared.stop(model.code) else { return 0 }
        return location.distance(from: stop.location)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if let updated = model.lastUpdated {
                    UpdatedAgoText(date: updated)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                }
                if let entry = model.entry(meters: meters) {
                    StopCard(entry: entry, origin: locationManager.location)
                    Text("Stop code \(model.code)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                } else {
                    MessageCard(symbol: "questionmark", title: "Unknown stop", message: "No stop has the code \(model.code).")
                }
            }
            .padding(16)
        }
        .background(Color.black.ignoresSafeArea())
        .navigationTitle(StopIndex.shared.stop(model.code)?.name ?? "Stop")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await model.refresh() }
        .task { await model.keepRefreshing() }
    }
}
