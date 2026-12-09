//
//  FavoritesStore.swift
//  Now Departing Bus
//
//  A favorite is one route at one stop in one direction. Kept in the app
//  group, where the widgets read them.
//

import Foundation
import Combine
#if canImport(WidgetKit)
import WidgetKit
#endif

struct FavoriteBus: Codable, Identifiable, Hashable {
    let stopCode: String
    let routeID: String
    let direction: Int?
    /// Kept so the list reads well before the index loads
    let stopName: String
    let headsign: String
    /// For the badge's colour where the route index isn't loaded (widgets)
    var routeType: RouteType? = nil

    var id: String { "\(stopCode)|\(routeID)|\(direction.map(String.init) ?? "-")" }

    // MARK: Links

    static let urlScheme = "nowdepartingbus"

    /// Opens this favorite's countdown in the app, from a widget
    var url: URL? {
        var components = URLComponents()
        components.scheme = Self.urlScheme
        components.host = "favorite"
        components.queryItems = [
            URLQueryItem(name: "stop", value: stopCode),
            URLQueryItem(name: "route", value: routeID),
            URLQueryItem(name: "direction", value: direction.map(String.init)),
        ]
        return components.url
    }

    /// The stop, route and direction a widget link points to
    static func link(from url: URL) -> (stopCode: String, routeID: String, direction: Int?)? {
        guard url.scheme == urlScheme, url.host == "favorite",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let stop = items.first(where: { $0.name == "stop" })?.value,
              let route = items.first(where: { $0.name == "route" })?.value else { return nil }
        let direction = items.first(where: { $0.name == "direction" })?.value.flatMap(Int.init)
        return (stop, route, direction)
    }
}

final class FavoritesStore: ObservableObject {
    static let shared = FavoritesStore()

    @Published private(set) var favorites: [FavoriteBus] = []

    static let key = "favorites.v1"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = BusConfiguration.defaults) {
        self.defaults = defaults
        favorites = Self.load(from: defaults)
    }

    /// The saved favorites, for code without a store (widgets)
    static func load(from defaults: UserDefaults = BusConfiguration.defaults) -> [FavoriteBus] {
        guard let data = defaults.data(forKey: key),
              let saved = try? JSONDecoder().decode([FavoriteBus].self, from: data) else { return [] }
        return saved
    }

    /// Fills in route types saved before favorites kept them, so widgets colour them right
    func fillRouteTypes(_ type: (String) -> RouteType?) {
        var changed = false
        for i in favorites.indices where favorites[i].routeType == nil {
            if let t = type(favorites[i].routeID) {
                favorites[i].routeType = t
                changed = true
            }
        }
        if changed { save() }
    }

    func contains(stopCode: String, routeID: String, direction: Int?) -> Bool {
        favorites.contains { $0.stopCode == stopCode && $0.routeID == routeID && $0.direction == direction }
    }

    func toggle(_ favorite: FavoriteBus) {
        if let i = favorites.firstIndex(where: { $0.id == favorite.id }) {
            favorites.remove(at: i)
        } else {
            favorites.append(favorite)
        }
        save()
    }

    func remove(atOffsets offsets: IndexSet) {
        favorites.remove(atOffsets: offsets)
        save()
    }

    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        favorites.move(fromOffsets: source, toOffset: destination)
        save()
    }

    /// The phone's list, as the watch receives it
    func replace(with favorites: [FavoriteBus]) {
        guard favorites != self.favorites else { return }
        self.favorites = favorites
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(favorites) {
            defaults.set(data, forKey: Self.key)
        }
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }
}
