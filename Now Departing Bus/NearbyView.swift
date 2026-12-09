//
//  NearbyView.swift
//  Now Departing Bus
//
//  One card per stop, grouped by the curb you'd stand on, nearest first.
//

import SwiftUI
import CoreLocation

struct NearbyView: View {
    @EnvironmentObject private var locationManager: LocationManager
    @ObservedObject private var index = StopIndex.shared
    @StateObject private var model = NearbyModel()
    @AppStorage(Onboarding.completedKey) private var hasCompletedOnboarding = false

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    header
                    content
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(Color.black.ignoresSafeArea())
            .refreshable { await model.refresh() }
            .busDestinations()
            .toolbar(.hidden, for: .navigationBar)
        }
        // Not behind the walkthrough: it asks for location itself, on the page that explains why
        .onAppear { if hasCompletedOnboarding { locationManager.startLocationUpdates() } }
        .onChange(of: hasCompletedOnboarding) { _, done in
            if done { locationManager.startLocationUpdates() }
        }
        .onChange(of: locationManager.location) { _, location in model.update(location: location) }
        .onChange(of: index.isLoaded) { _, _ in model.update(location: locationManager.location) }
        .task(id: model.entries.map(\.id)) {
            model.update(location: locationManager.location)
            await model.keepRefreshing()
        }
    }

    private var header: some View {
        ScreenHeader(title: "Nearby", updated: model.lastUpdated)
    }

    @ViewBuilder
    private var content: some View {
        if locationManager.authorizationStatus == .notDetermined {
            MessageCard(
                symbol: "location",
                title: "Buses near you",
                message: "Allow location to see the stops around you and how long they are to walk to.",
                action: ("Allow Location", { locationManager.requestLocationPermission() })
            )
        } else if !locationManager.isLocationEnabled {
            MessageCard(
                symbol: "location.slash",
                title: "Location is off",
                message: "Allow location access in Settings to see the bus stops around you.",
                action: ("Open Settings", {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                })
            )
        } else if let error = locationManager.locationError, locationManager.location == nil {
            MessageCard(symbol: "location.magnifyingglass", title: "Can't find you", message: error,
                        action: ("Try Again", { locationManager.retryLocation() }))
        } else if let nearest = model.entries.first, nearest.meters > Self.outOfTown {
            outOfTown(meters: nearest.meters)
        } else if model.entries.isEmpty {
            HStack {
                Spacer()
                ProgressView().padding(.top, 60)
                Spacer()
            }
        } else {
            if model.isOffline {
                MessageCard(symbol: "wifi.slash", title: "No connection",
                            message: "Bus Time can't be reached right now. Times will appear once you're back online.",
                            action: ("Try Again", { Task { await model.refresh() } }))
            }
            ForEach(model.entries) { entry in
                StopCard(entry: entry, origin: locationManager.location)
            }
        }
    }

    /// Past this, the nearest stop isn't a walk away: you're out of town (three miles, as the subway app)
    static let outOfTown: Double = 4828

    /// Far from New York: say how far, as the subway app does, instead of listing stops no one could reach
    private func outOfTown(meters: Double) -> some View {
        let miles = meters / 1609.34
        let (symbol, how) = miles > 100 ? ("airplane", "flying") : miles > 20 ? ("car", "driving") : ("bicycle", "biking")
        return MessageCard(symbol: symbol,
                           title: "\(miles.formatted(.number.precision(.fractionLength(0)))) miles to the nearest stop",
                           message: "Consider \(how) to New York City.")
    }
}

// MARK: - Stop card

struct StopCard: View {
    let entry: NearbyModel.StopEntry
    let origin: CLLocation?

    @ObservedObject private var walkTimes = WalkTimes.shared

    private var walkSeconds: TimeInterval {
        walkTimes.seconds(to: entry.stop.coordinate) ?? WalkTime.estimatedSeconds(entry.meters)
    }

    private var sideAndWalk: some View {
        (Text(entry.stop.sideLabel.isEmpty ? "" : "\(entry.stop.sideLabel) · ") + WalkTime.format(walkSeconds))
            .font(.footnote.weight(.medium))
            .foregroundStyle(.secondary)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The stop and its side on one line when they fit; with large text, one under the other
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(entry.stop.name)
                        .font(.headline)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    sideAndWalk
                        .lineLimit(1)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.stop.name)
                        .font(.headline)
                    sideAndWalk
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .padding(.bottom, 4)

            if !entry.loaded {
                ProgressView()
                    .accessibilityLabel("Loading")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            } else if entry.groups.isEmpty {
                Text(entry.failed ? "Couldn't reach Bus Time" : "No buses expected soon")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 10)
            } else {
                ForEach(entry.groups) { group in
                    Divider().overlay(Color(white: 0.16))
                    NavigationLink(value: CountdownTarget(group: group)) {
                        ArrivalRow(group: group)
                            .padding(.horizontal, 14)
                            .background(Color(white: 0.085))
                            .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .padding(.horizontal, -14)
                    }
                    .buttonStyle(.plain)
                    .favoriteMenu(stopCode: group.stopCode, routeID: group.routeID,
                                  direction: group.direction, headsign: group.headsign)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 4)
        .background(Color(white: 0.085), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .task(id: WalkTimes.requestID(to: entry.stop.coordinate, from: origin)) {
            guard let origin else { return }
            walkTimes.request(to: entry.stop.coordinate, from: origin)
        }
    }
}

// MARK: - Row

struct ArrivalRow: View {
    let group: ArrivalGroup

    @ObservedObject private var index = StopIndex.shared
    @ObservedObject private var favorites = FavoritesStore.shared
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        TimelineView(.periodic(from: .now, by: 10)) { context in
            row(now: context.date)
        }
    }

    private func row(now: Date) -> some View {
        let first = group.first
        let display = first?.displayState(now: now) ?? .unknown
        let style = index.style(for: group.routeID)
        let later = group.arrivals.dropFirst().prefix(2).map { $0.displayState(now: now).shortText }
        let badge = RouteBadge(routeID: group.routeID, style: display.isScheduled ? style.greyed() : style)
            .favoriteBadge(favorites.contains(stopCode: group.stopCode, routeID: group.routeID,
                                              direction: group.direction),
                           outlineColor: Color(white: 0.085), size: 11)

        return Group {
            if typeSize.isAccessibilitySize {
                // Large text: the tile and minutes on top, then the words across the whole card
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .center) {
                        badge
                        Spacer(minLength: 8)
                        time(display)
                    }
                    Text("To \(group.headsign)")
                        .font(.subheadline.weight(.semibold))
                    detail(first)
                    trail(later: later, display: display, occupancy: first?.occupancy)
                }
            } else {
                HStack(spacing: 12) {
                    badge
                    VStack(alignment: .leading, spacing: 2) {
                        Text("To \(group.headsign)")
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        detail(first)
                    }
                    Spacer(minLength: 4)
                    VStack(alignment: .trailing, spacing: 2) {
                        time(display)
                        trail(later: later, display: display, occupancy: first?.occupancy)
                    }
                }
            }
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func time(_ display: ArrivalDisplay) -> some View {
        Text(display.text)
            .font(.system(size: 20, weight: .bold))
            .foregroundStyle(display.isScheduled ? .secondary : .primary)
            .monospacedDigit()
    }

    @ViewBuilder
    private func detail(_ first: Arrival?) -> some View {
        Group {
            if group.isBunched {
                BunchingLabel()
            } else if let detail = detailText(first) {
                // SBS rows add how to pay when there's room for it
                ViewThatFits(in: .horizontal) {
                    if let payNote {
                        Text(detail + " · " + payNote).lineLimit(1)
                    }
                    Text(detail).lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                }
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private func trail(later: [String], display: ArrivalDisplay, occupancy: Occupancy?) -> some View {
        HStack(spacing: 4) {
            if !later.isEmpty {
                Text(later.joined(separator: ", "))
                    .monospacedDigit()
            } else if display.isScheduled {
                Text("scheduled")
            }
            if let occupancy {
                CrowdingBars(occupancy: occupancy)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private func detailText(_ arrival: Arrival?) -> String? {
        guard let arrival else { return nil }
        if arrival.expected == nil { return arrival.isAtTerminal ? "At terminal" : "Scheduled" }
        return arrival.whereText
    }

    private var payNote: String? {
        index.route(group.routeID)?.type == .sbs ? "pay at the pole" : nil
    }
}

// MARK: - Bits

/// The big title at the top of each tab, the same on all three, with an
/// optional "Updated 6s ago" under it and a control on the right
struct ScreenHeader<Trailing: View>: View {
    let title: String
    var updated: Date?
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 34, weight: .heavy))
                    .tracking(-0.5)
                    .accessibilityAddTraits(.isHeader)
                if let updated {
                    UpdatedAgoText(date: updated)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.top, 12)
        .padding(.bottom, 4)
    }
}

extension ScreenHeader where Trailing == EmptyView {
    init(title: String, updated: Date? = nil) {
        self.init(title: title, updated: updated) { EmptyView() }
    }
}

/// "Updated 6s ago", ticking each second
struct UpdatedAgoText: View {
    let date: Date

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            Text("Updated \(Self.ago(from: date, now: context.date)) ago")
                .monospacedDigit()
        }
    }

    static func ago(from date: Date, now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        if seconds < 60 { return "\(seconds)s" }
        return "\(seconds / 60)m"
    }
}

struct MessageCard: View {
    let symbol: String
    let title: String
    let message: String
    /// A way out of the state, e.g. ("Try Again", retry)
    var action: (String, () -> Void)?

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.title)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(title)
                .font(.headline)
                .multilineTextAlignment(.center)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if let action {
                Button(action.0, action: action.1)
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.borderedProminent)
                    .padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .background(Color(white: 0.085), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
