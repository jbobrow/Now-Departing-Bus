//
//  RideViews.swift
//  Now Departing Bus
//
//  Choosing where to get off, the ride in progress on the countdown (a tap
//  opens the ride screen), and the bar over the tabs.
//

import SwiftUI

/// The stops after yours on this route and direction, in a list or on a map; pick the one you're going to
struct DestinationPicker: View {
    let route: BusRoute
    let direction: RouteDirection
    let boarding: String
    let style: RouteStyle
    let onStart: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var index = StopIndex.shared
    @AppStorage(StopsLayout.storageKey) private var layout: StopsLayout = .list
    /// Starts on the stop you last rode to on this route, when it's still ahead
    @State private var selection: String?

    @MainActor
    init(route: BusRoute, direction: RouteDirection, boarding: String, style: RouteStyle,
         onStart: @escaping (String) -> Void) {
        self.route = route
        self.direction = direction
        self.boarding = boarding
        self.style = style
        self.onStart = onStart
        _selection = State(initialValue: RideTracker.defaultDestination(route: route, direction: direction, from: boarding))
    }

    /// Your stop and the ones after it
    private var line: [BusStop] {
        guard let i = direction.stops.firstIndex(of: boarding) else { return [] }
        return direction.stops[i...].compactMap { index.stop($0) }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                StopsLayoutPicker(layout: $layout)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                switch layout {
                case .list: list
                case .map: map
                }
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("Where are you getting off?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    if let selection {
                        onStart(selection)
                        dismiss()
                    }
                } label: {
                    Text(selection.flatMap { index.stop($0)?.name }.map { "Ride to \($0)" } ?? "Choose a stop")
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(ProminentButtonStyle())
                .disabled(selection == nil)
                .opacity(selection == nil ? 0.4 : 1)
                // Solid behind the dimmed button, so the map's labels don't run through its words
                .background(Color.black, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            }
        }
        .presentationDragIndicator(.visible)
    }

    private var list: some View {
        ScrollViewReader { proxy in
            List(line.dropFirst(), id: \.code) { stop in
                Button {
                    selection = stop.code
                } label: {
                    HStack {
                        Text(stop.name)
                            .foregroundStyle(.primary)
                        Spacer()
                        if selection == stop.code {
                            Image(systemName: "checkmark")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(style.color)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .id(stop.code)
                .listRowBackground(Color(white: selection == stop.code ? 0.14 : 0.085))
                .accessibilityAddTraits(selection == stop.code ? .isSelected : [])
            }
            .scrollContentBackground(.hidden)
            .onAppear {
                if let selection { proxy.scrollTo(selection, anchor: .center) }
            }
        }
    }

    private var map: some View {
        let line = line
        return StopsMap(line: line,
                        destination: selection.flatMap { code in line.lastIndex { $0.code == code } },
                        bus: BusPlace(leg: 0), routeID: route.id, direction: direction.id, style: style) { stop in
            Haptics.select()
            selection = stop.code
        }
    }
}

/// The ride in progress: stops to go, a bar, and a way to end it
struct RideCard: View {
    let ride: RideTracker.Ride
    let style: RouteStyle
    var onOpen: (() -> Void)? = nil
    let onEnd: () -> Void

    var body: some View {
        card
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .onTapGesture { onOpen?() }
            .accessibilityAction(named: "Show ride") { onOpen?() }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Riding to")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(ride.destination.name)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                }
                Spacer()
                Text(ride.stopsLeft <= 1 ? "Get off next stop" : "\(ride.stopsLeft) stops")
                    .font(.headline)
                    .foregroundStyle(ride.stopsLeft <= 1 ? Color(hex: 0xFFC53D) : .primary)
                    .contentTransition(.numericText())
            }
            ProgressBar(progress: Double(ride.reached) / Double(max(1, ride.stops.count - 1)), color: style.color)
                .accessibilityHidden(true)
            HStack {
                if let next = ride.nextStop {
                    Text("Next: \(next.name)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Button("End ride", action: onEnd)
                    .font(.caption.weight(.semibold))
            }
        }
        .padding(14)
        .background(Color(white: 0.085), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .animation(Motion.animation(), value: ride.reached)
    }
}

struct ProgressBar: View {
    let progress: Double
    let color: Color

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color(white: 0.2))
                Capsule().fill(color)
                    .frame(width: max(6, geometry.size.width * progress))
            }
        }
        .frame(height: 6)
    }
}

/// A slim bar above every tab while a ride or a followed bus is on the Lock Screen,
/// so there is always one obvious way to end it
struct LiveBanner: View {
    @ObservedObject private var rides = RideTracker.shared
    @ObservedObject private var following = BusActivityManager.shared
    @ObservedObject private var index = StopIndex.shared
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            if let ride = rides.ride {
                bar(routeID: ride.routeID,
                    text: ride.stopsLeft <= 1 ? "Get off next stop" : "Riding to \(ride.destination.name)",
                    action: "End ride") {
                    Haptics.remove()
                    rides.end()
                } open: {
                    rides.showsRideScreen = true
                }
            } else if let followed = following.followed {
                bar(routeID: followed.routeID,
                    text: "Waiting at \(index.stop(followed.stopCode)?.name ?? "your stop")",
                    action: "Stop") {
                    Haptics.remove()
                    following.stop()
                }
            }
        }
        .animation(Motion.animation(), value: rides.ride?.routeID)
        .animation(Motion.animation(), value: following.followed?.routeID)
    }

    private func bar(routeID: String, text: String, action: String, perform: @escaping () -> Void,
                     open: (() -> Void)? = nil) -> some View {
        HStack(spacing: 10) {
            HStack(spacing: 10) {
                RouteBadgeMini(routeID: routeID, style: index.style(for: routeID))
                Text(text)
                    .font(.footnote.weight(.semibold))
                    .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                if open != nil {
                    Image(systemName: "chevron.up")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
            }
            .contentShape(Rectangle())
            .onTapGesture { open?() }
            .accessibilityAddTraits(open != nil ? .isButton : [])
            .accessibilityHint(open != nil ? "Shows the ride" : "")
            Button(action: perform) {
                Text(action)
                    .font(.footnote.weight(.bold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .foregroundStyle(.white)
                    .background(Color.accentColor, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityHint(action == "Stop" ? "Stops showing this bus on the Lock Screen" : "Stops counting the stops")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color(white: 0.11))
        .accessibilityElement(children: .contain)
        .transition(Motion.transition(.move(edge: .top).combined(with: .opacity)))
    }
}
