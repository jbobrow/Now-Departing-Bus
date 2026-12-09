//
//  NearbyView.swift
//  Now Departing Bus Watch App
//
//  The stops within a short walk, nearest first, each with its routes'
//  next buses: the phone's Nearby, sized for the wrist.
//

import SwiftUI
import CoreLocation

struct NearbyView: View {
    let isActive: Bool
    let onSelect: (WatchTarget) -> Void

    @EnvironmentObject private var locationManager: LocationManager
    @ObservedObject private var index = StopIndex.shared
    @ObservedObject private var favorites = FavoritesStore.shared
    @StateObject private var model = NearbyModel()

    var body: some View {
        content
            .navigationTitle("Nearby")
            .onChange(of: locationManager.location, initial: true) { _, location in
                model.update(location: location)
            }
            .onChange(of: index.isLoaded) { _, _ in
                model.update(location: locationManager.location)
            }
            // Starts over when the stops change, so new ones load at once
            .refreshing(while: isActive && !model.entries.isEmpty, id: model.entries.map(\.id)) {
                await model.refresh()
            }
    }

    @ViewBuilder
    private var content: some View {
        switch locationManager.authorizationStatus {
        case .notDetermined:
            VStack(spacing: 8) {
                WatchMessage(symbol: "location", title: "Buses Near You",
                             detail: "Allow location to see the stops around you", tint: .blue)
                Button("Allow Location") { locationManager.requestLocationPermission() }
                    .buttonStyle(.borderedProminent)
            }
        case .denied, .restricted:
            WatchMessage(symbol: "location.slash", title: "Location Off",
                         detail: "Turn on location for Now Departing in Settings to see nearby stops", tint: .red)
        default:
            if !model.entries.isEmpty {
                list
            } else if let error = locationManager.locationError, locationManager.location == nil {
                VStack(spacing: 8) {
                    WatchMessage(symbol: "location.slash", title: "No Location", detail: error, tint: .orange)
                    Button("Try Again") { locationManager.retryLocation() }
                }
            } else {
                VStack(spacing: 8) {
                    ProgressView()
                    Text(locationManager.location == nil ? "Finding you…" : "Finding stops…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var list: some View {
        List {
            ForEach(model.entries) { entry in
                Section {
                    if entry.groups.isEmpty {
                        Text(entry.loaded ? (entry.failed ? "Couldn't load" : "No buses soon") : "Loading…")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            .listRowBackground(Color.clear)
                    }
                    ForEach(entry.groups) { group in
                        Button {
                            onSelect(WatchTarget(stopCode: group.stopCode, routeID: group.routeID, direction: group.direction,
                                                 stopName: entry.stop.name, headsign: group.headsign))
                        } label: {
                            NearbyRow(group: group, style: index.style(for: group.routeID),
                                      isFavorite: favorites.contains(stopCode: group.stopCode, routeID: group.routeID,
                                                                     direction: group.direction))
                        }
                        .listRowInsets(EdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 8))
                    }
                } header: {
                    StopHeader(stop: entry.stop, meters: entry.meters)
                }
            }
        }
    }
}

/// The stop's name, which way its buses go, and about how long a walk it is
private struct StopHeader: View {
    let stop: BusStop
    let meters: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(stop.name)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(2)
            Text("\(stop.sideLabel) · \(walkText)")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .textCase(nil)
        .padding(.bottom, 2)
    }

    /// The phone asks Maps; the watch uses its rough estimate rather than wait
    private var walkText: String {
        let minutes = max(1, Int((meters * 1.3 / 1.4 / 60).rounded()))
        return "\(minutes) min walk"
    }
}

struct NearbyRow: View {
    let group: ArrivalGroup
    let style: RouteStyle
    let isFavorite: Bool

    var body: some View {
        HStack(spacing: 8) {
            RouteBadge(routeID: group.routeID, style: style)
                .fixedSize()
                .favoriteBadge(isFavorite, outlineColor: watchRowPlatter, size: 9)
            Text(group.headsign.isEmpty ? BusRoute.shortName(for: group.routeID) : "To \(group.headsign)")
                .font(.system(size: 13, weight: .medium))
                .lineLimit(2)
                .minimumScaleFactor(0.9)
            Spacer(minLength: 2)
            RowTime(arrival: WatchArrivals.upcoming(group.arrivals, at: Date()).first)
        }
        .contentShape(Rectangle())
    }
}
