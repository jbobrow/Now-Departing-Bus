//
//  NowDepartingBusWidget.swift
//  NowDepartingBusWidget
//
//  Favorites on the Home Screen and Lock Screen. Modeled on the subway
//  app's widget: pick favorites per widget (first ones by default), fetch
//  them together, bake an entry per minute so the countdown moves between
//  fetches, and dim times that have gone stale.
//

import WidgetKit
import SwiftUI
import AppIntents

// MARK: - Favorite entity

struct FavoriteBusEntity: AppEntity {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Favorite Bus")
    static var defaultQuery = FavoriteBusQuery()

    var id: String
    var favorite: FavoriteBus

    var displayRepresentation: DisplayRepresentation {
        let name = BusRoute.shortName(for: favorite.routeID) + (favorite.routeID.hasSuffix("+") ? " SBS" : "")
        return DisplayRepresentation(
            title: "\(name) at \(favorite.stopName)",
            subtitle: favorite.headsign.isEmpty ? nil : "To \(favorite.headsign)"
        )
    }

    init(_ favorite: FavoriteBus) {
        self.id = favorite.id
        self.favorite = favorite
    }
}

struct FavoriteBusQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [FavoriteBusEntity] {
        let favorites = FavoritesStore.load()
        return identifiers.compactMap { id in favorites.first { $0.id == id }.map(FavoriteBusEntity.init) }
    }

    func suggestedEntities() async throws -> [FavoriteBusEntity] {
        FavoritesStore.load().map(FavoriteBusEntity.init)
    }

    // No defaultResult: WidgetKit would put the same favorite in every spot.
    // Empty spots fill with the first favorites instead (see favorites(for:from:)).
}

// MARK: - Configuration

struct SelectFavoritesIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Choose Favorites"
    static var description = IntentDescription("Choose which favorite buses this widget shows.")

    @Parameter(title: "Bus")
    var first: FavoriteBusEntity?

    @Parameter(title: "Second Bus")
    var second: FavoriteBusEntity?

    @Parameter(title: "Third Bus")
    var third: FavoriteBusEntity?

    @Parameter(title: "Fourth Bus")
    var fourth: FavoriteBusEntity?

    /// Each size offers only the favorites it has room for
    static var parameterSummary: some ParameterSummary {
        When(widgetFamily: .equalTo, .systemMedium) {
            Summary("Show \(\.$first)") { \.$second }
        } otherwise: {
            When(widgetFamily: .equalTo, .systemLarge) {
                Summary("Show \(\.$first)") {
                    \.$second
                    \.$third
                    \.$fourth
                }
            } otherwise: {
                Summary("Show \(\.$first)")
            }
        }
    }

    /// The favorites picked, in order, with any spot left empty filled by the
    /// first saved favorites not already shown
    func favorites(for family: WidgetFamily, from saved: [FavoriteBus]) -> [FavoriteBus] {
        let count = BusEntry.capacity(of: family)
        var result: [FavoriteBus] = []
        var unused = saved
        for entity in [first, second, third, fourth].prefix(count) {
            let favorite = entity.map { entity in saved.first { $0.id == entity.id } ?? entity.favorite }
                ?? unused.first { candidate in !result.contains { $0.id == candidate.id } }
            if let favorite, !result.contains(where: { $0.id == favorite.id }) {
                result.append(favorite)
                unused.removeAll { $0.id == favorite.id }
            }
        }
        return result
    }
}

// MARK: - Entry

struct WidgetBus: Identifiable {
    let favorite: FavoriteBus
    /// Soonest first: live ones, or the schedule when there's no live bus
    let arrivals: [Arrival]

    var id: String { favorite.id }

    /// The buses still to come at `date`
    func active(at date: Date) -> WidgetBus {
        WidgetBus(favorite: favorite, arrivals: arrivals.filter { ($0.time ?? .distantPast) > date.addingTimeInterval(-30) })
    }
}

struct BusEntry: TimelineEntry {
    let date: Date
    let buses: [WidgetBus]
    /// When these times were fetched: older ones are dimmed
    let fetchedAt: Date
    /// The one alert that touches the most of these buses (large widget)
    var alert: ServiceAlert?
    /// No favorites saved yet
    var isEmpty: Bool { buses.isEmpty }

    /// Times older than this aren't trusted at full brightness
    static let staleAfter: TimeInterval = 10 * 60

    var isStale: Bool { date.timeIntervalSince(fetchedAt) > Self.staleAfter }

    static func capacity(of family: WidgetFamily) -> Int {
        switch family {
        case .systemMedium: return 2
        case .systemLarge, .systemExtraLarge: return 4
        default: return 1
        }
    }

    /// What a widget looks like in the gallery
    static func sample(at now: Date = Date()) -> BusEntry {
        func arrival(_ route: String, _ minutes: Double, stops: Int, _ headsign: String, occupancy: String? = nil) -> Arrival? {
            let json = """
            {"route":"\(route)","name":"\(route)","direction":0,"headsign":"\(headsign)",
             "expected":\(now.addingTimeInterval(minutes * 60).timeIntervalSinceReferenceDate),
             "stopsAway":\(stops),"distanceText":"\(stops) stops away","progress":"normal"\(occupancy.map { ",\"occupancy\":\"\($0)\"" } ?? "")}
            """
            return try? JSONDecoder().decode(Arrival.self, from: Data(json.utf8))
        }
        func bus(_ route: String, _ type: RouteType, _ stop: String, _ headsign: String, _ times: [(Double, Int)]) -> WidgetBus {
            WidgetBus(
                favorite: FavoriteBus(stopCode: "0", routeID: route, direction: 0, stopName: stop, headsign: headsign, routeType: type),
                arrivals: times.compactMap { arrival(route, $0.0, stops: $0.1, headsign, occupancy: "seatsAvailable") }
            )
        }
        return BusEntry(date: now, buses: [
            bus("M15+", .sbs, "1 Av / E 14 St", "Harlem 125 St", [(4.5, 3), (11.5, 7), (19.5, 12)]),
            bus("BM3", .express, "Av U / E 16 St", "Midtown", [(12.5, 9), (31.5, 18)]),
            bus("M14D+", .sbs, "E 14 St / 1 Av", "Chelsea Piers", [(2.5, 1), (3.5, 2), (16.5, 9)]),
            bus("Q43", .rush, "Hillside Av / 179 St", "Jamaica", [(6.5, 4), (18.5, 10)]),
        ], fetchedAt: now)
    }
}

// MARK: - Timeline

struct BusTimelineProvider: AppIntentTimelineProvider {
    /// How often to ask for fresh times. The per-minute entries keep the
    /// countdown moving in between; asking more often spends the refresh budget.
    static let refreshInterval: TimeInterval = 15 * 60

    func placeholder(in context: Context) -> BusEntry {
        trimmed(.sample(), to: context.family)
    }

    func snapshot(for configuration: SelectFavoritesIntent, in context: Context) async -> BusEntry {
        if context.isPreview && FavoritesStore.load().isEmpty {
            return trimmed(.sample(), to: context.family)
        }
        return await fetchEntry(for: configuration.favorites(for: context.family, from: FavoritesStore.load()))
    }

    func timeline(for configuration: SelectFavoritesIntent, in context: Context) async -> Timeline<BusEntry> {
        let favorites = configuration.favorites(for: context.family, from: FavoritesStore.load())
        let now = Date()
        let first = await fetchEntry(for: favorites)
        guard !first.isEmpty else {
            return Timeline(entries: [first], policy: .after(now.addingTimeInterval(Self.refreshInterval)))
        }

        func entry(at date: Date) -> BusEntry {
            BusEntry(date: date, buses: first.buses.map { $0.active(at: date) }, fetchedAt: first.fetchedAt, alert: first.alert)
        }

        // An entry each minute for the next hour, so "N min" counts down without
        // a fetch, plus one as each bus is due. Past the hour, or once the times
        // are stale, the next refresh takes over.
        var dates: Set<Date> = [now]
        var minute = now.addingTimeInterval(60)
        while minute < now.addingTimeInterval(60 * 60) {
            dates.insert(minute)
            minute += 60
        }
        for arrival in first.buses.flatMap(\.arrivals) {
            if let time = arrival.expected, time > now, time < now.addingTimeInterval(60 * 60) { dates.insert(time) }
        }
        let entries = dates.sorted().map(entry(at:))
        return Timeline(entries: entries, policy: .after(now.addingTimeInterval(Self.refreshInterval)))
    }

    private func trimmed(_ entry: BusEntry, to family: WidgetFamily) -> BusEntry {
        BusEntry(date: entry.date, buses: Array(entry.buses.prefix(BusEntry.capacity(of: family))),
                 fetchedAt: entry.fetchedAt, alert: entry.alert)
    }

    // MARK: Fetching

    /// One request per stop, asking only for the routes these favorites use there
    private func fetchEntry(for favorites: [FavoriteBus]) async -> BusEntry {
        let now = Date()
        guard !favorites.isEmpty else { return BusEntry(date: now, buses: [], fetchedAt: now) }

        let byStop = Dictionary(grouping: favorites, by: \.stopCode)
        var results: [String: (StopArrivals, Date)] = [:]
        await withTaskGroup(of: (String, StopArrivals?, Date).self) { group in
            for (code, list) in byStop {
                let routes = Array(Set(list.map(\.routeID))).sorted()
                group.addTask {
                    if let fresh = try? await BusTimeService.shared.arrivals(at: code, routes: routes) {
                        WidgetArrivalCache.save(fresh, for: code)
                        return (code, fresh, Date())
                    }
                    // No service: fall back to what was seen last, dimmed by its age
                    if let cached = WidgetArrivalCache.load(for: code) {
                        return (code, cached.arrivals, cached.fetchedAt)
                    }
                    return (code, nil, Date())
                }
            }
            for await (code, result, fetchedAt) in group {
                if let result { results[code] = (result, fetchedAt) }
            }
        }

        let buses = favorites.map { favorite -> WidgetBus in
            let all = results[favorite.stopCode]?.0.arrivals ?? []
            let mine = all.filter {
                $0.route == favorite.routeID && (favorite.direction == nil || $0.direction == favorite.direction)
            }
            let sorted = mine.sorted { ($0.time ?? .distantFuture) < ($1.time ?? .distantFuture) }
            return WidgetBus(favorite: favorite, arrivals: ArrivalGroup.liveFirst(sorted))
        }
        let fetchedAt = results.values.map(\.1).min() ?? now

        // The alert referenced by the most of these buses
        var counts: [String: Int] = [:]
        for bus in buses {
            for id in Set(bus.arrivals.flatMap { $0.alerts ?? [] }) { counts[id, default: 0] += 1 }
        }
        let allAlerts = results.values.flatMap { $0.0.alerts }
        let alert = counts.max { $0.value < $1.value }.flatMap { best in allAlerts.first { $0.id == best.key } }

        return BusEntry(date: now, buses: buses, fetchedAt: fetchedAt, alert: alert)
    }
}

/// The last times fetched for each stop, for when there's no connection
enum WidgetArrivalCache {
    private struct Cached: Codable {
        let arrivals: StopArrivals
        let fetchedAt: Date
    }

    private static func key(_ code: String) -> String { "widgetArrivals.\(code)" }

    static func save(_ arrivals: StopArrivals, for code: String) {
        if let data = try? JSONEncoder().encode(Cached(arrivals: arrivals, fetchedAt: Date())) {
            BusConfiguration.defaults.set(data, forKey: key(code))
        }
    }

    static func load(for code: String) -> (arrivals: StopArrivals, fetchedAt: Date)? {
        guard let data = BusConfiguration.defaults.data(forKey: key(code)),
              let cached = try? JSONDecoder().decode(Cached.self, from: data),
              Date().timeIntervalSince(cached.fetchedAt) < 2 * 60 * 60 else { return nil }
        return (cached.arrivals, cached.fetchedAt)
    }
}

// MARK: - Widgets

struct NowDepartingBusWidget: Widget {
    let kind = "NowDepartingBusWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: SelectFavoritesIntent.self, provider: BusTimelineProvider()) { entry in
            BusWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Favorite Buses")
        .description("The next buses for your favorites.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct NowDepartingBusLockScreenWidget: Widget {
    let kind = "NowDepartingBusLockScreenWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: SelectFavoritesIntent.self, provider: BusTimelineProvider()) { entry in
            BusAccessoryView(entry: entry)
        }
        .configurationDisplayName("Next Bus")
        .description("Minutes to your favorite bus.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular])
    }
}

@main
struct NowDepartingBusWidgetBundle: WidgetBundle {
    var body: some Widget {
        NowDepartingBusWidget()
        NowDepartingBusLockScreenWidget()
        BusLiveActivity()
    }
}
