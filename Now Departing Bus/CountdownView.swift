//
//  CountdownView.swift
//  Now Departing Bus
//
//  One bus, one number: the next bus on a route at a stop, how far away it
//  is, and where the next few are along the route.
//

import SwiftUI
import MapKit

struct CountdownTarget: Hashable {
    let stopCode: String
    let routeID: String
    let direction: Int?
    /// What the last screen already knew, shown until the first fetch lands
    var initialArrivals: [Arrival] = []

    init(stopCode: String, routeID: String, direction: Int?, initialArrivals: [Arrival] = []) {
        self.stopCode = stopCode
        self.routeID = routeID
        self.direction = direction
        self.initialArrivals = initialArrivals
    }

    init(group: ArrivalGroup) {
        self.init(stopCode: group.stopCode, routeID: group.routeID, direction: group.direction,
                  initialArrivals: group.arrivals)
    }

    init(favorite: FavoriteBus) {
        self.init(stopCode: favorite.stopCode, routeID: favorite.routeID, direction: favorite.direction)
    }
}

@MainActor
final class CountdownModel: ObservableObject {
    @Published private(set) var target: CountdownTarget
    @Published private(set) var arrivals: [Arrival]
    @Published private(set) var alerts: [ServiceAlert] = []
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var failed = false

    init(target: CountdownTarget) {
        self.target = target
        self.arrivals = ArrivalGroup.liveFirst(target.initialArrivals)
    }

    /// What each side last showed, so crossing back is instant
    private var seen: [String: (arrivals: [Arrival], alerts: [ServiceAlert], updated: Date?)] = [:]

    private static func key(_ t: CountdownTarget) -> String {
        "\(t.stopCode)|\(t.routeID)|\(t.direction.map(String.init) ?? "-")"
    }

    /// Switch to the stop across the street, on the same screen
    func cross(to next: CountdownTarget) {
        seen[Self.key(target)] = (arrivals, alerts, lastUpdated)
        let known = seen[Self.key(next)]
        target = next
        arrivals = known?.arrivals ?? ArrivalGroup.liveFirst(next.initialArrivals)
        alerts = known?.alerts ?? alerts
        lastUpdated = known?.updated
        failed = false
    }

    func refresh() async {
        let asked = target
        do {
            let result = try await BusTimeService.shared.arrivals(at: asked.stopCode, routes: [asked.routeID])
            // Crossed the street while this was loading: drop it
            guard Self.key(asked) == Self.key(target) else { return }
            let target = asked
            let mine = result.arrivals.filter {
                $0.route == target.routeID && (target.direction == nil || $0.direction == target.direction)
            }
            arrivals = ArrivalGroup.liveFirst(mine.sorted { ($0.time ?? .distantFuture) < ($1.time ?? .distantFuture) })
            // The alerts these buses point to; all of the stop's when none do
            let referenced = Set(mine.flatMap { $0.alerts ?? [] })
            alerts = referenced.isEmpty ? result.alerts : result.alerts.filter { referenced.contains($0.id) }
            lastUpdated = Date()
            failed = false
        } catch {
            if Self.key(asked) == Self.key(target) { failed = arrivals.isEmpty }
        }
    }

    func keepRefreshing() async {
        while !Task.isCancelled {
            await refresh()
            try? await Task.sleep(nanoseconds: UInt64(NearbyModel.refreshInterval * 1_000_000_000))
        }
    }
}

/// One bus, one number. Crossing the street changes only what differs:
/// the route stays put while the stop, times and strip move in place.
struct CountdownView: View {
    @StateObject private var model: CountdownModel
    @ObservedObject private var index = StopIndex.shared
    @ObservedObject private var favorites = FavoritesStore.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var following = BusActivityManager.shared
    @ObservedObject private var rides = RideTracker.shared
    @State private var choosingDestination = false
    /// Live times for this bus counted once toward asking for a review
    @State private var countedForReview = false
    @Environment(\.dynamicTypeSize) private var typeSize

    init(target: CountdownTarget) {
        _model = StateObject(wrappedValue: CountdownModel(target: target))
    }

    private var crossAnimation: Animation {
        reduceMotion ? .easeInOut(duration: 0.25) : .snappy(duration: 0.35)
    }

    private func cross(to next: CountdownTarget) {
        Haptics.add()
        withAnimation(crossAnimation) { model.cross(to: next) }
        Task {
            await model.refresh()
        }
    }

    private var target: CountdownTarget { model.target }
    private var stop: BusStop? { index.stop(target.stopCode) }
    private var route: BusRoute? { index.route(target.routeID) }
    private var style: RouteStyle { index.style(for: target.routeID) }

    private var headsign: String {
        if let first = model.arrivals.first { return first.displayHeadsign }
        return route?.direction(serving: target.stopCode, preferring: target.direction)?.displayHeadsign ?? ""
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                titleRow
                    .padding(.top, 8)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    countdown(now: context.date)
                }
                chips
                    .padding(.top, 14)
                if let route {
                    RouteStrip(route: route, stopCode: target.stopCode, direction: target.direction,
                               arrivals: model.arrivals, style: style)
                        .padding(.top, 20)
                }
                alertList
                    .padding(.top, 20)
                oppositeLink
                    .padding(.top, 20)
                if let ride = rides.ride, rides.isRiding(routeID: target.routeID, direction: target.direction) {
                    RideCard(ride: ride, style: style, onOpen: { rides.showsRideScreen = true }) {
                        Haptics.remove()
                        rides.end()
                    }
                        .padding(.top, 20)
                        .transition(.opacity)
                }
                buttons
                    .padding(.top, 20)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
        }
        .background(Color.black.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await model.refresh() }
        .task { await model.keepRefreshing() }
        .onAppear { ReviewMoments.checkingABus() }
        .onDisappear { ReviewMoments.checkingABus() }
        .animation(crossAnimation, value: model.arrivals.map(\.id))
        .animation(crossAnimation, value: model.alerts.map(\.id))
        .onChange(of: model.arrivals) { _, arrivals in
            // Keep a followed bus's Live Activity as fresh as this screen
            if following.isFollowing(target), model.lastUpdated != nil { following.update(arrivals) }
            // Live times for the bus they wanted: what the app is for
            if !countedForReview, model.lastUpdated != nil, arrivals.contains(where: { $0.expected != nil }) {
                countedForReview = true
                ReviewMoments.liveTimesShown()
            }
        }
        .sheet(isPresented: $choosingDestination) {
            if let route, let direction = rideDirection {
                DestinationPicker(route: route, direction: direction, boarding: target.stopCode, style: style) { code in
                    Haptics.add()
                    rides.start(route: route, direction: direction, from: target.stopCode, to: code,
                                vehicle: boardingVehicle)
                }
            }
        }
    }

    // MARK: - Parts

    private var titleRow: some View {
        HStack(spacing: 12) {
            RouteBadge(routeID: target.routeID, style: style, size: .large)
                .favoriteBadge(isFavorite, size: 16)
                .animation(Motion.animation(), value: isFavorite)
            VStack(alignment: .leading, spacing: 2) {
                Text(stop?.name ?? "Stop \(target.stopCode)")
                    .font(.headline)
                    .lineLimit(2)
                    .contentTransition(.opacity)
                Text([headsign.isEmpty ? nil : "To \(headsign)", stop?.sideLabel.isEmpty == false ? stop?.sideLabel : nil]
                        .compactMap { $0 }.joined(separator: " · "))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .contentTransition(.opacity)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private func countdown(now: Date) -> some View {
        let first = model.arrivals.first
        let display = first?.displayState(now: now) ?? .unknown
        VStack(spacing: 6) {
            if first == nil {
                Text(model.failed ? "Couldn't reach Bus Time" : (model.lastUpdated == nil ? " " : "No buses expected soon"))
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 30)
                if model.lastUpdated == nil && !model.failed { ProgressView() }
                if model.failed {
                    Button("Try Again") { Task { await model.refresh() } }
                        .font(.subheadline.weight(.semibold))
                        .buttonStyle(.borderedProminent)
                }
            } else {
                Text(display.text)
                    .font(.system(size: 76, weight: .heavy))
                    .tracking(-1.5)
                    .monospacedDigit()
                    .foregroundStyle(display.isScheduled ? .secondary : .primary)
                    .contentTransition(.numericText())
                    .padding(.top, 18)
                if let subtitle = subtitle(first) {
                    Text(subtitle)
                        .font(.headline)
                        .foregroundStyle(Color(white: 0.8))
                        .contentTransition(.numericText())
                }
            }
            Text(trailText(now: now))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .multilineTextAlignment(.center)
                .contentTransition(.numericText())
            if ArrivalGroup.isBunched(model.arrivals) {
                BunchingLabel()
                    .font(.subheadline.weight(.semibold))
                    .padding(.top, 2)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity)
        // One sentence for VoiceOver, not a number and a list of fragments
        .accessibilityElement(children: model.arrivals.isEmpty ? .contain : .ignore)
        .accessibilityLabel(spokenSummary(now: now))
    }

    private func spokenSummary(now: Date) -> String {
        guard let first = model.arrivals.first else { return "" }
        var parts = ["Next bus " + first.displayState(now: now).spokenText.lowercased()]
        if let subtitle = subtitle(first) { parts.append(subtitle) }
        let later = model.arrivals.dropFirst().prefix(3).map { $0.displayState(now: now).spokenText.lowercased() }
        if !later.isEmpty { parts.append("then " + later.joined(separator: ", ")) }
        if ArrivalGroup.isBunched(model.arrivals) { parts.append("Two buses are bunched together") }
        return parts.joined(separator: ". ")
    }

    private func subtitle(_ arrival: Arrival?) -> String? {
        guard let arrival else { return nil }
        if arrival.expected == nil { return arrival.isAtTerminal ? "Scheduled · at terminal" : "Scheduled" }
        if let stops = arrival.stopsAway {
            if arrival.isApproachingOrAtStop { return arrival.whereText }
            if stops == 0 { return "At the stop" }
            return stops == 1 ? "1 stop away" : "\(stops) stops away"
        }
        return arrival.whereText
    }

    private func trailText(now: Date) -> String {
        var parts: [String] = []
        let later = model.arrivals.dropFirst().prefix(3).map { $0.displayState(now: now).shortText }
        if !later.isEmpty { parts.append("then " + later.joined(separator: ", ")) }
        if let updated = model.lastUpdated {
            parts.append("updated \(UpdatedAgoText.ago(from: updated, now: now)) ago")
        }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var chips: some View {
        let occupancy = model.arrivals.first?.occupancy
        let isSBS = route?.type == .sbs || target.routeID.hasSuffix("+")
        let isExpress = route?.type == .express
        if occupancy != nil || isSBS || isExpress {
            HStack(spacing: 8) {
                if let occupancy {
                    Chip {
                        Text(occupancy.label)
                        CrowdingBars(occupancy: occupancy)
                    }
                }
                if isSBS { Chip { Text("Tap OMNY at the pole") } }
                if isExpress { Chip { Text("Express fare") } }
            }
            .transition(.opacity)
        }
    }

    @ViewBuilder
    private var alertList: some View {
        if model.alerts.count == 1, let alert = model.alerts.first {
            AlertCard(alert: alert)
                .transition(Motion.transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top))))
        } else if model.alerts.count > 1 {
            AlertStack(alerts: model.alerts)
                .transition(Motion.transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top))))
        }
    }

    /// The same route from the stop across the street, going the other way
    private var opposite: (stop: BusStop, direction: RouteDirection)? {
        guard let code = stop?.opposite, let oppositeStop = index.stop(code), let route else { return nil }
        let other = target.direction.map { 1 - $0 }
        guard let direction = route.direction(serving: code, preferring: other),
              direction.stops.contains(code) else { return nil }
        return (oppositeStop, direction)
    }

    @ViewBuilder
    private var oppositeLink: some View {
        if let opposite {
            Button {
                cross(to: CountdownTarget(stopCode: opposite.stop.code, routeID: target.routeID,
                                          direction: opposite.direction.id))
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Across the street")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("To \(opposite.direction.displayHeadsign)")
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                            .contentTransition(.opacity)
                        Text([opposite.stop.name, opposite.stop.sideLabel].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .padding(14)
                .background(Color(white: 0.085), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows this route from the other side of the street")
        }
    }

    private var isFavorite: Bool {
        favorites.contains(stopCode: target.stopCode, routeID: target.routeID, direction: target.direction)
    }

    /// The direction a ride from this stop would follow
    private var rideDirection: RouteDirection? {
        route?.direction(serving: target.stopCode, preferring: target.direction)
    }

    /// The bus at the stop now, most likely the one being boarded, so the ride
    /// screen can ask Bus Time about that bus by number
    private var boardingVehicle: String? {
        model.arrivals.first(where: {
            $0.expected != nil && (($0.stopsAway ?? 99) <= 1 || $0.isApproachingOrAtStop)
        })?.vehicle
    }

    private var canRide: Bool {
        guard let direction = rideDirection, let i = direction.stops.firstIndex(of: target.stopCode) else { return false }
        return i < direction.stops.count - 1
    }

    @ViewBuilder
    private var liveButtons: some View {
        let isFollowing = following.isFollowing(target)
        let isRiding = rides.isRiding(routeID: target.routeID, direction: target.direction)
        if !isRiding {
            // Side by side; with large text, one above the other so neither wraps into a tower
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            layout {
                if BusActivityManager.isAvailable && !model.arrivals.isEmpty {
                    Button {
                        if isFollowing {
                            Haptics.remove()
                            following.stop()
                        } else {
                            Haptics.add()
                            following.follow(target, arrivals: model.arrivals, stopName: stop?.name ?? target.stopCode,
                                             headsign: headsign, routeType: route?.type)
                        }
                    } label: {
                        Label(isFollowing ? "Stop waiting" : "Wait for bus",
                              systemImage: isFollowing ? "signpost.right.fill" : "signpost.right")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(CardButtonStyle())
                    .accessibilityHint(isFollowing ? "Stops showing this bus on the Lock Screen"
                                                    : "Shows this bus on the Lock Screen and in the Dynamic Island")
                }
                if canRide {
                    Button {
                        choosingDestination = true
                    } label: {
                        Label("I'm on this bus", systemImage: "bus.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(CardButtonStyle())
                    .accessibilityHint("Counts the stops to where you're getting off and tells you when it's next")
                }
            }
        }
    }

    private var buttons: some View {
        VStack(spacing: 8) {
            liveButtons
            if let stop {
                Button {
                    let item = MKMapItem(placemark: MKPlacemark(coordinate: stop.coordinate))
                    item.name = stop.name
                    item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
                } label: {
                    Label("Get directions to stop", systemImage: "figure.walk")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(CardButtonStyle())
            }
            Button {
                let adding = !isFavorite
                if adding { Haptics.add() } else { Haptics.remove() }
                defer { if adding { ReviewMoments.favoriteSaved(afterError: model.failed) } }
                favorites.toggle(FavoriteBus(
                    stopCode: target.stopCode,
                    routeID: target.routeID,
                    direction: target.direction,
                    stopName: stop?.name ?? target.stopCode,
                    headsign: headsign,
                    routeType: route?.type
                ))
            } label: {
                Label(isFavorite ? "Remove from Favorites" : "Add to Favorites",
                      systemImage: isFavorite ? "heart.fill" : "heart")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(CardButtonStyle())
        }
    }
}

// MARK: - Small pieces

struct Chip<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 5) { content }
            .font(.footnote.weight(.semibold))
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(Color(white: 0.14), in: Capsule())
    }
}

/// "▲ 2 buses together"
struct BunchingLabel: View {
    var body: some View {
        (Text("▲ ").foregroundStyle(Color(hex: 0xFFC53D)) + Text("2 buses together"))
            .accessibilityLabel("Two buses are bunched together")
    }
}

struct AlertCard: View {
    let alert: ServiceAlert
    @State private var expanded = false

    var body: some View {
        Button { withMotion { expanded.toggle() } } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(Color(hex: 0xFFC53D))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    Text(alert.summary)
                        .font(.subheadline.weight(.semibold))
                        .multilineTextAlignment(.leading)
                        .lineLimit(expanded ? nil : 2)
                    if expanded, let description = alert.description, description != alert.summary {
                        Text(description)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(expanded ? 180 : 0))
                    .accessibilityHidden(true)
            }
            .padding(12)
            .background(Color(white: 0.085), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Service alert: \(alert.summary)")
        .accessibilityHint(expanded ? "Hides the details" : "Shows the details")
    }
}

/// Several alerts folded into one row, so they don't push the buttons off the screen
struct AlertStack: View {
    let alerts: [ServiceAlert]
    @State private var expanded = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 8) {
            Button { withMotion { expanded.toggle() } } label: {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Color(hex: 0xFFC53D))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(alerts.count) service alerts")
                            .font(.subheadline.weight(.semibold))
                        if !expanded, let first = alerts.first {
                            Text(first.summary)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                }
                .padding(12)
                .background(Color(white: 0.085), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityHint(expanded ? "Hides the alerts" : "Shows the alerts")

            if expanded {
                ForEach(alerts) { alert in
                    AlertCard(alert: alert)
                        .transition(Motion.transition(.opacity.combined(with: .move(edge: .top))))
                }
            }
        }
    }
}

struct CardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.vertical, 14)
            .background(Color(white: configuration.isPressed ? 0.18 : 0.11),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// The main call to action: larger, filled with the accent blue
struct ProminentButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .padding(.vertical, 18)
            .background(Color.accentColor.opacity(configuration.isPressed ? 0.75 : 1),
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .scaleEffect(configuration.isPressed && !Motion.isReduced ? 0.98 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
