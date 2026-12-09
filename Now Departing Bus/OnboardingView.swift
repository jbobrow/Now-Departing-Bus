//
//  OnboardingView.swift
//  Now Departing Bus
//
//  First-launch walkthrough, as in the subway app: the buses around you
//  (asking for location in context), waiting for a bus on the Lock Screen,
//  riding one, and favorites everywhere. The pictures are the app's own
//  rows, tiles and buttons with sample times.
//

import SwiftUI
import CoreLocation

enum Onboarding {
    static let completedKey = "hasCompletedOnboarding"

    /// Decides once, on the first launch with the walkthrough, whether this
    /// install needs it. Anyone who used the app before it existed (TestFlight)
    /// skips it and sees What's New instead.
    static func skipForEarlierInstalls() {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: completedKey) == nil else { return }
        let usedBefore = ["routesBorough", "boroughPillsHints", "hasUserEnabledLocation_iOS"]
            .contains { defaults.object(forKey: $0) != nil }
            || !FavoritesStore.load().isEmpty
            || CLLocationManager().authorizationStatus != .notDetermined
        defaults.set(usedBefore, forKey: completedKey)
    }
}

struct OnboardingView: View {
    let onFinish: () -> Void

    @EnvironmentObject private var locationManager: LocationManager
    @State private var page = 0
    /// Set once the cover has finished sliding up: a page change asked for while it's
    /// still moving can leave the pages and the dots out of step
    @State private var settled = false
    private let pageCount = 5

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                if page < pageCount - 1 {
                    Button("Skip") {
                        guard settled else { return }
                        withMotion(.default) { page = pageCount - 1 }
                    }
                    .font(.body.weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(minHeight: 44)
                    .padding(.horizontal, 20)
                }
            }
            .frame(height: 44)

            TabView(selection: $page) {
                OnboardingPage(
                    title: "Now Departing",
                    superscript: "Bus",
                    message: "Know when your bus is coming.\nThat's it."
                ) { BusStopSignArt() }
                    .tag(0)
                OnboardingPage(
                    title: "Buses near you",
                    message: "Live countdowns for every bus at the stops around you, and how long the walk is to each."
                ) {
                    NearbyArt()
                } footer: {
                    LocationRow()
                }
                    .tag(1)
                OnboardingPage(
                    title: "Wait for your bus",
                    message: "Tap Wait for bus and it counts down on your Lock Screen and in the Dynamic Island, so your phone can stay in your pocket."
                ) { WaitArt() }
                    .tag(2)
                OnboardingPage(
                    title: "Ride without counting stops",
                    message: "Tap I'm on this bus and pick where you're getting off. You'll get a tap when yours is next."
                ) { RideArt() }
                    .tag(3)
                OnboardingPage(
                    title: "Your buses, everywhere",
                    message: "Press and hold any bus to make it a favorite. It's on your Home Screen widgets and your Apple Watch, too."
                ) { FavoritesArt() }
                    .tag(4)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            HStack(spacing: 7) {
                ForEach(0..<pageCount, id: \.self) { i in
                    Capsule()
                        .fill(i == page ? Color.primary : Color.secondary.opacity(0.4))
                        .frame(width: i == page ? 20 : 7, height: 7)
                }
            }
            .animation(Motion.animation(.easeInOut(duration: 0.2)), value: page)
            .accessibilityHidden(true)
            .padding(.bottom, 20)

            OnboardingButton(title: page < pageCount - 1 ? "Continue" : "Get started") {
                guard settled else { return }
                if page < pageCount - 1 {
                    withMotion(.default) { page += 1 }
                } else {
                    onFinish()
                }
            }
        }
        .background(Color.black.ignoresSafeArea())
        .task {
            try? await Task.sleep(nanoseconds: 500_000_000)
            settled = true
        }
    }
}

/// The wide blue button at the bottom of the walkthrough and What's New
struct OnboardingButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(Color.accentColor, in: Capsule())
        }
        .frame(maxWidth: 420)
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
    }
}

/// A picture on top, then a title, a short explanation, and anything to do
/// about it. Scrolls when it doesn't fit (a small phone at a large text size).
private struct OnboardingPage<Art: View, Footer: View>: View {
    let title: String
    var superscript: String? = nil
    let message: String
    @ViewBuilder let art: Art
    @ViewBuilder let footer: Footer

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: 12)
                    art
                        .frame(maxWidth: 340)
                        .accessibilityHidden(true)
                    Spacer(minLength: 28)
                    titleView
                        .accessibilityAddTraits(.isHeader)
                    Text(message.noWidow)
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .lineSpacing(3)
                        .frame(maxWidth: 340)
                        .padding(.top, 12)
                    footer
                        .frame(maxWidth: 420)
                        .padding(.top, 24)
                    Spacer(minLength: 20)
                }
                .padding(.horizontal, 24)
                .frame(minHeight: geometry.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

extension OnboardingPage {
    private static var titleSize: CGFloat { 32 }

    /// The title, with an optional tile riding as a superscript: its top meets
    /// the title's cap height, tucked in close, like the website's wordmark.
    @ViewBuilder var titleView: some View {
        let title = Text(title)
            .font(.system(size: Self.titleSize, weight: .heavy))
            .tracking(-0.5)
            .multilineTextAlignment(.center)
        if let superscript {
            let capHeight = UIFont.systemFont(ofSize: Self.titleSize, weight: .heavy).capHeight
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                title
                Text(superscript)
                    .font(.system(size: Self.titleSize * 0.34, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 4.5)
                    .frame(height: Self.titleSize * 0.46)
                    .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .alignmentGuide(.firstTextBaseline) { $0[.top] + capHeight }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(self.title) \(superscript)")
        } else {
            title
        }
    }
}

extension OnboardingPage where Footer == EmptyView {
    init(title: String, superscript: String? = nil, message: String, @ViewBuilder art: () -> Art) {
        self.init(title: title, superscript: superscript, message: message, art: art, footer: { EmptyView() })
    }
}

// MARK: - Location

/// Asks for location on the page about nearby buses, then shows that it's on
private struct LocationRow: View {
    @EnvironmentObject private var locationManager: LocationManager

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "location.fill")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 38, height: 38)
                .background(Color.accentColor, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Location")
                    .font(.headline)
                Text("Only used to find stops near you, never collected.".noWidow)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            switch locationManager.authorizationStatus {
            case .notDetermined:
                Button("Allow") {
                    Haptics.add()
                    // Asks, and starts looking as soon as it's allowed
                    locationManager.startLocationUpdates()
                }
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .frame(minHeight: 36)
                .background(Color.accentColor, in: Capsule())
            case .authorizedWhenInUse, .authorizedAlways:
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(.green)
                    .accessibilityLabel("Allowed")
            default:
                Button("Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .font(.subheadline.weight(.bold))
                .frame(minHeight: 36)
            }
        }
        .padding(14)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

// MARK: - Pictures

/// Sample buses for the pictures, decoded the way Bus Time's are
private enum Sample {
    static func arrivals(_ route: String, _ headsign: String, _ times: [(minutes: Double, stops: Int)],
                         occupancy: String? = nil) -> [Arrival] {
        let now = Date()
        return times.compactMap { time in
            let json = """
            {"route":"\(route)","direction":0,"headsign":"\(headsign)",
             "expected":\(now.addingTimeInterval(time.minutes * 60).timeIntervalSinceReferenceDate),
             "stopsAway":\(time.stops),"progress":"normal"\(occupancy.map { ",\"occupancy\":\"\($0)\"" } ?? "")}
            """
            return try? JSONDecoder().decode(Arrival.self, from: Data(json.utf8))
        }
    }

    static func group(_ route: String, _ headsign: String, _ times: [(minutes: Double, stops: Int)],
                      occupancy: String? = nil) -> ArrivalGroup {
        ArrivalGroup(stopCode: "0", routeID: route, direction: 0,
                     arrivals: arrivals(route, headsign, times, occupancy: occupancy))
    }

    static func stop(_ code: String, _ name: String) -> BusStop {
        BusStop(code: code, name: name, latitude: 0, longitude: 0, heading: "N", routes: [], opposite: nil)
    }
}

/// An MTA bus stop flag: the bus mark over the routes that stop there, in the
/// app's own route tiles, on its pole
private struct BusStopSignArt: View {
    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 12) {
                Image(systemName: "bus.fill")
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.top, 6)
                VStack(spacing: 8) {
                    RouteBadge(routeID: "M15", style: .local, size: .large)
                    RouteBadge(routeID: "M15+", style: .sbs, size: .large)
                    RouteBadge(routeID: "M14D+", style: .sbs, size: .large)
                }
            }
            .padding(18)
            .background(Color(hex: 0x1C3F94), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.15)))
            // The pole, fading into the dark
            LinearGradient(colors: [Color(white: 0.55), Color(white: 0.55).opacity(0)], startPoint: .top, endPoint: .bottom)
                .frame(width: 8, height: 80)
        }
        .frame(maxWidth: .infinity)
    }
}

/// A stop on the Nearby page, in its own rows
private struct NearbyArt: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("1 Av / E 14 St").font(.headline)
                Spacer()
                (Text("Uptown · ") + WalkTime.format(60))
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.bottom, 4)
            ForEach([Sample.group("M15+", "Harlem 125 St", [(3.5, 2), (11.5, 7), (19.5, 12)], occupancy: "seatsAvailable"),
                     Sample.group("M15", "East Harlem 125 St", [(6.5, 4), (16.5, 10)])]) { group in
                Divider().overlay(Color(white: 0.16))
                ArrivalRow(group: group)
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 4)
        .background(Color(white: 0.085), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// The countdown's number over its Wait for bus button, and where it goes
private struct WaitArt: View {
    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 12) {
                RouteBadge(routeID: "M15+", style: .sbs, size: .large)
                Text("4 min")
                    .font(.system(size: 52, weight: .heavy))
                    .tracking(-1)
            }
            Label("Wait for bus", systemImage: "signpost.right.fill")
                .frame(maxWidth: .infinity)
                .modifier(CardLook())
            HStack(spacing: 34) {
                ArtSymbol(name: "lock.iphone", label: "Lock Screen")
                ArtSymbol(name: "platter.filled.top.iphone", label: "Dynamic Island")
            }
            .padding(.top, 6)
        }
    }
}

/// A ride in progress, as the countdown shows it
private struct RideArt: View {
    private let ride = RideTracker.Ride(
        routeID: "M15+", routeType: .sbs, direction: 0, headsign: "Harlem 125 St",
        stops: ["1 Av / E 14 St", "1 Av / E 23 St", "1 Av / E 34 St", "1 Av / E 42 St", "1 Av / E 57 St"]
            .enumerated().map { Sample.stop("\($0.offset)", $0.element) },
        reached: 2
    )

    var body: some View {
        VStack(spacing: 16) {
            Label("I'm on this bus", systemImage: "bus.fill")
                .frame(maxWidth: .infinity)
                .modifier(CardLook())
            RideCard(ride: ride, style: .sbs) {}
                .allowsHitTesting(false)
        }
    }
}

/// Favorites in the app, and the places they also appear
private struct FavoritesArt: View {
    var body: some View {
        VStack(spacing: 22) {
            FavoriteRow(favorite: FavoriteBus(stopCode: "0", routeID: "M14D+", direction: 0,
                                              stopName: "E 14 St / 1 Av", headsign: "Chelsea Piers", routeType: .sbs),
                        arrivals: Sample.arrivals("M14D+", "Chelsea Piers", [(2.5, 1), (9.5, 5), (16.5, 9)]),
                        loaded: true)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Color(white: 0.085), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            HStack(spacing: 34) {
                ArtSymbol(name: "heart.fill", label: "Favorites", color: Color(hex: 0xFF4F8B))
                ArtSymbol(name: "apps.iphone", label: "Widgets")
                ArtSymbol(name: "applewatch", label: "Watch")
            }
        }
    }
}

/// An SF Symbol with a word under it, for where a feature shows up
private struct ArtSymbol: View {
    let name: String
    let label: String
    var color: Color = .white

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: name)
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(color)
                .frame(height: 36)
            Text(label)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
        }
    }
}

/// The countdown's card buttons, for a picture of one
private struct CardLook: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.vertical, 14)
            .background(Color(white: 0.11), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

extension String {
    /// Joins the last two words with a non-breaking space so a line never ends
    /// with a single word on its own
    var noWidow: String {
        guard let space = range(of: " ", options: .backwards) else { return self }
        return replacingCharacters(in: space, with: "\u{00A0}")
    }
}

#Preview {
    OnboardingView { }
        .environmentObject(LocationManager())
        .preferredColorScheme(.dark)
}
