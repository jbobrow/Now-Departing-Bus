//
//  FavoritesView.swift
//  Now Departing Bus
//
//  Each favorite (a route at a stop, one way) with its next buses, refreshed
//  every 20 seconds. Swipe to delete, Edit to reorder.
//

import SwiftUI

@MainActor
final class FavoritesModel: ObservableObject {
    /// Arrivals by favorite id
    @Published private(set) var arrivals: [String: [Arrival]] = [:]
    @Published private(set) var loaded: Set<String> = []
    @Published private(set) var lastUpdated: Date?

    func refresh(_ favorites: [FavoriteBus]) async {
        // One request per stop, asking only for the routes favorited there
        let byStop = Dictionary(grouping: favorites, by: \.stopCode)
        await withTaskGroup(of: (String, [FavoriteBus], StopArrivals?).self) { group in
            for (code, list) in byStop {
                let routes = Array(Set(list.map(\.routeID))).sorted()
                group.addTask {
                    (code, list, try? await BusTimeService.shared.arrivals(at: code, routes: routes))
                }
            }
            for await (_, list, result) in group {
                for favorite in list {
                    if let result {
                        let mine = result.arrivals.filter {
                            $0.route == favorite.routeID && (favorite.direction == nil || $0.direction == favorite.direction)
                        }
                        arrivals[favorite.id] = ArrivalGroup.liveFirst(
                            mine.sorted { ($0.time ?? .distantFuture) < ($1.time ?? .distantFuture) })
                    }
                    loaded.insert(favorite.id)
                }
            }
        }
        lastUpdated = Date()
    }

    func keepRefreshing(_ favorites: [FavoriteBus]) async {
        while !Task.isCancelled {
            await refresh(favorites)
            try? await Task.sleep(nanoseconds: UInt64(NearbyModel.refreshInterval * 1_000_000_000))
        }
    }
}

struct FavoritesView: View {
    @ObservedObject private var favorites = FavoritesStore.shared
    @StateObject private var model = FavoritesModel()
    @Binding var path: NavigationPath

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if favorites.favorites.isEmpty {
                    VStack {
                        Spacer()
                        MessageCard(
                            symbol: "heart",
                            title: "No favorites yet",
                            message: "Press and hold any bus on Nearby or a route's stop, or open one and tap Add to Favorites."
                        )
                        .padding(.horizontal, 16)
                        Spacer()
                    }
                } else {
                    List {
                        if let updated = model.lastUpdated {
                            UpdatedAgoText(date: updated)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                                .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
                        }
                        ForEach(favorites.favorites) { favorite in
                            NavigationLink(value: CountdownTarget(favorite: favorite)) {
                                FavoriteRow(favorite: favorite,
                                            arrivals: model.arrivals[favorite.id] ?? [],
                                            loaded: model.loaded.contains(favorite.id))
                            }
                            .favoriteMenu(stopCode: favorite.stopCode, routeID: favorite.routeID,
                                          direction: favorite.direction, headsign: favorite.headsign)
                            .listRowBackground(Color(white: 0.085))
                        }
                        .onDelete(perform: favorites.remove(atOffsets:))
                        .onMove(perform: favorites.move(fromOffsets:toOffset:))
                    }
                    .scrollContentBackground(.hidden)
                    .refreshable { await model.refresh(favorites.favorites) }
                    .toolbar { EditButton() }
                }
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("Favorites")
            .busDestinations()
            .task(id: favorites.favorites.map(\.id)) {
                await model.keepRefreshing(favorites.favorites)
            }
        }
    }
}

struct FavoriteRow: View {
    let favorite: FavoriteBus
    let arrivals: [Arrival]
    let loaded: Bool
    @ObservedObject private var index = StopIndex.shared

    var body: some View {
        TimelineView(.periodic(from: .now, by: 10)) { context in
            row(now: context.date)
        }
    }

    private func row(now: Date) -> some View {
        let first = arrivals.first
        let display = first?.displayState(now: now) ?? .unknown
        let style = index.style(for: favorite.routeID)
        let later = arrivals.dropFirst().prefix(2).map { $0.displayState(now: now).shortText }
        let headsign = first?.displayHeadsign ?? favorite.headsign

        return HStack(spacing: 12) {
            RouteBadge(routeID: favorite.routeID, style: display.isScheduled || (loaded && first == nil) ? style.greyed() : style)
            VStack(alignment: .leading, spacing: 2) {
                Text(index.stop(favorite.stopCode)?.name ?? favorite.stopName)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Group {
                    if ArrivalGroup.isBunched(arrivals) {
                        // The warning first, so it isn't the part that gets cut off
                        Text("▲ ").foregroundStyle(Color(hex: 0xFFC53D)) + Text("bunched · To \(headsign)")
                    } else if let whereText = first?.whereText, first?.expected != nil {
                        ViewThatFits(in: .horizontal) {
                            Text("To \(headsign) · \(whereText)")
                            Text("To \(headsign)")
                        }
                    } else {
                        Text(headsign.isEmpty ? "" : "To \(headsign)")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 2) {
                if !loaded {
                    ProgressView()
                } else {
                    Text(display.text)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(display.isScheduled || first == nil ? .secondary : .primary)
                        .monospacedDigit()
                    HStack(spacing: 4) {
                        if !later.isEmpty {
                            Text(later.joined(separator: ", ")).monospacedDigit()
                        } else if display.isScheduled {
                            Text("scheduled")
                        }
                        if let occupancy = first?.occupancy { CrowdingBars(occupancy: occupancy) }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 6)
    }
}
