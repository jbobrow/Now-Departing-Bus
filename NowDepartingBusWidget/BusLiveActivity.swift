//
//  BusLiveActivity.swift
//  NowDepartingBusWidget
//
//  The Live Activity on the Lock Screen and in the Dynamic Island: waiting
//  for a bus (minutes, stops away, a bar that fills as it comes) or riding
//  one (stops to go, and a call when yours is next).
//

import ActivityKit
import SwiftUI
import WidgetKit

private typealias State = BusActivityAttributes.ContentState

/// A countdown the system keeps running between updates. Live Activities can't
/// tick a TimelineView, and their renderer only knows Apple's built-in formats,
/// so "in 8 minutes" is as close as it gets to "8 min" (see the subway app).
private func countdown(to date: Date) -> Text {
    if #available(iOS 18.0, *) {
        return Text(.currentDate, format: .reference(to: date, allowedFields: [.minute, .second], maxFieldCount: 1))
    } else {
        return Text(timerInterval: Date.now...max(Date.now, date), countsDown: true, showsHours: false)
    }
}

private let gold = Color(hex: 0xFFC53D)

private extension BusActivityAttributes {
    var style: RouteStyle { RouteStyle.forRoute(routeID, type: routeType.flatMap(RouteType.init(rawValue:))) }
}

private extension State {
    /// "then 12m, 19m", as of the last update
    var laterText: String? {
        let later = arrivals.dropFirst().prefix(2).map { max(0, Int($0.timeIntervalSince(updated) / 60)) }
        return later.isEmpty ? nil : "then " + later.map { "\($0)m" }.joined(separator: ", ")
    }

    var stopsAwayText: String? {
        guard let stopsAway else { return nil }
        switch stopsAway {
        case 0: return "At the stop"
        case 1: return "1 stop away"
        default: return "\(stopsAway) stops away"
        }
    }

    var stopsLeftText: String {
        switch phase {
        case .arrived: return "You're here"
        case .getOffNext: return "Next stop"
        default:
            let left = stopsLeft ?? 0
            return left == 1 ? "1 stop" : "\(left) stops"
        }
    }

    var crowding: Occupancy? { occupancy.flatMap(Occupancy.init(rawValue:)) }
}

// MARK: - Pieces

private struct Bar: View {
    let progress: Double
    let color: Color

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.18))
                Capsule().fill(color)
                    .frame(width: max(6, geometry.size.width * progress))
            }
        }
        .frame(height: 6)
        // The stops and minutes say the same in words
        .accessibilityHidden(true)
    }
}

/// The big number: minutes while waiting, stops while riding
private struct Headline: View {
    let attributes: BusActivityAttributes
    let state: State
    let size: CGFloat

    var body: some View {
        switch state.phase {
        case .waiting:
            if let next = state.arrivals.first, next > state.updated.addingTimeInterval(-60) {
                countdown(to: next)
                    .font(.system(size: size, weight: .heavy))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .multilineTextAlignment(.trailing)
            } else {
                Text("—").font(.system(size: size, weight: .heavy)).foregroundStyle(.secondary)
            }
        case .departed:
            Text("Departed")
                .font(.system(size: size * 0.75, weight: .heavy))
                .foregroundStyle(.secondary)
        case .riding, .getOffNext, .arrived:
            Text(state.stopsLeftText)
                .font(.system(size: size, weight: .heavy))
                .foregroundStyle(state.phase == .getOffNext ? gold : .white)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
    }
}

/// Ends the activity (and a ride's location) without opening the app
private struct EndButton: View {
    var body: some View {
        Button(intent: EndBusActivityIntent()) {
            Text("End")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.18), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("End")
        .accessibilityHint("Ends this Live Activity")
    }
}

// MARK: - Lock Screen

private struct LockScreenView: View {
    let context: ActivityViewContext<BusActivityAttributes>

    private var attributes: BusActivityAttributes { context.attributes }
    private var state: State { context.state }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                WidgetRouteTile(routeID: attributes.routeID, style: attributes.style, height: 34)
                VStack(alignment: .leading, spacing: 1) {
                    if let destination = attributes.destinationName {
                        Text(state.phase == .getOffNext ? "Get off at" : state.phase == .arrived ? "Arrived at" : "Riding to")
                            .font(.caption)
                            .foregroundStyle(state.phase == .getOffNext ? gold : .white.opacity(0.6))
                        Text(destination)
                            .font(.headline)
                            .lineLimit(1)
                    } else {
                        Text("To \(attributes.headsign)")
                            .font(.headline)
                            .lineLimit(1)
                        Text(attributes.stopName)
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.6))
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if state.phase != .departed && state.phase != .arrived { EndButton() }
            }
            HStack(alignment: .lastTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    if attributes.isRide {
                        if let next = state.nextStop, state.phase == .riding {
                            Text("Next: \(next)").lineLimit(1)
                        }
                        if let eta = state.eta, state.phase != .arrived {
                            (Text("Arrive ") + Text(eta, style: .time)).lineLimit(1)
                        } else {
                            Text("To \(attributes.headsign)").lineLimit(1)
                        }
                    } else {
                        if let away = state.stopsAwayText {
                            Text([away, state.crowding?.label].compactMap { $0 }.joined(separator: " · "))
                                .lineLimit(1)
                        }
                        if let later = state.laterText, state.phase == .waiting {
                            Text(later).monospacedDigit()
                        }
                    }
                }
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.65))
                .opacity(context.isStale ? 0.5 : 1)
                Spacer(minLength: 0)
                Headline(attributes: attributes, state: state, size: 32)
                    .opacity(context.isStale ? 0.45 : 1)
            }
            Bar(progress: state.progress, color: state.phase == .getOffNext ? gold : attributes.style.color)
        }
        .padding(16)
        .activityBackgroundTint(Color.black)
        .activitySystemActionForegroundColor(.white)
        .widgetURL(attributes.url)
    }
}

// MARK: - Activity

struct BusLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: BusActivityAttributes.self) { context in
            LockScreenView(context: context)
        } dynamicIsland: { context in
            let attributes = context.attributes
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    WidgetRouteTile(routeID: attributes.routeID, style: attributes.style, height: 30)
                        .padding(.leading, 4)
                        .frame(maxHeight: .infinity)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Headline(attributes: attributes, state: state, size: 26)
                        .opacity(context.isStale ? 0.45 : 1)
                        .padding(.trailing, 4)
                        .frame(maxHeight: .infinity)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Text(attributes.destinationName.map { "To \($0)" } ?? attributes.stopName)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(state.phase == .getOffNext ? gold : .white)
                            if !attributes.isRide {
                                Text("To \(attributes.headsign)")
                                    .font(.system(size: 13))
                                    .foregroundStyle(.white.opacity(0.6))
                            }
                        }
                        .lineLimit(1)
                        Bar(progress: state.progress, color: state.phase == .getOffNext ? gold : attributes.style.color)
                        HStack {
                            if attributes.isRide {
                                if let next = state.nextStop, state.phase == .riding { Text("Next: \(next)").lineLimit(1) }
                                Spacer(minLength: 0)
                                if let eta = state.eta, state.phase != .arrived {
                                    Text(eta, style: .time).monospacedDigit()
                                }
                            } else {
                                if let away = state.stopsAwayText { Text(away) }
                                Spacer(minLength: 0)
                                if let later = state.laterText, state.phase == .waiting { Text(later).monospacedDigit() }
                            }
                            if state.phase != .departed && state.phase != .arrived { EndButton() }
                        }
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.65))
                    }
                    .padding(.horizontal, 4)
                    .widgetURL(attributes.url)
                }
            } compactLeading: {
                WidgetRouteTile(routeID: attributes.routeID, style: attributes.style, height: 20)
            } compactTrailing: {
                Group {
                    if attributes.isRide {
                        Text(state.phase == .getOffNext ? "Next" : state.phase == .arrived ? "Here" : "\(state.stopsLeft ?? 0) stops")
                            .foregroundStyle(state.phase == .getOffNext ? gold : .white)
                    } else if state.phase == .waiting, let next = state.arrivals.first {
                        countdown(to: next)
                            .monospacedDigit()
                            .multilineTextAlignment(.trailing)
                    } else {
                        Text("Gone").foregroundStyle(.secondary)
                    }
                }
                .font(.system(size: 15, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            } minimal: {
                WidgetRouteTile(routeID: attributes.routeID, style: attributes.style, height: 18)
            }
            .keylineTint(attributes.style.color)
            .widgetURL(attributes.url)
        }
    }
}
