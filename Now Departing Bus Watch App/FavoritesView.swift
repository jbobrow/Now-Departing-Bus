//
//  FavoritesView.swift
//  Now Departing Bus Watch App
//
//  The favorites saved on the phone, each with its next bus. They're edited
//  on the phone, so here they're only read.
//

import SwiftUI

@MainActor
final class FavoriteTimesModel: ObservableObject {
    /// Each favorite's buses, by favorite id
    @Published private(set) var arrivals: [String: [Arrival]] = [:]
    /// Stops that have answered at least once (or failed with nothing to show)
    @Published private(set) var answered: Set<String> = []

    /// One request per stop, asking only for the routes these favorites use there
    func refresh(_ favorites: [FavoriteBus]) async {
        let byStop = Dictionary(grouping: favorites, by: \.stopCode)
        await withTaskGroup(of: (String, StopArrivals?).self) { group in
            for (code, list) in byStop {
                let routes = Array(Set(list.map(\.routeID))).sorted()
                group.addTask { (code, try? await BusTimeService.shared.arrivals(at: code, routes: routes)) }
            }
            for await (code, result) in group {
                // Cut short because the page went away: nothing failed
                if Task.isCancelled { return }
                answered.insert(code)
                // A failed refresh keeps what was there: those times still count down
                guard let result else { continue }
                for favorite in byStop[code] ?? [] {
                    arrivals[favorite.id] = WatchArrivals.filter(result.arrivals, routeID: favorite.routeID,
                                                                 direction: favorite.direction)
                }
            }
        }
    }
}

struct FavoritesView: View {
    let isActive: Bool
    let onSelect: (WatchTarget) -> Void

    @ObservedObject private var store = FavoritesStore.shared
    @StateObject private var model = FavoriteTimesModel()

    var body: some View {
        Group {
            if store.favorites.isEmpty {
                WatchMessage(symbol: "heart", title: "No Favorites Yet",
                             detail: "Favorite a bus in the iPhone app and it shows up here")
            } else {
                List(store.favorites) { favorite in
                    Button { onSelect(WatchTarget(favorite)) } label: {
                        FavoriteRow(favorite: favorite,
                                    arrival: model.arrivals[favorite.id].flatMap { WatchArrivals.upcoming($0, at: Date()).first },
                                    loading: !model.answered.contains(favorite.stopCode))
                    }
                    .listRowInsets(EdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 8))
                }
            }
        }
        .navigationTitle("Favorites")
        .refreshing(while: isActive && !store.favorites.isEmpty, id: store.favorites.map(\.id)) {
            await model.refresh(store.favorites)
        }
    }
}

struct FavoriteRow: View {
    let favorite: FavoriteBus
    let arrival: Arrival?
    let loading: Bool

    /// The tile and the minutes on top, then the stop and destination across the
    /// whole row: stop names are long, and cut short they don't tell stops apart.
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                RouteBadge(routeID: favorite.routeID, style: RouteStyle.forRoute(favorite.routeID, type: favorite.routeType))
                    .fixedSize()
                Spacer(minLength: 4)
                if loading && arrival == nil {
                    ProgressView()
                        .frame(width: 24, height: 24)
                } else {
                    RowTime(arrival: arrival, size: 22)
                }
            }
            Text(favorite.stopName)
                .font(.system(size: 15, weight: .semibold))
                .lineLimit(2)
            if !headsign.isEmpty {
                Text(headsign)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    /// The next bus's destination, which can change trip to trip, else the saved one
    private var headsign: String {
        let text = arrival?.displayHeadsign ?? favorite.headsign
        return text.isEmpty ? "" : "To \(text)"
    }
}
