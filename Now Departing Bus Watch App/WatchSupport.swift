//
//  WatchSupport.swift
//  Now Departing Bus Watch App
//
//  What the watch's pages share: what a countdown opens, polling only while
//  a page is on screen, and the minutes at the end of a row.
//

import SwiftUI

/// One route at one stop in one direction: what a row opens
struct WatchTarget: Hashable {
    let stopCode: String
    let routeID: String
    let direction: Int?
    /// Shown before the first answer comes back
    let stopName: String
    let headsign: String

    init(stopCode: String, routeID: String, direction: Int?, stopName: String, headsign: String) {
        self.stopCode = stopCode
        self.routeID = routeID
        self.direction = direction
        self.stopName = stopName
        self.headsign = headsign
    }

    init(_ favorite: FavoriteBus) {
        self.init(stopCode: favorite.stopCode, routeID: favorite.routeID, direction: favorite.direction,
                  stopName: favorite.stopName, headsign: favorite.headsign)
    }
}

enum WatchArrivals {
    /// How often a page on screen asks again. The Worker refreshes a stop every
    /// 20 s; asking more often than this only spends the watch's battery.
    static let refreshInterval: TimeInterval = 30

    /// This route's buses going this way, soonest first, live ones only when there are any
    static func filter(_ arrivals: [Arrival], routeID: String, direction: Int?) -> [Arrival] {
        let mine = arrivals
            .filter { $0.route == routeID && (direction == nil || $0.direction == direction) }
            .sorted { ($0.time ?? .distantFuture) < ($1.time ?? .distantFuture) }
        return ArrivalGroup.liveFirst(mine)
    }

    /// The buses still to come: a bus is gone half a minute after it was due
    static func upcoming(_ arrivals: [Arrival], at now: Date) -> [Arrival] {
        arrivals.filter { ($0.time ?? .distantFuture) > now.addingTimeInterval(-30) }
    }
}

extension View {
    /// Runs `action` now and every `WatchArrivals.refreshInterval` while `active`,
    /// and stops as soon as it isn't (another page, a countdown on top, wrist down).
    /// A change of `id` starts over at once, for a new set of stops.
    func refreshing(while active: Bool, id: [String] = [], _ action: @escaping () async -> Void) -> some View {
        task(id: RefreshKey(active: active, id: id)) {
            guard active else { return }
            while !Task.isCancelled {
                await action()
                try? await Task.sleep(nanoseconds: UInt64(WatchArrivals.refreshInterval * 1_000_000_000))
            }
        }
    }
}

private struct RefreshKey: Equatable {
    let active: Bool
    let id: [String]
}

/// The minutes at the end of a row: "4m", "Now", or a grey clock time when
/// there's only the schedule. Recounted between fetches.
struct RowTime: View {
    let arrival: Arrival?
    var size: CGFloat = 20

    var body: some View {
        TimelineView(.periodic(from: .now, by: 10)) { context in
            let state = arrival?.displayState(now: context.date) ?? .unknown
            Text(state.shortText)
                .font(.system(size: state.isScheduled ? size * 0.8 : size, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(state.isScheduled || arrival == nil ? .secondary : .primary)
                .lineLimit(1)
                .contentTransition(.numericText())
        }
    }
}

/// The platter behind a watch list row, for cutting the heart out of it
let watchRowPlatter = Color(red: 0x22 / 255, green: 0x22 / 255, blue: 0x23 / 255)

/// A centred message for an empty or failed page
struct WatchMessage: View {
    let symbol: String
    let title: String
    let detail: String
    var tint: Color = .gray

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(tint)
            Text(title)
                .font(.headline)
                .multilineTextAlignment(.center)
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
