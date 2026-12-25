//
//  StopsMap.swift
//  Now Departing Bus
//
//  The stops ahead on a map, for choosing where to get off by where it is
//  rather than by its name. The stop picker and the ride screen both offer it
//  next to their list, and remember which one you like.
//

import SwiftUI
import MapKit

/// The stops as a list, or where they are on a map
enum StopsLayout: String, CaseIterable, Identifiable {
    case list, map

    /// Shared by the stop picker and the ride screen
    static let storageKey = "rideStopsLayout"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .list: return "List"
        case .map: return "Map"
        }
    }
}

struct StopsLayoutPicker: View {
    @Binding var layout: StopsLayout

    var body: some View {
        Picker("Show stops as", selection: $layout.animation(Motion.animation())) {
            ForEach(StopsLayout.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
    }
}

/// The line from where you got on to its last stop. Tap near a stop to pick it.
struct StopsMap: View {
    /// From where you got on to the end of the line, in order
    let line: [BusStop]
    /// The last stop reached; the ones after it can be picked
    let reached: Int
    /// Where you're getting off, as an index into `line`
    let destination: Int?
    /// Where the bus is, or nil once you've got off
    let bus: BusPlace?
    let routeID: String
    let direction: Int
    let style: RouteStyle
    /// Nil when there's nothing left to pick
    let onPick: ((BusStop) -> Void)?

    private var shapes: RouteShapes { .shared }
    /// The road from each stop to the next. Empty until the shapes are read, so the
    /// line doesn't start out straight and then jump onto the streets.
    @State private var legs: [RouteShapes.Leg] = []
    @State private var position: MapCameraPosition
    /// How far in the map is, in points on screen per metre
    @State private var scale: CGFloat = 0

    /// How far from a stop a tap still counts, in points
    private static let tapReach: CGFloat = 44
    /// Stops are about 250 metres apart, so from this scale on their names have room
    private static let namesScale: CGFloat = 0.3
    /// How close to the bus's badge or your stop a dot would cover it, in points
    private static let coverReach: CGFloat = 13

    init(line: [BusStop], reached: Int = 0, destination: Int?, bus: BusPlace?,
         routeID: String, direction: Int, style: RouteStyle, onPick: ((BusStop) -> Void)?) {
        self.line = line
        self.reached = reached
        self.destination = destination
        self.bus = bus
        self.routeID = routeID
        self.direction = direction
        self.style = style
        self.onPick = onPick
        _position = State(initialValue: Self.camera(line: line, reached: reached, destination: destination))
    }

    var body: some View {
        MapReader { proxy in
            Map(position: $position) {
                roads
                stops
                if let busCoordinate {
                    Annotation("", coordinate: busCoordinate) {
                        RouteBadgeMini(routeID: routeID, style: style)
                            .allowsHitTesting(false)
                    }
                    .annotationTitles(.hidden)
                }
                // Only draws once location is allowed; it never asks
                UserAnnotation()
            }
            .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
            .mapControls { MapCompass() }
            .onMapCameraChange(frequency: .onEnd) { context in
                measure(at: context.region.center, proxy: proxy)
            }
            .onTapGesture { point in pick(near: point, proxy: proxy) }
        }
        .task(id: line) {
            await shapes.loadIfNeeded()
            drawLegs()
        }
        .onChange(of: reached) { _, _ in
            // Keep the rest of the ride in view, unless you've moved the map yourself
            guard !position.positionedByUser else { return }
            withMotion { position = Self.camera(line: line, reached: reached, destination: destination) }
        }
    }

    private func drawLegs() {
        legs = shapes.legs(routeID: routeID, direction: direction, line: line)
    }

    /// On the road once it's known, at the last stop until then
    private var busCoordinate: CLLocationCoordinate2D? {
        guard let bus, line.indices.contains(bus.leg) else { return nil }
        guard legs.indices.contains(bus.leg) else { return line[bus.leg].coordinate }
        return RouteShapes.point(along: legs[bus.leg], at: bus.share)
    }

    /// Where a stop is marked: on the road, where the bus pulls up, rather than at the
    /// pole on the sidewalk. At the pole until the road is known.
    private func mark(_ i: Int) -> CLLocationCoordinate2D {
        if legs.indices.contains(i), let start = legs[i].first { return start }
        if legs.indices.contains(i - 1), let end = legs[i - 1].last { return end }
        return line[i].coordinate
    }

    /// Close enough in for every stop's name to have room
    private var showsNames: Bool { scale >= Self.namesScale }

    private func measure(at center: CLLocationCoordinate2D, proxy: MapProxy) {
        let north = CLLocationCoordinate2D(latitude: center.latitude + 0.001, longitude: center.longitude)
        guard let a = proxy.convert(center, to: .local), let b = proxy.convert(north, to: .local) else { return }
        scale = hypot(b.x - a.x, b.y - a.y) / 111.32
    }

    // MARK: Drawing

    /// Behind you in grey, your ride in the route's colour, and the rest of the line dimmed
    @MapContentBuilder
    private var roads: some MapContent {
        let end = destination ?? line.count - 1
        // The whole line, under the rest: added only once you've picked a stop, the map
        // could miss that the coloured part got shorter
        if !legs.isEmpty {
            MapPolyline(coordinates: legs.flatMap { $0 })
                .stroke(Color(white: 0.45), style: Self.stroke)
        }
        if reached > 0, reached <= legs.count {
            MapPolyline(coordinates: legs[..<reached].flatMap { $0 })
                .stroke(Color(white: 0.3), style: Self.stroke)
        }
        if reached < end, end <= legs.count {
            MapPolyline(coordinates: legs[reached..<end].flatMap { $0 })
                .stroke(style.color, style: Self.stroke)
        }
    }

    private static let stroke = StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round)

    @MapContentBuilder
    private var stops: some MapContent {
        ForEach(Array(line.enumerated()), id: \.offset) { i, stop in
            Annotation(label(stop), coordinate: mark(i), anchor: .center) {
                dot(i, stop: stop)
            }
            .annotationTitles(i == destination || (showsNames && i > reached) ? .visible : .hidden)
        }
    }

    private func dot(_ i: Int, stop: BusStop) -> some View {
        let isDestination = i == destination
        let canPick = onPick != nil && i > reached && !isDestination
        let size: CGFloat = isDestination ? 22 : 11
        let color = i <= reached && !isDestination ? Color(white: 0.4)
            : i > (destination ?? line.count) ? Color(white: 0.6) : style.color
        return Circle()
            .fill(isDestination ? Color.white : Color.black)
            .overlay(Circle().strokeBorder(color, lineWidth: isDestination ? 5 : 2.5))
            .frame(width: size, height: size)
            .opacity(isDestination || !covers(i) ? 1 : 0)
            // The map takes the taps and finds the nearest stop: the dots are too small to hit
            .allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityLabel(stop.name)
            .accessibilityAddTraits(isDestination ? .isSelected : [])
            .accessibilityAddTraits(canPick ? .isButton : [])
            .accessibilityAction { if canPick { onPick?(stop) } }
    }

    /// The map picks its own order for marks that overlap, and can put a stop's dot over
    /// the bus's badge or your stop, so a dot that close isn't drawn. It can still be tapped, and it's in the list.
    private func covers(_ i: Int) -> Bool {
        let here = mark(i)
        let place = CLLocation(latitude: here.latitude, longitude: here.longitude)
        return [busCoordinate, destination.map(mark)].compactMap { $0 }.contains { other in
            let metres = place.distance(from: CLLocation(latitude: other.latitude, longitude: other.longitude))
            return metres < 1 || metres * scale < Self.coverReach
        }
    }

    /// The cross street when the stop is on the same street as where you got on
    private func label(_ stop: BusStop) -> String {
        stop.street == line.first?.street ? stop.crossStreet : stop.name
    }

    // MARK: Picking

    private func pick(near point: CGPoint, proxy: MapProxy) {
        guard let onPick, reached + 1 < line.count else { return }
        let nearest = ((reached + 1)..<line.count).compactMap { i -> (stop: BusStop, distance: CGFloat)? in
            guard let p = proxy.convert(mark(i), to: .local) else { return nil }
            return (line[i], hypot(p.x - point.x, p.y - point.y))
        }
        .min { $0.distance < $1.distance }
        guard let nearest, nearest.distance <= Self.tapReach else { return }
        onPick(nearest.stop)
    }

    // MARK: Camera

    /// From the bus to your stop, or to the end of the line before you've picked one
    private static func camera(line: [BusStop], reached: Int, destination: Int?) -> MapCameraPosition {
        let end = destination ?? line.count - 1
        guard !line.isEmpty, end >= 0 else { return .automatic }
        let points = line[min(reached, end)...end].map { MKMapPoint($0.coordinate) }
        var rect = points.reduce(MKMapRect.null) { $0.union(MKMapRect(origin: $1, size: MKMapSize(width: 0, height: 0))) }
        // Room for the names at the edges, and never closer than a few blocks
        let least = 600 * MKMapPointsPerMeterAtLatitude(line[0].latitude)
        let dx = max(rect.width * 0.2, (least - rect.width) / 2)
        let dy = max(rect.height * 0.15, (least - rect.height) / 2)
        rect = rect.insetBy(dx: -dx, dy: -dy)
        return .rect(rect)
    }
}

/// Where the bus is: past a stop, some share of the way to the next
struct BusPlace: Equatable {
    /// The stop behind it, as an index into the line
    let leg: Int
    /// From 0 at that stop to 1 at the next
    var share: Double = 0
}

extension RideTracker.Ride {
    /// Where the bus is on the line between stops, from how far along it is
    var busPlace: BusPlace {
        guard along.count == line.count,
              let next = along.indices.first(where: { along[$0] > position }), next > 0 else {
            return BusPlace(leg: reached)
        }
        return BusPlace(leg: next - 1, share: max(0, position - along[next - 1]) / (along[next] - along[next - 1]))
    }
}
