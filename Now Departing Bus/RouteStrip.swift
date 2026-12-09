//
//  RouteStrip.swift
//  Now Departing Bus
//
//  The stops before yours, with the next buses drawn where they are. It
//  starts folded into one row (where the next bus is), so the buttons below
//  are on screen when the page opens; a tap opens the six stops (remembered).
//  A bus "N stops away" is past the stop N before yours, on its way to the
//  next one.
//

import SwiftUI

struct RouteStrip: View {
    let route: BusRoute
    let stopCode: String
    let direction: Int?
    let arrivals: [Arrival]
    let style: RouteStyle

    @ObservedObject private var index = StopIndex.shared
    @AppStorage("routeStripExpanded") private var expanded = false

    static let stopsShown = 6
    private let rowHeight: CGFloat = 30
    private let lineX: CGFloat = 26

    private struct Marker: Identifiable {
        let id: String
        /// Rows from the top, at a stop's dot or halfway between two
        let position: CGFloat
    }

    var body: some View {
        if let direction = route.direction(serving: stopCode, preferring: direction),
           let here = direction.stops.firstIndex(of: stopCode) {
            let start = max(0, here - Self.stopsShown)
            let codes = Array(direction.stops[start...min(here + 1, direction.stops.count - 1)])
            let hereRow = here - start
            let markers = markers(hereRow: hereRow)
            // With no bus on the strip, say how far back the next one is
            let beyond = markers.isEmpty ? arrivals.first(where: { ($0.stopsAway ?? 0) > hereRow && $0.expected != nil }) : nil

            if !expanded {
                folded(hereRow: here - start)
            } else {
            VStack(alignment: .leading, spacing: 8) {
                if let beyond {
                    Text(beyondText(beyond))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.leading, lineX + 18)
                }
                ZStack(alignment: .topLeading) {
                    // The road
                    Rectangle()
                        .fill(Color(white: 0.2))
                        .frame(width: 3, height: rowHeight * CGFloat(codes.count - 1))
                        .offset(x: lineX - 1.5, y: rowHeight / 2)

                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(codes.enumerated()), id: \.offset) { row, code in
                            stopRow(code: code, isHere: row == hereRow, isPast: row > hereRow)
                        }
                    }

                    ForEach(markers) { marker in
                        RouteBadgeMini(routeID: route.id, style: style)
                            .position(x: lineX, y: rowHeight * (marker.position + 0.5))
                            .transition(.opacity)
                    }
                }
                .frame(height: rowHeight * CGFloat(codes.count))
                .clipped()

                HStack(spacing: 6) {
                    Image(systemName: "chevron.up")
                    Text("Hide stops")
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color(white: 0.5))
                .padding(.leading, lineX + 18)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { withAnimation(.snappy) { expanded = false } }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilitySummary(hereRow: hereRow))
            .accessibilityHint("Hides the stops")
            .accessibilityAddTraits(.isButton)
            }
        }
    }

    /// One row: where the next bus is, and a way to see the stops
    private func folded(hereRow: Int) -> some View {
        let next = arrivals.first(where: { $0.expected != nil && $0.stopsAway != nil })
        return Button {
            withAnimation(.snappy) { expanded = true }
        } label: {
            HStack(spacing: 10) {
                RouteBadgeMini(routeID: route.id, style: style)
                Text(foldedText(next))
                    .font(.subheadline)
                    .foregroundStyle(Color(white: 0.75))
                    .lineLimit(1)
                Spacer(minLength: 8)
                HStack(spacing: 4) {
                    Text("Stops")
                    Image(systemName: "chevron.down")
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color(white: 0.5))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(Color(white: 0.085), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(foldedText(next))
        .accessibilityHint("Shows the stops before yours")
    }

    private func foldedText(_ next: Arrival?) -> String {
        guard let next, let away = next.stopsAway else { return "No live bus position yet" }
        if away == 0 || next.isApproachingOrAtStop { return "Next bus is at your stop" }
        if let name = Self.stopName(back: away, from: route, stopCode: stopCode, direction: direction, index: index) {
            return away == 1 ? "Next bus 1 stop back, after \(name)" : "Next bus \(away) stops back, after \(name)"
        }
        return away == 1 ? "Next bus 1 stop back" : "Next bus \(away) stops back"
    }

    /// The stop a bus `back` stops away has just passed
    private static func stopName(back: Int, from route: BusRoute, stopCode: String, direction: Int?, index: StopIndex) -> String? {
        guard let dir = route.direction(serving: stopCode, preferring: direction),
              let here = dir.stops.firstIndex(of: stopCode), here - back >= 0,
              let stop = index.stop(dir.stops[here - back]) else { return nil }
        if let mine = index.stop(stopCode), mine.street == stop.street { return stop.crossStreet }
        return stop.name
    }

    private func stopRow(code: String, isHere: Bool, isPast: Bool) -> some View {
        HStack(spacing: 0) {
            ZStack {
                Circle()
                    .fill(isHere ? Color.white : Color.black)
                    .frame(width: isHere ? 13 : 10, height: isHere ? 13 : 10)
                Circle()
                    .strokeBorder(isHere ? Color.white : Color(white: 0.32), lineWidth: 2)
                    .frame(width: isHere ? 13 : 10, height: isHere ? 13 : 10)
            }
            .frame(width: lineX * 2)
            Text(isHere ? "\(label(code)) · you" : label(code))
                .font(.subheadline.weight(isHere ? .bold : .regular))
                .foregroundStyle(isHere ? Color.white : Color(white: isPast ? 0.38 : 0.62))
                .lineLimit(1)
                .contentTransition(.opacity)
        }
        .frame(height: rowHeight)
    }

    /// The cross street when the stop is on the same street as yours
    private func label(_ code: String) -> String {
        guard let stop = index.stop(code) else { return code }
        if let here = index.stop(stopCode), here.street == stop.street { return stop.crossStreet }
        return stop.name
    }

    private func markers(hereRow: Int) -> [Marker] {
        // Keyed by order, not by bus, so the first marker slides to where the
        // next first bus is (crossing the street, or a bus leaving)
        let positions = arrivals.compactMap { arrival -> CGFloat? in
            guard arrival.expected != nil, let away = arrival.stopsAway, away <= hereRow else { return nil }
            if away == 0 || arrival.isApproachingOrAtStop && away <= 1 {
                return CGFloat(hereRow) - (away == 0 ? 0 : 0.5)
            }
            // Past the stop `away` before yours, heading to the next
            return CGFloat(hereRow - away) + 0.5
        }
        return positions.enumerated().map { Marker(id: "\($0.offset)", position: $0.element) }
    }

    private func beyondText(_ arrival: Arrival) -> String {
        "Next bus \(arrival.stopsAway ?? 0) stops back"
    }

    private func accessibilitySummary(hereRow: Int) -> String {
        let close = arrivals.compactMap { $0.stopsAway }.filter { $0 <= hereRow }
        if close.isEmpty { return "No buses within \(hereRow) stops" }
        return "Buses " + close.map { $0 == 1 ? "1 stop away" : "\($0) stops away" }.joined(separator: ", ")
    }
}

/// A small bus on the route strip
struct RouteBadgeMini: View {
    let routeID: String
    let style: RouteStyle

    var body: some View {
        Text(BusRoute.shortName(for: routeID))
            .font(.system(size: 9, weight: .heavy))
            .lineLimit(1)
            .foregroundStyle(.white)
            .padding(.horizontal, 4)
            .frame(minWidth: 30, minHeight: 18)
            .background(style.color, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(.black, lineWidth: 2.5).padding(-2.5))
    }
}
