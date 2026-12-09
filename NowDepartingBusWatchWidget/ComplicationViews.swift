//
//  ComplicationViews.swift
//  NowDepartingBusWatchWidget
//
//  How the complication draws in each family. All four lead with the route
//  and the next bus's minutes.
//

import SwiftUI
import WidgetKit

struct ComplicationEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ComplicationEntry

    var body: some View {
        Group {
            switch family {
            case .accessoryCorner: CornerComplication(entry: entry)
            case .accessoryRectangular: RectangularComplication(entry: entry)
            case .accessoryInline: InlineComplication(entry: entry)
            default: CircularComplication(entry: entry)
            }
        }
        .containerBackground(for: .widget) { Color.clear }
        // Straight to this bus's countdown; with no favorite yet, just the app
        .widgetURL(entry.favorite?.url)
    }
}

// MARK: - Text

extension ComplicationEntry {
    var routeName: String { favorite.map { BusRoute.shortName(for: $0.routeID) } ?? "" }

    var next: ArrivalDisplay? { arrivals.first?.displayState(now: date) }

    /// The buses after the next: "11m, 19m"
    var laterText: String? {
        let later = arrivals.dropFirst().prefix(2)
        return later.isEmpty ? nil : later.map { $0.displayState(now: date).shortText }.joined(separator: ", ")
    }

    /// What stands in for the minutes when no bus is coming
    var emptyText: String {
        switch status {
        case .offline: return "No connection"
        case .noBuses: return "No buses soon"
        // The times it had have passed and newer ones haven't come yet
        case .ok: return "No recent times"
        }
    }
}

// MARK: - Route tile

/// The route's tile. Tinted faces draw in one colour, where a filled tile would
/// swallow its number, so there it's an outline, as on the iPhone's tinted widgets.
struct ComplicationRouteTile: View {
    let routeID: String
    let style: RouteStyle
    var height: CGFloat = 24

    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        let fontSize = height * 0.55
        let label = HStack(spacing: fontSize * 0.15) {
            Text(BusRoute.shortName(for: routeID))
                .font(.system(size: fontSize, weight: .heavy))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            if let tag = style.tag {
                Text(tag)
                    .font(.system(size: fontSize * 0.68, weight: .black))
                    .foregroundStyle(renderingMode == .fullColor ? style.color : .black)
                    .frame(minWidth: fontSize * 0.85)
                    .background(.white, in: RoundedRectangle(cornerRadius: 2, style: .continuous))
            }
        }
        .padding(.horizontal, fontSize * 0.3)
        .frame(minHeight: height, maxHeight: height)

        if renderingMode == .fullColor {
            label
                .foregroundStyle(.white)
                .background(style.color, in: RoundedRectangle(cornerRadius: height * 0.26, style: .continuous))
        } else {
            label
                .overlay(RoundedRectangle(cornerRadius: height * 0.26, style: .continuous).strokeBorder(lineWidth: 1.5))
                .widgetAccentable()
        }
    }
}

/// Shown in place of a route before any favorite is saved
private struct NoBusGlyph: View {
    var size: CGFloat

    var body: some View {
        Image(systemName: "bus.fill")
            .font(.system(size: size, weight: .semibold))
            .widgetAccentable()
    }
}

// MARK: - Circular

/// The route over the next bus's minutes
struct CircularComplication: View {
    let entry: ComplicationEntry

    var body: some View {
        if let favorite = entry.favorite {
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 1) {
                    ComplicationRouteTile(routeID: favorite.routeID, style: entry.style, height: 17)
                        .frame(maxWidth: 40)
                    Text(entry.next?.shortText ?? "—")
                        .font(.system(size: 15, weight: .heavy))
                        .monospacedDigit()
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                }
                .padding(.horizontal, 3)
            }
            // Faces with room around the dial name the stop
            .widgetLabel(favorite.stopName)
        } else {
            ZStack {
                AccessoryWidgetBackground()
                NoBusGlyph(size: 18)
            }
            .widgetLabel("Add a favorite")
        }
    }
}

// MARK: - Corner

/// The minutes in the corner, with the route and the bus after along the curve
struct CornerComplication: View {
    let entry: ComplicationEntry

    var body: some View {
        if entry.favorite != nil {
            Text(entry.next?.shortText ?? "—")
                .font(.system(size: 20, weight: .heavy))
                .monospacedDigit()
                .minimumScaleFactor(0.6)
                .widgetAccentable()
                .widgetLabel(label)
        } else {
            NoBusGlyph(size: 20)
                .widgetLabel("Add a favorite")
        }
    }

    private var label: String {
        guard entry.next != nil else { return "\(entry.routeName) · \(entry.emptyText)" }
        guard let after = entry.arrivals.dropFirst().first else { return entry.routeName }
        return "\(entry.routeName) · then \(after.displayState(now: entry.date).shortText)"
    }
}

// MARK: - Rectangular

/// The route beside the stop, the next bus, and the two after it
struct RectangularComplication: View {
    let entry: ComplicationEntry

    var body: some View {
        if let favorite = entry.favorite {
            HStack(spacing: 8) {
                ComplicationRouteTile(routeID: favorite.routeID, style: entry.style, height: 26)
                    .frame(maxWidth: 62)
                VStack(alignment: .leading, spacing: 0) {
                    Text(favorite.stopName)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                    if let next = entry.next {
                        Text(next.text)
                            .font(.system(size: 22, weight: .heavy))
                            .monospacedDigit()
                            .widgetAccentable()
                        Text(entry.laterText.map { "then \($0)" } ?? headsign(favorite))
                            .font(.system(size: 13, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    } else {
                        Text(entry.emptyText)
                            .font(.system(size: 17, weight: .bold))
                        Text(headsign(favorite))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
        } else {
            HStack(spacing: 8) {
                NoBusGlyph(size: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Add a favorite")
                        .font(.system(size: 16, weight: .bold))
                    Text("Its next buses show here")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
        }
    }

    private func headsign(_ favorite: FavoriteBus) -> String {
        let text = entry.arrivals.first?.displayHeadsign ?? favorite.headsign
        return text.isEmpty ? " " : "To \(text)"
    }
}

// MARK: - Inline

/// One line: the route, the next bus, then the stop if it fits
struct InlineComplication: View {
    let entry: ComplicationEntry

    var body: some View {
        if let favorite = entry.favorite {
            let time = "\(entry.routeName) \(entry.next?.text ?? entry.emptyText)"
            // Narrow slots drop the stop rather than cut it off mid-word
            ViewThatFits {
                Text("\(time) · \(favorite.stopName)")
                Text("\(time) · \(BusStopName.crossStreet(favorite.stopName))")
                Text(time)
            }
        } else {
            Text("Add a favorite")
        }
    }
}

enum BusStopName {
    /// "E 14 St" from "1 Av / E 14 St", which tells stops on one avenue apart
    static func crossStreet(_ name: String) -> String {
        let parts = name.components(separatedBy: " / ")
        return parts.count > 1 ? parts[1] : name
    }
}

// MARK: - Previews

#Preview("Circular", as: .accessoryCircular) {
    NowDepartingBusComplication()
} timeline: {
    ComplicationEntry.sample()
    ComplicationEntry(date: Date(), favorite: nil, arrivals: [])
}

#Preview("Corner", as: .accessoryCorner) {
    NowDepartingBusComplication()
} timeline: {
    ComplicationEntry.sample()
}

#Preview("Rectangular", as: .accessoryRectangular) {
    NowDepartingBusComplication()
} timeline: {
    ComplicationEntry.sample()
    ComplicationEntry(date: Date(), favorite: ComplicationEntry.sample().favorite, arrivals: [], status: .noBuses)
}

#Preview("Inline", as: .accessoryInline) {
    NowDepartingBusComplication()
} timeline: {
    ComplicationEntry.sample()
}
