//
//  CountdownView.swift
//  Now Departing Bus Watch App
//
//  One bus, big: the route tile, the minutes, how many stops away it is,
//  and the buses after it. The subway watch app's times screen, for buses.
//

import SwiftUI

@MainActor
final class CountdownModel: ObservableObject {
    @Published private(set) var arrivals: [Arrival] = []
    @Published private(set) var loaded = false
    @Published private(set) var failed = false

    func refresh(_ target: WatchTarget) async {
        do {
            let result = try await BusTimeService.shared.arrivals(at: target.stopCode, routes: [target.routeID])
            arrivals = WatchArrivals.filter(result.arrivals, routeID: target.routeID, direction: target.direction)
            failed = false
        } catch {
            if Task.isCancelled { return }
            // Times already on screen still count down; say so only when there are none
            failed = arrivals.isEmpty
        }
        loaded = true
    }
}

struct CountdownView: View {
    let target: WatchTarget

    @ObservedObject private var index = StopIndex.shared
    @ObservedObject private var favorites = FavoritesStore.shared
    @StateObject private var model = CountdownModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TimelineView(.periodic(from: .now, by: 5)) { context in
            let upcoming = WatchArrivals.upcoming(model.arrivals, at: context.date)
            ScrollView {
                VStack(spacing: 0) {
                    RouteBadge(routeID: target.routeID, style: style, size: .extraLarge)
                        .favoriteBadge(isFavorite, size: 13)
                        .padding(.bottom, 2)

                    times(upcoming, now: context.date)

                    Text(stopName)
                        .font(.system(size: 16, weight: .semibold))
                        .multilineTextAlignment(.center)
                        .padding(.top, 3)
                    if !headsign(upcoming).isEmpty {
                        Text("To \(headsign(upcoming))")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                }
                .frame(maxWidth: .infinity)
                .animation(.snappy, value: upcoming.map(\.id))
            }
        }
        .refreshing(while: scenePhase == .active) {
            await model.refresh(target)
        }
    }

    @ViewBuilder
    private func times(_ upcoming: [Arrival], now: Date) -> some View {
        if let next = upcoming.first {
            let state = next.displayState(now: now)
            Text(state.text)
                .font(.system(size: 32, weight: .heavy))
                .monospacedDigit()
                .foregroundStyle(state.isScheduled ? .secondary : .primary)
                .contentTransition(.numericText())
            if let place = state.isScheduled ? "Scheduled" : next.whereText {
                Text(place)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            if upcoming.count > 1 {
                Text("then " + upcoming.dropFirst().prefix(3).map { $0.displayState(now: now).shortText }.joined(separator: ", "))
                    .font(.system(size: 14))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        } else if model.failed {
            Text("No connection")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.secondary)
        } else if model.loaded {
            Text("No buses soon")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.secondary)
        } else {
            ProgressView()
                .frame(height: 40)
        }
    }

    private var style: RouteStyle { index.style(for: target.routeID) }

    private var isFavorite: Bool {
        favorites.contains(stopCode: target.stopCode, routeID: target.routeID, direction: target.direction)
    }

    private var stopName: String {
        target.stopName.isEmpty ? (index.stop(target.stopCode)?.name ?? "") : target.stopName
    }

    /// The next bus's destination, which can differ from the last one's
    private func headsign(_ upcoming: [Arrival]) -> String {
        upcoming.first?.displayHeadsign ?? target.headsign
    }
}
