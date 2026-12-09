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
    /// The last refresh reached none of the stops
    @Published private(set) var isOffline = false

    func refresh(_ favorites: [FavoriteBus]) async {
        var answered = 0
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
                // Cut short because the tab went away: nothing failed
                if Task.isCancelled { return }
                if result != nil { answered += 1 }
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
        if Task.isCancelled { return }
        isOffline = answered == 0 && !byStop.isEmpty
        if !isOffline { lastUpdated = Date() }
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
    @ObservedObject private var following = BusActivityManager.shared
    @ObservedObject private var index = StopIndex.shared
    @Binding var path: NavigationPath
    /// Offers waved away, by favorite and bus, so the same bus isn't offered again
    @State private var declined: Set<String> = []

    /// The soonest favorite whose live bus is under 10 minutes away, if it isn't already followed
    private var offer: (favorite: FavoriteBus, arrival: Arrival)? {
        guard BusActivityManager.isAvailable, following.followed == nil else { return nil }
        let now = Date()
        return favorites.favorites.compactMap { favorite -> (FavoriteBus, Arrival)? in
            guard let first = model.arrivals[favorite.id]?.first, first.expected != nil,
                  let time = first.time, time.timeIntervalSince(now) < 10 * 60,
                  time.timeIntervalSince(now) > 60,
                  !declined.contains(favorite.id + (first.vehicle ?? "")) else { return nil }
            return (favorite, first)
        }
        .min { ($0.1.time ?? .distantFuture) < ($1.1.time ?? .distantFuture) }
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if favorites.favorites.isEmpty {
                    VStack(alignment: .leading) {
                        ScreenHeader(title: "Favorites")
                        Spacer()
                        MessageCard(
                            symbol: "heart",
                            title: "No favorites yet",
                            message: "Press and hold any bus on Nearby or a route's stop, or open one and tap Add to Favorites."
                        )
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                } else {
                    List {
                        // The title and offer sit in their own section, so the favorites'
                        // card rounds its top corners as well as its bottom ones
                        Section {
                        ScreenHeader(title: "Favorites", updated: model.lastUpdated) {
                            EditButton()
                                .font(.body.weight(.semibold))
                        }
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 12, trailing: 0))
                        .moveDisabled(true)
                        .deleteDisabled(true)
                        if model.isOffline {
                            OfflineNote { Task { await model.refresh(favorites.favorites) } }
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 8, trailing: 0))
                                .moveDisabled(true)
                                .deleteDisabled(true)
                        }
                        if let offer {
                            FollowOffer(favorite: offer.favorite, arrival: offer.arrival,
                                        style: index.style(for: offer.favorite.routeID)) {
                                let f = offer.favorite
                                Haptics.add()
                            following.follow(CountdownTarget(favorite: f), arrivals: model.arrivals[f.id] ?? [],
                                                 stopName: index.stop(f.stopCode)?.name ?? f.stopName,
                                                 headsign: offer.arrival.displayHeadsign,
                                                 routeType: f.routeType ?? index.route(f.routeID)?.type)
                            } onDecline: {
                                Haptics.remove()
                                withMotion { _ = declined.insert(offer.favorite.id + (offer.arrival.vehicle ?? "")) }
                            }
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 8, trailing: 0))
                            .moveDisabled(true)
                            .deleteDisabled(true)
                        }
                        }
                        Section {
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
                        .onDelete { offsets in
                            Haptics.remove()
                            favorites.remove(atOffsets: offsets)
                        }
                        .onMove(perform: favorites.move(fromOffsets:toOffset:))
                        }
                    }
                    .listSectionSpacing(0)
                    .scrollContentBackground(.hidden)
                    // No grouped-list margin on top, so the title sits where Nearby's does
                    .contentMargins(.top, 0, for: .scrollContent)
                    .refreshable { await model.refresh(favorites.favorites) }
                }
            }
            .background(Color.black.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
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
    @Environment(\.dynamicTypeSize) private var typeSize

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
        let badge = RouteBadge(routeID: favorite.routeID,
                               style: display.isScheduled || (loaded && first == nil) ? style.greyed() : style)
        let stopName = Text(index.stop(favorite.stopCode)?.name ?? favorite.stopName)
            .font(.subheadline.weight(.semibold))

        return Group {
            if typeSize.isAccessibilitySize {
                // Large text: the tile and minutes on top, then the stop and destination in full
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        badge
                        Spacer(minLength: 8)
                        time(display: display, first: first)
                    }
                    stopName
                    detail(first: first, headsign: headsign)
                    trail(later: later, display: display, first: first)
                }
            } else {
                HStack(spacing: 12) {
                    badge
                    VStack(alignment: .leading, spacing: 2) {
                        stopName.lineLimit(1)
                        detail(first: first, headsign: headsign)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    VStack(alignment: .trailing, spacing: 2) {
                        time(display: display, first: first)
                        trail(later: later, display: display, first: first)
                    }
                }
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func time(display: ArrivalDisplay, first: Arrival?) -> some View {
        if !loaded {
            ProgressView()
                .accessibilityLabel("Loading")
        } else {
            Text(display.text)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(display.isScheduled || first == nil ? .secondary : .primary)
                .monospacedDigit()
        }
    }

    @ViewBuilder
    private func trail(later: [String], display: ArrivalDisplay, first: Arrival?) -> some View {
        if loaded {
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

    private func detail(first: Arrival?, headsign: String) -> some View {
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
    }
}

/// The favorites' times couldn't be fetched: say so, with a way to try again
struct OfflineNote: View {
    let retry: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "wifi.slash")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("Couldn't reach Bus Time")
                .font(.subheadline.weight(.semibold))
            Spacer(minLength: 4)
            Button("Try Again", action: retry)
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.borderless)
        }
        .padding(12)
        .background(Color(white: 0.11), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// "M15 in 6 min at 1 Av / E 14 St": put it on the Lock Screen?
struct FollowOffer: View {
    let favorite: FavoriteBus
    let arrival: Arrival
    let style: RouteStyle
    let onFollow: () -> Void
    let onDecline: () -> Void
    @ObservedObject private var index = StopIndex.shared
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        TimelineView(.periodic(from: .now, by: 10)) { context in
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                                                      : AnyLayout(HStackLayout(spacing: 12))
            layout {
                Image(systemName: "signpost.right.fill")
                    .font(.title3)
                    .foregroundStyle(style.color)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(BusRoute.shortName(for: favorite.routeID)) in \(arrival.displayState(now: context.date).text)")
                        .font(.subheadline.weight(.semibold))
                    Text("Wait for it on the Lock Screen at \(index.stop(favorite.stopCode)?.name ?? favorite.stopName)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                }
                .accessibilityElement(children: .combine)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 4) }
                HStack(spacing: 12) {
                Button("Wait", action: onFollow)
                    .accessibilityHint("Shows this bus on the Lock Screen and in the Dynamic Island")
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.borderedProminent)
                    .tint(style.color)
                Button(action: onDecline) {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                        .padding(6)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Not now")
                }
            }
            .padding(12)
            .background(Color(white: 0.11), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }
}
