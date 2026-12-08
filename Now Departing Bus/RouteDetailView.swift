//
//  RouteDetailView.swift
//  Now Departing Bus
//
//  A route's stops in each direction, with the one nearest you picked out,
//  and the press-and-hold peek from the Routes grid.
//

import SwiftUI
import CoreLocation

struct RouteDetailView: View {
    let route: BusRoute
    @EnvironmentObject private var locationManager: LocationManager
    @ObservedObject private var index = StopIndex.shared
    @State private var directionID: Int?

    private var style: RouteStyle { .forType(route.type) }

    private var direction: RouteDirection? {
        route.directions.first { $0.id == directionID } ?? initialDirection
    }

    /// The direction whose nearest stop is closest to you, else the first
    private var initialDirection: RouteDirection? {
        RoutePeek.nearestStop(on: route, to: locationManager.location)?.direction ?? route.directions.first
    }

    private func nearestCode(in direction: RouteDirection) -> String? {
        guard let location = locationManager.location else { return nil }
        return direction.stops.compactMap { index.stop($0) }
            .min { $0.location.distance(from: location) < $1.location.distance(from: location) }?.code
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    if route.directions.count > 1 {
                        Picker("Direction", selection: Binding(
                            get: { direction?.id ?? 0 },
                            set: { directionID = $0 }
                        )) {
                            ForEach(route.directions, id: \.id) { d in
                                Text("To \(d.displayHeadsign)").tag(d.id)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                    if let direction {
                        stopList(direction)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle(route.name)
            .navigationBarTitleDisplayMode(.inline)
            .task(id: direction?.id) {
                guard let direction, let code = nearestCode(in: direction) else { return }
                try? await Task.sleep(nanoseconds: 150_000_000)
                withAnimation { proxy.scrollTo(code, anchor: .center) }
            }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            RouteBadge(routeID: route.id, style: style, size: .large)
            VStack(alignment: .leading, spacing: 3) {
                Text(route.longName)
                    .font(.headline)
                if let via = route.via, !via.isEmpty {
                    Text(via)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if !route.runs(within: 3600) {
                    Text("No service in the next hour")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color(hex: 0xFFC53D))
                        .padding(.top, 2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 8)
    }

    private func stopList(_ direction: RouteDirection) -> some View {
        let nearest = nearestCode(in: direction)
        let codes = direction.stops
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(codes.enumerated()), id: \.offset) { i, code in
                let stop = index.stop(code)
                NavigationLink(value: CountdownTarget(stopCode: code, routeID: route.id, direction: direction.id)) {
                    HStack(spacing: 14) {
                        // The line, with a dot for each stop
                        ZStack {
                            Rectangle()
                                .fill(style.color.opacity(0.85))
                                .frame(width: 4)
                                .padding(.top, i == 0 ? 22 : 0)
                                .padding(.bottom, i == codes.count - 1 ? 22 : 0)
                            Circle()
                                .fill(code == nearest ? Color.white : Color.black)
                                .frame(width: code == nearest ? 14 : 10, height: code == nearest ? 14 : 10)
                                .overlay(Circle().strokeBorder(code == nearest ? Color.white : style.color, lineWidth: 2.5))
                        }
                        .frame(width: 20)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(stop?.name ?? code)
                                .font(.subheadline.weight(code == nearest ? .bold : .regular))
                                .foregroundStyle(code == nearest ? Color.white : Color(white: 0.8))
                                .lineLimit(1)
                            if code == nearest, let stop, let location = locationManager.location {
                                (Text("Nearest stop · ") + WalkTime.format(WalkTime.estimatedSeconds(stop.location.distance(from: location))))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .favoriteMenu(stopCode: code, routeID: route.id, direction: direction.id,
                              headsign: direction.displayHeadsign)
                .id(code)
            }
        }
    }
}

// MARK: - Peek

/// The press-and-hold preview of a route tile: its nearest stop in each
/// direction and the next buses there
struct RoutePeek: View {
    let route: BusRoute
    let location: CLLocation?

    static func nearestStop(on route: BusRoute, to location: CLLocation?) -> (stop: BusStop, direction: RouteDirection, meters: Double)? {
        nearestStops(on: route, to: location).first
    }

    /// The nearest stop for each direction, nearest first
    static func nearestStops(on route: BusRoute, to location: CLLocation?) -> [(stop: BusStop, direction: RouteDirection, meters: Double)] {
        guard let location else { return [] }
        let index = StopIndex.shared
        return route.directions.compactMap { direction in
            direction.stops.compactMap { index.stop($0) }
                .map { (stop: $0, direction: direction, meters: $0.location.distance(from: location)) }
                .min { $0.meters < $1.meters }
        }
        .sorted { $0.meters < $1.meters }
    }

    var body: some View {
        let style = RouteStyle.forType(route.type)
        let nearest = Self.nearestStops(on: route, to: location)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                RouteBadge(routeID: route.id, style: style, size: .large)
                VStack(alignment: .leading, spacing: 2) {
                    Text(route.longName)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                    if let via = route.via, !via.isEmpty {
                        Text(via).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
            if nearest.isEmpty {
                Text(location == nil ? "Turn on location to see the nearest stop." : "No stops found.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ForEach(nearest, id: \.stop.code) { item in
                PeekStopRow(route: route, stop: item.stop, direction: item.direction, meters: item.meters)
            }
        }
        .padding(16)
        .frame(width: 340, alignment: .leading)
        .background(Color(white: 0.06))
        .environment(\.colorScheme, .dark)
    }
}

private struct PeekStopRow: View {
    let route: BusRoute
    let stop: BusStop
    let direction: RouteDirection
    let meters: Double
    @StateObject private var model: StopModel

    init(route: BusRoute, stop: BusStop, direction: RouteDirection, meters: Double) {
        self.route = route
        self.stop = stop
        self.direction = direction
        self.meters = meters
        _model = StateObject(wrappedValue: StopModel(code: stop.code, routes: [route.id]))
    }

    private var group: ArrivalGroup? {
        model.groups.first { $0.routeID == route.id && $0.direction == direction.id }
            ?? model.groups.first { $0.routeID == route.id }
    }

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("To \(direction.displayHeadsign)")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                (Text("\(stop.name) · ") + WalkTime.format(WalkTime.estimatedSeconds(meters)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 2) {
                if let first = group?.first {
                    let display = first.displayState()
                    Text(display.text)
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(display.isScheduled ? .secondary : .primary)
                    let later = group?.arrivals.dropFirst().prefix(2).map { $0.displayState().shortText } ?? []
                    if !later.isEmpty {
                        Text(later.joined(separator: ", "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else if model.loaded {
                    Text("—").font(.system(size: 19, weight: .bold)).foregroundStyle(.secondary)
                } else {
                    ProgressView()
                }
            }
        }
        .padding(12)
        .background(Color(white: 0.11), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .task { await model.refresh() }
    }
}
