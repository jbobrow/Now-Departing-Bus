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
        .onAppear { locationManager.startLocationUpdates() }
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
        if !locationManager.isLocationEnabled && locationManager.authorizationStatus != .notDetermined {
            MessageCard(
                symbol: "location.slash",
                title: "Location is off",
                message: "Allow location access in Settings to see the bus stops around you."
            )
        } else if let error = locationManager.locationError, locationManager.location == nil {
            MessageCard(symbol: "location.magnifyingglass", title: "Can't find you", message: error)
        } else if model.entries.isEmpty {
            HStack {
                Spacer()
                ProgressView().padding(.top, 60)
                Spacer()
            }
        } else {
            ForEach(model.entries) { entry in
                StopCard(entry: entry, origin: locationManager.location)
            }
        }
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

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(entry.stop.name)
                    .font(.headline)
                    .lineLimit(1)
                Spacer(minLength: 4)
                (Text(entry.stop.sideLabel.isEmpty ? "" : "\(entry.stop.sideLabel) · ") + WalkTime.format(walkSeconds))
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.bottom, 4)

            if !entry.loaded {
                ProgressView()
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

        return HStack(spacing: 12) {
            RouteBadge(routeID: group.routeID, style: display.isScheduled ? style.greyed() : style)
                .favoriteBadge(favorites.contains(stopCode: group.stopCode, routeID: group.routeID,
                                                  direction: group.direction),
                               outlineColor: Color(white: 0.085), size: 11)

            VStack(alignment: .leading, spacing: 2) {
                Text("To \(group.headsign)")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                if group.isBunched {
                    BunchingLabel()
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else if let detail = detailText(first) {
                    // SBS rows add how to pay when there's room for it
                    ViewThatFits(in: .horizontal) {
                        if let payNote {
                            Text(detail + " · " + payNote).lineLimit(1)
                        }
                        Text(detail).lineLimit(1)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 4)

            VStack(alignment: .trailing, spacing: 2) {
                Text(display.text)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(display.isScheduled ? .secondary : .primary)
                    .monospacedDigit()
                HStack(spacing: 4) {
                    if !later.isEmpty {
                        Text(later.joined(separator: ", "))
                            .monospacedDigit()
                    } else if display.isScheduled {
                        Text("scheduled")
                    }
                    if let occupancy = first?.occupancy {
                        CrowdingBars(occupancy: occupancy)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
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

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.title)
                .foregroundStyle(.secondary)
            Text(title).font(.headline)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .background(Color(white: 0.085), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
