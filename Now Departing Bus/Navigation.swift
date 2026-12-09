//
//  Navigation.swift
//  Now Departing Bus
//
//  The screens any tab can open, and the long-press favorite menu every
//  bus row shares.
//

import SwiftUI

/// A stop's own page: every route that serves it
struct StopTarget: Hashable {
    let code: String
}

extension View {
    /// Registers the countdown, route and stop screens on a NavigationStack
    func busDestinations() -> some View {
        navigationDestination(for: CountdownTarget.self) { target in
            CountdownView(target: target)
                // A new bus in the same place in the stack (a widget link opened over
                // another countdown) gets a fresh screen, not the old one's model
                .id("\(target.stopCode)|\(target.routeID)|\(target.direction.map(String.init) ?? "-")")
        }
        .navigationDestination(for: BusRoute.self) { route in
            RouteDetailView(route: route)
        }
        .navigationDestination(for: StopTarget.self) { target in
            StopView(code: target.code)
        }
    }

    /// Press and hold to add or remove this route, stop and direction as a favorite
    func favoriteMenu(stopCode: String, routeID: String, direction: Int?, headsign: String) -> some View {
        modifier(FavoriteMenu(stopCode: stopCode, routeID: routeID, direction: direction, headsign: headsign))
    }
}

private struct FavoriteMenu: ViewModifier {
    let stopCode: String
    let routeID: String
    let direction: Int?
    let headsign: String

    @ObservedObject private var favorites = FavoritesStore.shared

    func body(content: Content) -> some View {
        let isFavorite = favorites.contains(stopCode: stopCode, routeID: routeID, direction: direction)
        content.contextMenu {
            Button {
                let adding = !isFavorite
                if adding { Haptics.add() } else { Haptics.remove() }
                defer { if adding { ReviewMoments.favoriteSaved() } }
                favorites.toggle(FavoriteBus(
                    stopCode: stopCode,
                    routeID: routeID,
                    direction: direction,
                    stopName: StopIndex.shared.stop(stopCode)?.name ?? stopCode,
                    headsign: headsign,
                    routeType: StopIndex.shared.route(routeID)?.type
                ))
            } label: {
                if isFavorite {
                    Label("Remove from Favorites", systemImage: "heart.slash")
                } else {
                    Label("Add to Favorites", systemImage: "heart")
                }
            }
        }
    }
}
