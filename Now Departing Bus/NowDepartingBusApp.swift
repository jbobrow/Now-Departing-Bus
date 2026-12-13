//
//  NowDepartingBusApp.swift
//  Now Departing Bus
//

import SwiftUI

@main
struct NowDepartingBusApp: App {
    @StateObject private var locationManager = LocationManager()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Before anything this launch saves, which would look like earlier use
        Onboarding.skipForEarlierInstalls()
        // Set up on every launch, including one iOS makes in the background: picks up a
        // followed bus from before, turns off location a quit ride left behind, and shows ride alerts
        _ = BusActivityManager.shared
        _ = RideTracker.shared
        // Favorites follow to the watch app
        WatchSyncManager.shared.activate()
        ReviewMoments.configure()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .tracksReviewEligibility()
                .environmentObject(locationManager)
                .preferredColorScheme(.dark)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                StopIndex.shared.refreshIfNeeded()
                // Back from the pocket: check on a bus being waited for, so if it came
                // the app can offer to ride it
                if !BusActivityManager.shared.endIfExpired() {
                    Task { await BusActivityManager.shared.refresh() }
                }
            }
        }
    }
}

struct ContentView: View {
    @State private var selectedTab = 0
    /// A widget's favorite, opened on the Favorites tab so Back returns to the list
    @State private var favoritesPath = NavigationPath()
    @ObservedObject private var index = StopIndex.shared
    @AppStorage(Onboarding.completedKey) private var hasCompletedOnboarding = false
    @State private var showOnboarding = false
    /// The last version whose What's New was shown (or that came with the walkthrough)
    @AppStorage("lastWhatsNewVersion") private var lastWhatsNewVersion = ""
    @State private var whatsNew: WhatsNew?
    @ObservedObject private var rides = RideTracker.shared
    @ObservedObject private var following = BusActivityManager.shared
    /// The ride screen, a moment behind the tracker's wish so it never collides
    /// with a sheet that's still closing (the stop picker)
    @State private var showsRide = false

    var body: some View {
        // The bar takes its own space above the tabs, so nothing in them slides under it
        VStack(spacing: 0) {
            LiveBanner()
            tabs
        }
        .background(Color.black.ignoresSafeArea())
        .overlay {
            // The bus you were waiting for is here
            if let arrived = following.arrived {
                RideThisBusPrompt(arrived: arrived) { following.arrived = nil }
                    .id(arrived.id)
            }
        }
        .animation(Motion.animation(), value: following.arrived)
        .fullScreenCover(isPresented: $showsRide, onDismiss: {
            rides.showsRideScreen = false
            if rides.ride == nil { rides.dismissArrival() }
        }) {
            RideScreen()
        }
        .onChange(of: rides.showsRideScreen, initial: true) { _, shows in
            if shows {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                    if rides.showsRideScreen { showsRide = true }
                }
            } else {
                showsRide = false
            }
        }
        .onOpenURL { url in
            guard let link = FavoriteBus.link(from: url) else { return }
            // The Live Activity of a ride opens the ride
            if rides.isRiding(routeID: link.routeID, direction: link.direction) {
                rides.showsRideScreen = true
                return
            }
            favoritesPath = NavigationPath([CountdownTarget(stopCode: link.stopCode, routeID: link.routeID,
                                                            direction: link.direction)])
            selectedTab = 2
        }
        .onAppear {
            if hasCompletedOnboarding {
                showWhatsNewIfNeeded()
            } else {
                showOnboarding = true
            }
        }
        .fullScreenCover(isPresented: $showOnboarding) {
            OnboardingView {
                hasCompletedOnboarding = true
                // A new install learns it all from the walkthrough
                lastWhatsNewVersion = WhatsNew.current?.version ?? ""
                showOnboarding = false
            }
        }
        .fullScreenCover(item: $whatsNew) { whatsNew in
            WhatsNewView(whatsNew: whatsNew) { self.whatsNew = nil }
        }
        .onChange(of: index.isLoaded, initial: true) { _, loaded in
            // Favorites saved before they kept their route type get it now, for the widgets
            if loaded { FavoritesStore.shared.fillRouteTypes { index.route($0)?.type } }
        }
    }

    /// Shows what's new, once, to someone who updated to a version that has
    /// something to show. Marked as seen as soon as it's up, so it never comes
    /// back, however it's closed.
    private func showWhatsNewIfNeeded() {
        guard let current = WhatsNew.current else { return }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-previewWhatsNew") {
            whatsNew = current
            return
        }
        #endif
        guard current.version != lastWhatsNewVersion else { return }
        lastWhatsNewVersion = current.version
        whatsNew = current
    }

    private var tabs: some View {
        TabView(selection: $selectedTab) {
            NearbyView()
                .tabItem { Label("Nearby", systemImage: "location.fill") }
                .tag(0)
            RoutesView()
                .tabItem { Label("Routes", systemImage: "bus.fill") }
                .tag(1)
            FavoritesView(path: $favoritesPath)
                .tabItem { Label("Favorites", systemImage: "heart.fill") }
                .tag(2)
        }
    }
}
