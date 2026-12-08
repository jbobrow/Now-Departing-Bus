//
//  FavoritesStore.swift
//  Now Departing Bus
//
//  A favorite is one route at one stop in one direction. Kept in the app
//  group so widgets can show them later.
//

import Foundation
import Combine

struct FavoriteBus: Codable, Identifiable, Hashable {
    let stopCode: String
    let routeID: String
    let direction: Int?
    /// Kept so the list reads well before the index loads
    let stopName: String
    let headsign: String

    var id: String { "\(stopCode)|\(routeID)|\(direction.map(String.init) ?? "-")" }
}

final class FavoritesStore: ObservableObject {
    static let shared = FavoritesStore()

    @Published private(set) var favorites: [FavoriteBus] = []

    private let key = "favorites.v1"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = BusConfiguration.defaults) {
        self.defaults = defaults
        if let data = defaults.data(forKey: key),
           let saved = try? JSONDecoder().decode([FavoriteBus].self, from: data) {
            favorites = saved
        }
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

    private func save() {
        if let data = try? JSONEncoder().encode(favorites) {
            defaults.set(data, forKey: key)
        }
    }
}
