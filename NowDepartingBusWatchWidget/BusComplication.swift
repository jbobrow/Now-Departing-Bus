//
//  BusComplication.swift
//  NowDepartingBusWatchWidget
//
//  The watch face complication: one favorite's route and its next buses, in
//  every accessory family. Each shows the favorite picked for it, or the first
//  favorite when none was. Modeled on the subway app's complication.
//

import WidgetKit
import SwiftUI
import AppIntents

// MARK: - Favorite entity

struct ComplicationFavoriteEntity: AppEntity {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Favorite Bus")
    static var defaultQuery = ComplicationFavoriteQuery()

    var id: String
    var favorite: FavoriteBus

    init(_ favorite: FavoriteBus) {
        id = favorite.id
        self.favorite = favorite
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(BusRoute.shortName(for: favorite.routeID)) at \(favorite.stopName)",
            subtitle: favorite.headsign.isEmpty ? nil : "To \(favorite.headsign)"
        )
    }
}

struct ComplicationFavoriteQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [ComplicationFavoriteEntity] {
        let favorites = FavoritesStore.load()
        return identifiers.compactMap { id in favorites.first { $0.id == id }.map(ComplicationFavoriteEntity.init) }
    }

    func suggestedEntities() async throws -> [ComplicationFavoriteEntity] {
        FavoritesStore.load().map(ComplicationFavoriteEntity.init)
    }
}

struct ComplicationFavoriteIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Choose Favorite"
    static var description = IntentDescription("Choose which favorite bus this complication shows.")

    @Parameter(title: "Bus")
    var favorite: ComplicationFavoriteEntity?

    init() {}

    init(favorite: ComplicationFavoriteEntity) {
        self.favorite = favorite
    }

    /// The favorite picked, as it's saved now, else the first one
    var bus: FavoriteBus? {
        let saved = FavoritesStore.load()
        if let picked = favorite {
            return saved.first { $0.id == picked.id } ?? picked.favorite
        }
        return saved.first
    }
}

// MARK: - Entry

struct ComplicationEntry: TimelineEntry {
    enum Status {
        case ok
        /// Bus Time answered with no buses for this route
        case noBuses
        /// No connection, and nothing saved is still to come
        case offline
    }

    let date: Date
    /// Nil until a favorite is saved on the phone
    let favorite: FavoriteBus?
    /// Buses still to come at `date`, soonest first
    let arrivals: [Arrival]
    var status: Status = .ok

    var style: RouteStyle {
        favorite.map { RouteStyle.forRoute($0.routeID, type: $0.routeType) } ?? .local
    }

    static func sample(at now: Date = Date(), favorite: FavoriteBus? = nil) -> ComplicationEntry {
        let bus = favorite ?? FavoriteBus(stopCode: "0", routeID: "M15+", direction: 0, stopName: "1 Av / E 14 St",
                                          headsign: "Harlem 125 St", routeType: .sbs)
        let arrivals = [(4.5, 3), (11.5, 7), (19.5, 12)].compactMap { minutes, stops -> Arrival? in
            let json = """
            {"route":"\(bus.routeID)","direction":0,"headsign":"\(bus.headsign)",
             "expected":\(now.addingTimeInterval(minutes * 60).timeIntervalSinceReferenceDate),"stopsAway":\(stops)}
            """
            return try? JSONDecoder().decode(Arrival.self, from: Data(json.utf8))
        }
        return ComplicationEntry(date: now, favorite: bus, arrivals: arrivals)
    }
}

// MARK: - Timeline

struct ComplicationProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> ComplicationEntry {
        .sample()
    }

    func snapshot(for configuration: ComplicationFavoriteIntent, in context: Context) async -> ComplicationEntry {
        let favorite = configuration.bus
        // The face gallery shows your own bus with sample times
        if context.isPreview { return .sample(favorite: favorite) }
        guard let favorite else { return ComplicationEntry(date: Date(), favorite: nil, arrivals: []) }
        let (arrivals, status) = await Self.arrivals(for: favorite)
        return ComplicationEntry(date: Date(), favorite: favorite, arrivals: arrivals, status: status)
    }

    func timeline(for configuration: ComplicationFavoriteIntent, in context: Context) async -> Timeline<ComplicationEntry> {
        let now = Date()
        guard let favorite = configuration.bus else {
            // Nothing to show until a favorite arrives from the phone, which reloads this
            return Timeline(entries: [ComplicationEntry(date: now, favorite: nil, arrivals: [])],
                            policy: .after(now.addingTimeInterval(60 * 60)))
        }
        let (arrivals, status) = await Self.arrivals(for: favorite)

        // "N min" is baked into each entry, so there's one each minute for the
        // next hour, and one as each bus is due
        let horizon = now.addingTimeInterval(60 * 60)
        var dates: Set<Date> = [now]
        var minute = now.addingTimeInterval(60)
        while minute < horizon {
            dates.insert(minute)
            minute += 60
        }
        for time in arrivals.compactMap(\.time) where time > now && time < horizon {
            dates.insert(time)
        }
        let entries = dates.sorted().map { date in
            ComplicationEntry(date: date, favorite: favorite,
                              arrivals: WatchComplicationTimes.upcoming(arrivals, at: date), status: status)
        }
        // Fresh times every 15 minutes, which the watch's refresh budget allows;
        // sooner when there was nothing to show
        let refresh = now.addingTimeInterval(status == .ok ? 15 * 60 : 5 * 60)
        return Timeline(entries: entries, policy: .after(refresh))
    }

    /// Older watches offer these when adding the complication: one per favorite
    func recommendations() -> [AppIntentRecommendation<ComplicationFavoriteIntent>] {
        let favorites = FavoritesStore.load()
        guard !favorites.isEmpty else {
            return [AppIntentRecommendation(intent: ComplicationFavoriteIntent(), description: "Next Bus")]
        }
        return favorites.map { favorite in
            AppIntentRecommendation(
                intent: ComplicationFavoriteIntent(favorite: ComplicationFavoriteEntity(favorite)),
                description: "\(BusRoute.shortName(for: favorite.routeID)) · \(favorite.stopName)"
            )
        }
    }

    /// This favorite's buses from Bus Time, else the last ones saved while they're still to come
    static func arrivals(for favorite: FavoriteBus) async -> ([Arrival], ComplicationEntry.Status) {
        if let fresh = try? await BusTimeService.shared.arrivals(at: favorite.stopCode, routes: [favorite.routeID]) {
            let mine = WatchComplicationTimes.filter(fresh.arrivals, for: favorite)
            ComplicationArrivalCache.save(mine, for: favorite)
            return (mine, mine.isEmpty ? .noBuses : .ok)
        }
        // Saved times are absolute, so they still count down right
        let saved = WatchComplicationTimes.upcoming(ComplicationArrivalCache.load(for: favorite), at: Date())
        return (saved, saved.isEmpty ? .offline : .ok)
    }
}

enum WatchComplicationTimes {
    /// This route's buses going this way, soonest first, live ones when there are any
    static func filter(_ arrivals: [Arrival], for favorite: FavoriteBus) -> [Arrival] {
        let mine = arrivals
            .filter { $0.route == favorite.routeID && (favorite.direction == nil || $0.direction == favorite.direction) }
            .sorted { ($0.time ?? .distantFuture) < ($1.time ?? .distantFuture) }
        return ArrivalGroup.liveFirst(mine)
    }

    /// A bus is gone half a minute after it was due
    static func upcoming(_ arrivals: [Arrival], at date: Date) -> [Arrival] {
        arrivals.filter { ($0.time ?? .distantFuture) > date.addingTimeInterval(-30) }
    }
}

/// Each favorite's last times, for when the watch has no connection
enum ComplicationArrivalCache {
    private static func key(_ favorite: FavoriteBus) -> String { "complicationArrivals.\(favorite.id)" }

    static func save(_ arrivals: [Arrival], for favorite: FavoriteBus) {
        if let data = try? JSONEncoder().encode(arrivals) {
            BusConfiguration.defaults.set(data, forKey: key(favorite))
        }
    }

    static func load(for favorite: FavoriteBus) -> [Arrival] {
        guard let data = BusConfiguration.defaults.data(forKey: key(favorite)),
              let arrivals = try? JSONDecoder().decode([Arrival].self, from: data) else { return [] }
        return arrivals
    }
}

// MARK: - Widget

struct NowDepartingBusComplication: Widget {
    static let kind = "NowDepartingBusComplication"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: Self.kind, intent: ComplicationFavoriteIntent.self, provider: ComplicationProvider()) { entry in
            ComplicationEntryView(entry: entry)
        }
        .configurationDisplayName("Next Bus")
        .description("The next buses for a favorite.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryRectangular, .accessoryInline])
    }
}

@main
struct NowDepartingBusWatchWidgetBundle: WidgetBundle {
    var body: some Widget {
        NowDepartingBusComplication()
    }
}
