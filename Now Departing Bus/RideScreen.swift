//
//  RideScreen.swift
//  Now Departing Bus
//
//  On the bus, the app is about the ride, not the stop you left: how many
//  stops to yours, when you'll get there, and the stops ahead, with the bus
//  drawn where it is. It opens when a ride starts, and the bar over the tabs
//  brings it back. Any stop ahead can become the one you get off at.
//
//  And when the bus you were waiting for pulls in, a prompt offers to ride
//  it, starting on its own after ten seconds, so it's one less tap with a
//  bag in one hand and a MetroCard in the other.
//

import SwiftUI

// MARK: - Ride screen

struct RideScreen: View {
    @ObservedObject private var rides = RideTracker.shared
    @ObservedObject private var index = StopIndex.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The stop tapped to get off at instead
    @State private var changing: BusStop?
    @AppStorage(StopsLayout.storageKey) private var layout: StopsLayout = .list
    @State private var showsPassed = false
    @State private var showsBeyond = false

    /// Rows grow with the text size
    @ScaledMetric(relativeTo: .body) private var rowHeight: CGFloat = 48
    private let lineX: CGFloat = 26
    /// Stops past yours shown before "more"
    private static let beyondShown = 3

    var body: some View {
        Group {
            if let ride = rides.ride {
                content(ride, arrived: false)
            } else if let ride = rides.arrived {
                content(ride, arrived: true)
            } else {
                Color.black.onAppear { dismiss() }
            }
        }
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }

    private func content(_ ride: RideTracker.Ride, arrived: Bool) -> some View {
        let style = index.style(for: ride.routeID)
        // The ride stays put and only the stops scroll, except with the largest
        // text, where a fixed header would leave no room for the stops
        let pinned = !typeSize.isAccessibilitySize
        return VStack(spacing: 0) {
            topBar(arrived: arrived)
            if pinned {
                header(ride, style: style, arrived: arrived)
                    .padding(.horizontal, 20)
                    .padding(.top, 4)
                    .padding(.bottom, 12)
            }
            switch layout {
            case .list: stopList(ride, style: style, arrived: arrived, showsHeader: !pinned)
            case .map: stopMap(ride, style: style, arrived: arrived, showsHeader: !pinned)
            }
        }
        .animation(Motion.animation(), value: ride.reached)
        .animation(Motion.animation(), value: ride.destinationIndex)
        .confirmationDialog(changing.map { "Get off at \($0.name)?" } ?? "", isPresented: Binding(
            get: { changing != nil }, set: { if !$0 { changing = nil } }
        ), titleVisibility: .visible) {
            if let stop = changing {
                Button("Get off here") {
                    Haptics.add()
                    rides.changeDestination(to: stop.code)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You'll get an alert one stop before.")
        }
    }

    private func stopList(_ ride: RideTracker.Ride, style: RouteStyle, arrived: Bool, showsHeader: Bool) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if showsHeader {
                        header(ride, style: style, arrived: arrived)
                            .padding(.horizontal, 20)
                            .padding(.top, 4)
                            .padding(.bottom, 12)
                    }
                    stops(ride, style: style, arrived: arrived)
                        .padding(.top, 12)
                        .padding(.horizontal, 12)
                }
                .padding(.bottom, 40)
            }
            .topScrollFade(height: 12)
            .onAppear { proxy.scrollTo("bus", anchor: UnitPoint(x: 0.5, y: 0.15)) }
            .onChange(of: ride.reached) { _, _ in
                withMotion { proxy.scrollTo("bus", anchor: UnitPoint(x: 0.5, y: 0.15)) }
            }
        }
    }

    @ViewBuilder
    private func stopMap(_ ride: RideTracker.Ride, style: RouteStyle, arrived: Bool, showsHeader: Bool) -> some View {
        let map = StopsMap(line: ride.line, reached: ride.reached, destination: ride.destinationIndex,
                           bus: arrived ? nil : ride.busPlace, routeID: ride.routeID, direction: ride.direction, style: style,
                           onPick: arrived ? nil : { stop in
                               if stop.code != ride.destination.code { changing = stop }
                           })
        if showsHeader {
            ScrollView {
                header(ride, style: style, arrived: arrived)
                    .padding(.horizontal, 20)
                    .padding(.top, 4)
                    .padding(.bottom, 12)
                map.frame(height: 420)
            }
        } else {
            map.ignoresSafeArea(edges: .bottom)
        }
    }

    // MARK: Top

    private func topBar(arrived: Bool) -> some View {
        HStack {
            Button {
                if arrived { rides.dismissArrival() } else { dismiss() }
            } label: {
                Image(systemName: "chevron.down")
                    .font(.body.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .background(Color(white: 0.11), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(arrived ? "Done" : "Hide ride")
            .accessibilityHint(arrived ? "" : "The ride keeps going. Tap the bar at the top to come back.")
            Spacer()
            StopsLayoutPicker(layout: $layout)
                .frame(maxWidth: 140)
            Spacer()
            if arrived {
                Button("Done") { rides.dismissArrival() }
                    .font(.subheadline.weight(.bold))
                    .buttonStyle(PillButtonStyle(fill: Color.accentColor))
            } else {
                Button("End ride") {
                    Haptics.remove()
                    rides.end()
                }
                .font(.subheadline.weight(.bold))
                .buttonStyle(PillButtonStyle(fill: Color(white: 0.16)))
                .accessibilityHint("Stops counting the stops")
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
    }

    private func header(_ ride: RideTracker.Ride, style: RouteStyle, arrived: Bool) -> some View {
        let gold = Color(hex: 0xFFC53D)
        let getOff = !arrived && ride.stopsLeft <= 1
        return VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                RouteBadge(routeID: ride.routeID, style: style, size: .large)
                VStack(alignment: .leading, spacing: 2) {
                    Text("To \(ride.headsign)")
                        .font(.headline)
                        .lineLimit(2)
                    Text("From \(ride.line[0].name)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .accessibilityElement(children: .combine)

            VStack(alignment: .leading, spacing: 4) {
                Text(arrived ? "You're here" : getOff ? "Get off at the next stop" : ride.isToEndOfLine ? "Riding to the end of the line" : "Riding to")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(getOff ? gold : .secondary)
                Text(ride.destination.name)
                    .font(.title2.weight(.bold))
                    .lineLimit(2)
                    .contentTransition(.opacity)
                if ride.isToEndOfLine && !arrived {
                    Text(layout == .map ? "Tap a stop on the map to get off there" : "Tap a stop below to get off there")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            if !arrived {
                TimelineView(.periodic(from: .now, by: 15)) { context in
                    bigNumbers(ride, now: context.date, getOff: getOff)
                }
            }

            ProgressBar(progress: arrived ? 1 : Double(ride.reached) / Double(max(1, ride.destinationIndex)),
                        color: getOff ? gold : style.color)
                .accessibilityHidden(true)
        }
    }

    /// "5 stops" big on the left; the arrival time on the right once Bus Time knows the bus
    private func bigNumbers(_ ride: RideTracker.Ride, now: Date, getOff: Bool) -> some View {
        HStack(alignment: .lastTextBaseline) {
            Text(ride.stopsLeft <= 1 ? "Next" : "\(ride.stopsLeft) stops")
                .font(.system(size: 56, weight: .heavy))
                .tracking(-1)
                .monospacedDigit()
                .foregroundStyle(getOff ? Color(hex: 0xFFC53D) : .primary)
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Spacer(minLength: 12)
            if let eta = ride.eta {
                VStack(alignment: .trailing, spacing: 0) {
                    Text(Self.minutes(until: eta, now: now))
                        .font(.title3.weight(.bold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    (Text("arrive ") + Text(eta, style: .time))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenNumbers(ride, now: now))
    }

    private func spokenNumbers(_ ride: RideTracker.Ride, now: Date) -> String {
        var text = ride.stopsLeft <= 1 ? "Your stop is next" : "\(ride.stopsLeft) stops to go"
        if let eta = ride.eta {
            text += ", arriving in about \(Self.minutes(until: eta, now: now))"
        }
        return text
    }

    static func minutes(until date: Date, now: Date) -> String {
        let minutes = Int((date.timeIntervalSince(now) / 60).rounded())
        return minutes < 1 ? "Now" : "\(minutes) min"
    }

    // MARK: Stops

    private enum Place { case passed, next, ahead, destination, beyond }

    private func place(of i: Int, in ride: RideTracker.Ride) -> Place {
        if i <= ride.reached && i != ride.destinationIndex { return .passed }
        if i == ride.destinationIndex { return .destination }
        if i > ride.destinationIndex { return .beyond }
        return i == ride.reached + 1 ? .next : .ahead
    }

    @ViewBuilder
    private func stops(_ ride: RideTracker.Ride, style: RouteStyle, arrived: Bool) -> some View {
        let passedFrom = showsPassed ? 0 : max(0, ride.reached)
        let beyondEnd = showsBeyond ? ride.line.count - 1 : min(ride.line.count - 1, ride.destinationIndex + Self.beyondShown)
        VStack(alignment: .leading, spacing: 0) {
            if passedFrom > 0 {
                moreRow(passedFrom == 1 ? "1 stop behind" : "\(passedFrom) stops behind", systemImage: "chevron.up") {
                    withMotion { showsPassed = true }
                }
            }
            ForEach(passedFrom...beyondEnd, id: \.self) { i in
                stopRow(i, ride: ride, style: style, arrived: arrived)
                if i == ride.reached && !arrived && ride.stopsLeft > 0 {
                    busRow(style: style, ride: ride)
                }
            }
            if beyondEnd < ride.line.count - 1 {
                let more = ride.line.count - 1 - beyondEnd
                moreRow(more == 1 ? "1 more stop" : "\(more) more stops", systemImage: "chevron.down") {
                    withMotion { showsBeyond = true }
                }
            }
        }
    }

    /// The colour of the road from stop `i` to the next one
    private func segmentColor(_ i: Int, ride: RideTracker.Ride, style: RouteStyle) -> Color {
        if i < 0 || i >= ride.line.count - 1 { return .clear }
        if i >= ride.destinationIndex { return Color(white: 0.2) }
        if i < ride.reached { return Color(white: 0.28) }
        return style.color
    }

    private func road(top: Color, bottom: Color) -> some View {
        VStack(spacing: 0) {
            Rectangle().fill(top).frame(width: 4)
            Rectangle().fill(bottom).frame(width: 4)
        }
    }

    private func stopRow(_ i: Int, ride: RideTracker.Ride, style: RouteStyle, arrived: Bool) -> some View {
        let stop = ride.line[i]
        let kind: Place = arrived && i == ride.destinationIndex ? .destination : place(of: i, in: ride)
        let gold = Color(hex: 0xFFC53D)
        let isDestination = kind == .destination
        let getOffNext = !arrived && isDestination && ride.stopsLeft <= 1
        let tappable = !arrived && i > ride.reached && i != ride.destinationIndex

        let row = HStack(spacing: 0) {
            ZStack {
                road(top: segmentColor(i - 1, ride: ride, style: style),
                     bottom: segmentColor(i, ride: ride, style: style))
                Circle()
                    .fill(isDestination ? Color.white : Color.black)
                    .frame(width: isDestination ? 18 : 12, height: isDestination ? 18 : 12)
                    .overlay(
                        Circle().strokeBorder(dotColor(kind, style: style), lineWidth: isDestination ? 4 : 2.5)
                    )
            }
            .frame(width: lineX * 2)
            VStack(alignment: .leading, spacing: 1) {
                Text(label(stop, in: ride))
                    .font(isDestination ? Font.body.weight(.bold) : kind == .next ? Font.body.weight(.semibold) : Font.body)
                    .foregroundStyle(textColor(kind))
                    .lineLimit(2)
                if isDestination {
                    Text(arrived ? "You're here" : getOffNext ? "Get off here, next stop" : "Get off here")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(getOffNext ? gold : .secondary)
                } else if kind == .next {
                    Text("Next stop")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            if let eta = ride.eta(at: i) {
                Text(eta, style: .time)
                    .font(.subheadline.weight(isDestination ? .semibold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(isDestination ? .primary : .secondary)
            }
        }
        .padding(.trailing, 8)
        .frame(minHeight: rowHeight)
        .contentShape(Rectangle())
        .background(isDestination ? Color(white: 0.085) : .clear,
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .id(stop.code)
        .accessibilityElement(children: .combine)

        return Group {
            if tappable {
                Button { changing = stop } label: { row }
                    .buttonStyle(.plain)
                    .accessibilityHint("Get off here instead")
            } else {
                row
            }
        }
    }

    /// The bus, between the last stop it passed and the next
    private func busRow(style: RouteStyle, ride: RideTracker.Ride) -> some View {
        HStack(spacing: 0) {
            ZStack {
                road(top: style.color, bottom: style.color)
                RouteBadgeMini(routeID: ride.routeID, style: style)
            }
            .frame(width: lineX * 2)
            Text("You're on the bus")
                .font(.caption)
                .foregroundStyle(Color(white: 0.5))
            Spacer()
        }
        .frame(height: 30)
        .id("bus")
        .accessibilityHidden(true)
    }

    private func moreRow(_ text: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                Text(text)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(Color(white: 0.5))
            .padding(.leading, lineX * 2)
            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func dotColor(_ place: Place, style: RouteStyle) -> Color {
        switch place {
        case .passed: return Color(white: 0.28)
        case .beyond: return Color(white: 0.28)
        case .destination: return style.color
        case .next, .ahead: return style.color
        }
    }

    private func textColor(_ place: Place) -> Color {
        switch place {
        case .passed, .beyond: return Color(white: 0.4)
        case .ahead: return Color(white: 0.75)
        case .next, .destination: return .white
        }
    }

    /// The cross street when the stop is on the same street as where you got on
    private func label(_ stop: BusStop, in ride: RideTracker.Ride) -> String {
        stop.street == ride.line[0].street ? stop.crossStreet : stop.name
    }
}

struct PillButtonStyle: ButtonStyle {
    let fill: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(fill.opacity(configuration.isPressed ? 0.7 : 1), in: Capsule())
    }
}

// MARK: - Ride this bus

/// The bus you were waiting for is here: ride it. Starts on its own after ten
/// seconds unless you stop it, change your stop, or use VoiceOver (where a
/// screen that acts by itself is more surprise than help). The ten seconds only
/// count with the app on screen, and start over when it comes back, so a ride
/// (and location in the background) never starts while you aren't looking.
struct RideThisBusPrompt: View {
    let arrived: BusActivityManager.ArrivedBus
    let onClose: () -> Void

    @Environment(\.scenePhase) private var scenePhase
    /// The app is on screen. Kept as state so the countdown's task reads it live.
    @State private var isActive = true

    @ObservedObject private var index = StopIndex.shared
    @State private var remaining = RideThisBusPrompt.countdown
    @State private var paused = UIAccessibility.isVoiceOverRunning
    @State private var choosing = false
    @State private var destination: String?

    static let countdown = 10

    private var target: CountdownTarget { arrived.target }
    private var route: BusRoute? { index.route(target.routeID) }
    private var direction: RouteDirection? { route?.direction(serving: target.stopCode, preferring: target.direction) }
    private var style: RouteStyle { index.style(for: target.routeID) }

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.6)
                .ignoresSafeArea()
                .onTapGesture { paused = true }
                .accessibilityHidden(true)
            card
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
                .transition(Motion.transition(.move(edge: .bottom).combined(with: .opacity)))
        }
        .task {
            if let route, let direction {
                destination = RideTracker.defaultDestination(route: route, direction: direction, from: target.stopCode)
            }
            Haptics.arrived()
            UIAccessibility.post(notification: .screenChanged, argument: "Your bus is here")
            while !Task.isCancelled && remaining > 0 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled else { return }
                if !paused && !choosing && isActive {
                    withAnimation(.linear(duration: 1)) { remaining -= 1 }
                }
            }
            if !Task.isCancelled && !paused && isActive { ride() }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            isActive = phase == .active
            // Out of sight: the full ten seconds again when you're back
            if phase != .active { remaining = Self.countdown }
        }
        .sheet(isPresented: $choosing) {
            if let route, let direction {
                DestinationPicker(route: route, direction: direction, boarding: target.stopCode, style: style) { code in
                    destination = code
                    paused = true
                    // Picked a stop: that's a yes, once the picker has gone
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { ride() }
                }
            }
        }
    }

    private var card: some View {
        VStack(spacing: 18) {
            HStack(spacing: 12) {
                RouteBadge(routeID: target.routeID, style: style, size: .large)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Your bus is here")
                        .font(.title3.weight(.bold))
                    Text(index.stop(target.stopCode)?.name ?? "")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)

            Button {
                paused = true
                choosing = true
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "mappin.and.ellipse")
                        .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Getting off at")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(destinationName)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Text("Change")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                }
                .padding(14)
                .background(Color(white: 0.11), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityHint("Choose the stop you're getting off at")

            Button(action: ride) {
                HStack(spacing: 12) {
                    Text("Ride this bus")
                    if !paused {
                        CountdownRing(remaining: remaining, total: Self.countdown)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(ProminentButtonStyle())
            .accessibilityHint(paused ? "Counts the stops to yours" : "Starts on its own in \(remaining) seconds")

            Button("Not my bus") {
                Haptics.remove()
                onClose()
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.bottom, 4)
        }
        .padding(20)
        .background(Color(white: 0.07), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(Color(white: 0.16)))
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }

    private var destinationName: String {
        if let destination, let stop = index.stop(destination) { return stop.name }
        if let last = direction?.stops.last, let stop = index.stop(last) { return "End of the line · \(stop.name)" }
        return "End of the line"
    }

    private func ride() {
        guard let route, let direction else { return onClose() }
        Haptics.add()
        onClose()
        RideTracker.shared.start(route: route, direction: direction, from: target.stopCode, to: destination,
                                 vehicle: arrived.vehicle)
    }
}

/// Seconds left before the ride starts, as a ring that empties
private struct CountdownRing: View {
    let remaining: Int
    let total: Int

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.3), lineWidth: 3)
            Circle()
                .trim(from: 0, to: CGFloat(remaining) / CGFloat(max(1, total)))
                .stroke(Color.white, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(remaining)")
                .font(.footnote.weight(.bold))
                .monospacedDigit()
                .contentTransition(.numericText(countsDown: true))
        }
        .frame(width: 28, height: 28)
        .accessibilityHidden(true)
    }
}
