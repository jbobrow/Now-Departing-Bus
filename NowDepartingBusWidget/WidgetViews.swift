//
//  WidgetViews.swift
//  NowDepartingBusWidget
//
//  Small, medium and large Home Screen widgets, and the Lock Screen's
//  circular and rectangular ones. Minutes are worked out against each
//  entry's date, so the per-minute entries count down between fetches.
//

import SwiftUI
import WidgetKit

// MARK: - Text for a bus

private extension WidgetBus {
    var style: RouteStyle {
        RouteStyle.forRoute(favorite.routeID, type: favorite.routeType)
    }

    func display(at date: Date) -> ArrivalDisplay {
        arrivals.first?.displayState(now: date) ?? .unknown
    }

    /// "11, 19": the two buses after the next
    func laterText(at date: Date) -> String {
        arrivals.dropFirst().prefix(2).map { $0.displayState(now: date).shortText }.joined(separator: ", ")
    }

    /// Where the next bus is: "3 stops" or "at stop", never miles. Only while the
    /// fetch is recent; a count from a while ago would mislead.
    func whereText(entry: BusEntry) -> String? {
        guard let first = arrivals.first, first.expected != nil,
              entry.date.timeIntervalSince(entry.fetchedAt) < 5 * 60 else { return nil }
        if first.isApproachingOrAtStop { return first.distanceText?.lowercased() }
        if let stops = first.stopsAway {
            if stops == 0 { return "at stop" }
            return stops == 1 ? "1 stop" : "\(stops) stops"
        }
        return nil
    }

    /// "3 stops · 11m, 19m"
    func detailText(entry: BusEntry) -> String {
        let later = laterText(at: entry.date)
        let parts = [whereText(entry: entry), later.isEmpty ? nil : later].compactMap { $0 }
        if parts.isEmpty, display(at: entry.date).isScheduled { return "scheduled" }
        return parts.joined(separator: " · ")
    }

    var shortRouteName: String {
        BusRoute.shortName(for: favorite.routeID) + (style.tag.map { $0 == "+" ? "+" : " \($0)" } ?? "")
    }
}

// MARK: - Home Screen

struct BusWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: BusEntry

    var body: some View {
        Group {
            if entry.isEmpty {
                EmptyWidgetView()
            } else {
                switch family {
                case .systemSmall: SmallBusWidget(entry: entry)
                case .systemLarge: ListBusWidget(entry: entry, showsAlert: true)
                default: ListBusWidget(entry: entry, showsAlert: false)
                }
            }
        }
        .containerBackground(for: .widget) { Color.black }
        // Rows link to their own favorite; anywhere else opens the first
        .widgetURL(entry.buses.first?.favorite.url)
    }
}

struct SmallBusWidget: View {
    let entry: BusEntry

    var body: some View {
        if let bus = entry.buses.first {
            let display = bus.display(at: entry.date)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    WidgetRouteTile(routeID: bus.favorite.routeID, style: display.isScheduled ? bus.style.greyed() : bus.style, height: 34)
                    Spacer(minLength: 4)
                    // Only once the times are a minute old, so a fresh widget stays quiet
                    if entry.date.timeIntervalSince(entry.fetchedAt) >= 60 {
                        UpdatedText(entry: entry, suffix: " ago")
                            .multilineTextAlignment(.trailing)
                    }
                }
                Spacer(minLength: 2)
                Text(display.text)
                    .font(.system(size: 34, weight: .heavy))
                    .tracking(-0.5)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .foregroundStyle(display.isScheduled ? .secondary : .primary)
                    .opacity(entry.isStale ? 0.5 : 1)
                let detail = bus.detailText(entry: entry)
                if !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(white: 0.8))
                        .lineLimit(1)
                        .opacity(entry.isStale ? 0.5 : 1)
                }
                Spacer(minLength: 2)
                Text(bus.favorite.stopName)
                    .font(.system(size: 12, weight: .bold))
                    .lineLimit(1)
                if !bus.favorite.headsign.isEmpty {
                    Text("To \(bus.favorite.headsign)")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .foregroundStyle(.white)
        }
    }
}

/// Medium (two favorites) and large (four, plus the alert that touches them)
struct ListBusWidget: View {
    let entry: BusEntry
    let showsAlert: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if showsAlert {
                UpdatedText(entry: entry, prefix: "Updated")
                    .padding(.bottom, 4)
            }
            ForEach(Array(entry.buses.enumerated()), id: \.element.id) { index, bus in
                if index > 0 {
                    Rectangle().fill(Color(white: 0.17)).frame(height: 1)
                }
                linked(BusRow(bus: bus, entry: entry), to: bus.favorite.url)
                    .frame(maxHeight: .infinity)
            }
            if showsAlert, let alert = entry.alert {
                (Text("▲ ").foregroundStyle(Color(hex: 0xFFC53D)) + Text(alert.summary))
                    .font(.system(size: 11))
                    .foregroundStyle(Color(white: 0.6))
                    .lineLimit(2)
                    .padding(.top, 6)
            }
            if !showsAlert {
                UpdatedText(entry: entry, prefix: "Updated")
                    .frame(maxWidth: .infinity)
                    .padding(.top, 2)
            }
        }
        .foregroundStyle(.white)
    }

    @ViewBuilder
    private func linked(_ row: some View, to url: URL?) -> some View {
        if let url { Link(destination: url) { row } } else { row }
    }
}

struct BusRow: View {
    let bus: WidgetBus
    let entry: BusEntry

    var body: some View {
        let display = bus.display(at: entry.date)
        HStack(spacing: 10) {
            WidgetRouteTile(routeID: bus.favorite.routeID, style: display.isScheduled ? bus.style.greyed() : bus.style, height: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(bus.favorite.stopName)
                    .font(.system(size: 13, weight: .bold))
                    .lineLimit(1)
                if !bus.favorite.headsign.isEmpty {
                    Text("To \(bus.favorite.headsign)")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 0) {
                Text(display.text)
                    .font(.system(size: 19, weight: .heavy))
                    .monospacedDigit()
                    .lineLimit(1)
                    .foregroundStyle(display.isScheduled ? .secondary : .primary)
                let detail = bus.detailText(entry: entry)
                if !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .opacity(entry.isStale ? 0.5 : 1)
        }
    }
}

struct EmptyWidgetView: View {
    var body: some View {
        VStack(spacing: 6) {
            Text("♡")
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(Color(hex: 0x4D8BFF))
            Text("Add a favorite in the app")
                .font(.system(size: 13, weight: .semibold))
                .multilineTextAlignment(.center)
                .foregroundStyle(.white)
        }
    }
}

/// "Updated 3 min ago", counting by itself
struct UpdatedText: View {
    let entry: BusEntry
    var prefix: String? = nil
    var suffix = ""

    var body: some View {
        Group {
            if let prefix {
                Text("\(prefix) ") + Text(entry.fetchedAt, style: .relative) + Text(" ago")
            } else {
                Text(entry.fetchedAt, style: .relative) + Text(suffix)
            }
        }
        .font(.system(size: 10))
        .foregroundStyle(entry.isStale ? Color(hex: 0xFFC53D).opacity(0.8) : Color(white: 0.5))
        .lineLimit(1)
    }
}

// MARK: - Route tile

/// The route's rounded tile. Tinted and clear Home Screens draw the widget in
/// one tint, where a filled tile would swallow its number, so there it's an
/// outline in the accent tint.
struct WidgetRouteTile: View {
    let routeID: String
    let style: RouteStyle
    var height: CGFloat = 30

    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        let fontSize = height * 0.5
        let label = HStack(spacing: fontSize * 0.2) {
            Text(BusRoute.shortName(for: routeID))
                .font(.system(size: fontSize, weight: .heavy))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if let tag = style.tag {
                Text(tag)
                    .font(.system(size: fontSize * 0.68, weight: .black))
                    .foregroundStyle(renderingMode == .fullColor ? style.color : .black)
                    .frame(minWidth: fontSize * 0.9)
                    .padding(.vertical, 1)
                    .background(.white, in: RoundedRectangle(cornerRadius: 3, style: .continuous))
            }
        }
        .padding(.horizontal, fontSize * 0.45)
        .frame(minWidth: height * 1.55, minHeight: height, maxHeight: height)

        Group {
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
        // "M15 Select Bus Service", not "M15 plus"
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenName)
    }

    private var spokenName: String {
        let short = BusRoute.shortName(for: routeID)
        switch style.tag {
        case "+": return "\(short) Select Bus Service"
        case "L": return "\(short) Limited"
        case "R": return "\(short) Rush"
        default: return short
        }
    }
}

// MARK: - Lock Screen

struct BusAccessoryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: BusEntry

    var body: some View {
        Group {
            if let bus = entry.buses.first {
                switch family {
                case .accessoryCircular: circular(bus)
                default: rectangular(bus)
                }
            } else {
                Text(family == .accessoryCircular ? "♡" : "Add a favorite in the app")
                    .font(.system(size: 12, weight: .semibold))
            }
        }
        .containerBackground(for: .widget) { Color.clear }
        .widgetURL(entry.buses.first?.favorite.url)
    }

    private func circular(_ bus: WidgetBus) -> some View {
        let display = bus.display(at: entry.date)
        return ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: -1) {
                Text(bus.shortRouteName)
                    .font(.system(size: 11, weight: .heavy))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .widgetAccentable()
                switch display {
                case .minutes(let m):
                    Text("\(m)").font(.system(size: 22, weight: .heavy)).monospacedDigit()
                    Text("min").font(.system(size: 10, weight: .semibold))
                case .now:
                    Text("Now").font(.system(size: 17, weight: .heavy))
                default:
                    Text(display.shortText).font(.system(size: 14, weight: .heavy)).minimumScaleFactor(0.6)
                }
            }
            .padding(.horizontal, 4)
            .opacity(entry.isStale ? 0.5 : 1)
        }
    }

    private func rectangular(_ bus: WidgetBus) -> some View {
        let display = bus.display(at: entry.date)
        let detail = bus.detailText(entry: entry)
        return VStack(alignment: .leading, spacing: 0) {
            (Text(bus.shortRouteName + "  ").fontWeight(.heavy) + Text(display.text).fontWeight(.heavy))
                .font(.system(size: 17))
                .widgetAccentable()
                .lineLimit(1)
            Text(detail.isEmpty ? (bus.favorite.headsign.isEmpty ? " " : "To \(bus.favorite.headsign)") : detail)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
            Text(bus.favorite.stopName)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .opacity(entry.isStale ? 0.5 : 1)
    }
}

// MARK: - Previews

#Preview("Small", as: .systemSmall) {
    NowDepartingBusWidget()
} timeline: {
    BusEntry.sample()
}

#Preview("Large", as: .systemLarge) {
    NowDepartingBusWidget()
} timeline: {
    BusEntry.sample()
}

#Preview("Rectangular", as: .accessoryRectangular) {
    NowDepartingBusLockScreenWidget()
} timeline: {
    BusEntry.sample()
}
