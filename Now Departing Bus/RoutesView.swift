//
//  RoutesView.swift
//  Now Departing Bus
//
//  Every route, one borough at a time, sorted by service type. Search finds
//  routes, stops by street, or the 6-digit code on a stop's sign.
//

import SwiftUI
import CoreLocation

enum RouteBorough: String, CaseIterable, Identifiable {
    // In the order the pills show
    case brooklyn = "B", queens = "Q", manhattan = "M", bronx = "Bx", statenIsland = "SI", express = "Exp"

    var id: String { rawValue }

    var name: String {
        switch self {
        case .bronx: return "The Bronx"
        case .brooklyn: return "Brooklyn"
        case .manhattan: return "Manhattan"
        case .queens: return "Queens"
        case .statenIsland: return "Staten Island"
        case .express: return "Express"
        }
    }

    /// The borough for a coordinate, roughly, so Routes opens where you are
    static func nearest(to location: CLLocation?, index: StopIndex) -> RouteBorough {
        guard let location,
              let stop = index.nearestStops(to: location, limit: 1).first?.stop,
              let route = stop.routes.compactMap({ index.route($0) }).first(where: { $0.type != .express })
        else { return .manhattan }
        return RouteBorough(rawValue: route.borough) ?? .manhattan
    }
}

struct RoutesView: View {
    @EnvironmentObject private var locationManager: LocationManager
    @ObservedObject private var index = StopIndex.shared
    @AppStorage("routesBorough") private var boroughRaw = ""
    @AppStorage("routesShowAll") private var showAll = false
    @State private var query = ""
    @State private var path = NavigationPath()
    @State private var showAbout = false
    /// Opened once the About sheet has closed
    @State private var afterAbout: AboutDestination?
    @State private var aboutDestination: AboutDestination?

    private var borough: RouteBorough {
        RouteBorough(rawValue: boroughRaw) ?? RouteBorough.nearest(to: locationManager.location, index: index)
    }

    /// Service types in the order they're listed
    private static let sections: [(RouteType, String)] = [
        (.sbs, "Select Bus Service"), (.limited, "Limited"), (.rush, "Rush"), (.local, "Local"), (.express, "Express"),
    ]

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ScreenHeader(title: "Routes")
                    SearchField(text: $query, prompt: "Route, street or stop code")
                    if query.trimmingCharacters(in: .whitespaces).isEmpty {
                        boroughPicker
                        grid
                        // At the foot of the routes, as at the foot of the subway app's lines
                        SignatureButton { showAbout = true }
                            .frame(maxWidth: .infinity)
                            .padding(.top, 24)
                            .padding(.bottom, 8)
                    } else {
                        SearchResults(query: query)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.immediately)
            .background(Color.black.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .busDestinations()
        }
        .sheet(isPresented: $showAbout, onDismiss: {
            aboutDestination = afterAbout
            afterAbout = nil
        }) {
            BusAboutPage { destination in
                afterAbout = destination
                showAbout = false
            }
            .presentationDetents([.large])
            .presentationCornerRadius(22)
            .presentationBackground(.regularMaterial)
            .presentationDragIndicator(.visible)
        }
        .fullScreenCover(item: $aboutDestination) { destination in
            switch destination {
            case .onboarding:
                OnboardingView { aboutDestination = nil }
            case .whatsNew(let whatsNew):
                WhatsNewView(whatsNew: whatsNew) { aboutDestination = nil }
            }
        }
    }

    private var boroughPicker: some View {
        BoroughPills(selection: Binding(get: { borough }, set: { boroughRaw = $0.rawValue }))
            .padding(.horizontal, -16)
    }

    private func routes(in borough: RouteBorough) -> [BusRoute] {
        index.routes.values.filter { route in
            borough == .express ? route.type == .express : (route.borough == borough.rawValue && route.type != .express)
        }
    }

    @ViewBuilder
    private var grid: some View {
        let all = routes(in: borough)
        let now = Date()
        let visible = showAll ? all : all.filter { $0.runs(within: 3600, at: now) }
        let hidden = all.count - visible.count

        ForEach(Self.sections, id: \.0) { type, title in
            let list = visible.filter { $0.type == type }.sorted(by: BusRoute.naturalOrder)
            if !list.isEmpty {
                if borough == .express {
                    // Express routes by the borough they come from
                    ForEach(RouteBorough.allCases.filter { $0 != .express }) { home in
                        let fromHere = list.filter { $0.borough == home.rawValue }
                        if !fromHere.isEmpty { section(title: "From \(home.name)", routes: fromHere) }
                    }
                } else {
                    section(title: title, routes: list)
                }
            }
        }

        if visible.isEmpty && !all.isEmpty {
            Text("No \(borough == .express ? "express" : borough == .bronx ? "Bronx" : borough.name) routes run in the next hour.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.top, 8)
        }

        if hidden > 0 || showAll {
            Button {
                withMotion { showAll.toggle() }
            } label: {
                Text(showAll ? "Hide routes not running in the next hour"
                             : "Show all · \(hidden) not running in the next hour")
                    .font(.footnote.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Color(white: 0.085), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.top, 6)
        }
    }

    private func section(title: String, routes: [BusRoute]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.top, 6)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                ForEach(routes) { route in
                    RouteTile(route: route,
                              openRoute: { path.append($0) },
                              openCountdown: { path.append($0) })
                }
            }
        }
    }
}

// MARK: - Search

/// A search box that sits in the page, under the title like the other tabs
struct SearchField: View {
    @Binding var text: String
    let prompt: String
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField(prompt, text: $text)
                    .focused($focused)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                if !text.isEmpty {
                    Button { text = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            if focused {
                Button("Cancel") {
                    text = ""
                    focused = false
                }
                .transition(Motion.transition(.move(edge: .trailing).combined(with: .opacity)))
            }
        }
        .animation(Motion.animation(), value: focused)
    }
}

// MARK: - Borough pills

/// The boroughs in full, one scrolling row of pills. The chosen one scrolls into view, the
/// trailing edge fades to show there's more, and the first few visits give a small nudge.
struct BoroughPills: View {
    @Binding var selection: RouteBorough
    @AppStorage("boroughPillsHints") private var hintsShown = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var nudge: CGFloat = 0

    private static let hintVisits = 3

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(RouteBorough.allCases) { b in
                        pill(b)
                            .id(b)
                    }
                }
                .offset(x: nudge)
            }
            // The margins are as wide as the fades, so the first and last pills come to rest clear of them
            .contentMargins(.leading, 16, for: .scrollContent)
            .contentMargins(.trailing, 32, for: .scrollContent)
            .mask {
                HStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 12)
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 28)
                }
            }
            .onAppear {
                proxy.scrollTo(selection, anchor: .center)
                hint()
            }
            .onChange(of: selection) { _, new in
                withAnimation(reduceMotion ? nil : .snappy) { proxy.scrollTo(new, anchor: .center) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Borough")
    }

    private func pill(_ b: RouteBorough) -> some View {
        let selected = b == selection
        return Button {
            if b != selection { Haptics.select() }
            selection = b
        } label: {
            Text(b.name)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(selected ? Color.black : Color.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .background(selected ? Color.white : Color(white: 0.14), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint(selected ? "" : "Shows \(b.name) routes")
    }

    /// Slide the row left a little and back, so it reads as scrollable
    private func hint() {
        guard hintsShown < Self.hintVisits, !reduceMotion else { return }
        hintsShown += 1
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            withAnimation(.easeOut(duration: 0.35)) { nudge = -36 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                withAnimation(.spring(response: 0.45, dampingFraction: 0.6)) { nudge = 0 }
            }
        }
    }
}

// MARK: - Tile

/// A route in the grid: tap for its stops, press and hold for the nearest stop's next buses
struct RouteTile: View {
    let route: BusRoute
    let openRoute: (BusRoute) -> Void
    let openCountdown: (CountdownTarget) -> Void
    @EnvironmentObject private var locationManager: LocationManager
    @ObservedObject private var favorites = FavoritesStore.shared

    var body: some View {
        NavigationLink(value: route) {
            RouteBadge(routeID: route.id, style: .forType(route.type), size: .medium)
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .background(RouteStyle.forType(route.type).color, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .favoriteBadge(favorites.favorites.contains { $0.routeID == route.id })
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows its stops. Touch and hold for the next buses near you.")
        .contextMenu {
            Button { openRoute(route) } label: {
                Label("All stops", systemImage: "list.bullet")
            }
            if let nearest = RoutePeek.nearestStop(on: route, to: locationManager.location) {
                Button {
                    openCountdown(CountdownTarget(stopCode: nearest.stop.code, routeID: route.id,
                                                  direction: nearest.direction.id))
                } label: {
                    Label("Next buses at \(nearest.stop.name)", systemImage: "clock")
                }
            }
        } preview: {
            RoutePeek(route: route, location: locationManager.location)
        }
    }
}

// MARK: - Search

struct SearchResults: View {
    let query: String
    @ObservedObject private var index = StopIndex.shared
    @EnvironmentObject private var locationManager: LocationManager

    private var trimmed: String { query.trimmingCharacters(in: .whitespaces) }

    private var routeMatches: [BusRoute] {
        let q = trimmed.lowercased().replacingOccurrences(of: "-sbs", with: "+")
        let compact = q.replacingOccurrences(of: " ", with: "")
        return index.routes.values.filter { route in
            let id = route.id.lowercased()
            return id == compact || id.hasPrefix(compact) || route.name.lowercased().hasPrefix(compact)
                || (q.count >= 3 && route.longName.lowercased().contains(q))
        }
        .sorted { a, b in
            // Exact matches first, then shorter ids ("M1" before "M100")
            let ea = a.id.lowercased() == compact, eb = b.id.lowercased() == compact
            if ea != eb { return ea }
            if a.id.count != b.id.count { return a.id.count < b.id.count }
            return BusRoute.naturalOrder(a, b)
        }
        .prefix(24)
        .map { $0 }
    }

    private var stopMatches: [BusStop] {
        let q = trimmed
        if q.count == 6, q.allSatisfy(\.isNumber) {
            return index.stop(q).map { [$0] } ?? []
        }
        guard q.count >= 3 else { return [] }
        // Every word must appear: "1 av 14" finds "1 Av / E 14 St"
        let words = q.lowercased().split(separator: " ").map(String.init)
        var matches = index.stops.filter { stop in
            let name = stop.name.lowercased()
            return words.allSatisfy { name.contains($0) }
        }
        if let location = locationManager.location {
            matches.sort { $0.location.distance(from: location) < $1.location.distance(from: location) }
        }
        return Array(matches.prefix(30))
    }

    var body: some View {
        let routes = routeMatches
        let stops = stopMatches
        VStack(alignment: .leading, spacing: 8) {
            if !routes.isEmpty {
                Text("Routes")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                ForEach(routes) { route in
                    NavigationLink(value: route) {
                        HStack(spacing: 12) {
                            RouteBadge(routeID: route.id, style: .forType(route.type))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(route.longName)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                if let via = route.via, !via.isEmpty {
                                    Text(via)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(12)
                        .background(Color(white: 0.085), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            if !stops.isEmpty {
                Text("Stops")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.top, routes.isEmpty ? 0 : 8)
                ForEach(stops) { stop in
                    NavigationLink(value: StopTarget(code: stop.code)) {
                        StopSearchRow(stop: stop, origin: locationManager.location)
                    }
                    .buttonStyle(.plain)
                }
            }
            if routes.isEmpty && stops.isEmpty {
                Text("No routes or stops match “\(trimmed)”.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.top, 20)
            }
        }
        .padding(.top, 4)
    }
}

struct StopSearchRow: View {
    let stop: BusStop
    let origin: CLLocation?
    @ObservedObject private var index = StopIndex.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Name and side on one line when they fit, else one under the other
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    Text(stop.name)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    detail
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(stop.name)
                        .font(.subheadline.weight(.semibold))
                    detail
                }
            }
            HStack(spacing: 6) {
                ForEach(stop.routes.prefix(6), id: \.self) { id in
                    RouteBadgeMini(routeID: id, style: index.style(for: id))
                }
                if stop.routes.count > 6 {
                    Text("+\(stop.routes.count - 6)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(white: 0.085), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(stop.name), \(stop.sideLabel), stop \(stop.code)")
        .accessibilityValue("Routes " + stop.routes.map { RouteBadge.spokenName($0, style: index.style(for: $0)) }
            .joined(separator: ", "))
    }

    private var detail: some View {
        Text([stop.sideLabel, "#\(stop.code)"].filter { !$0.isEmpty }.joined(separator: " · "))
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}
