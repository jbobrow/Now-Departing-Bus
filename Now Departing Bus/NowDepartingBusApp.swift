//
//  NowDepartingBusApp.swift
//  Now Departing Bus
//

import SwiftUI

@main
struct NowDepartingBusApp: App {
    @StateObject private var locationManager = LocationManager()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(locationManager)
                .preferredColorScheme(.dark)
                .task {
                    // Set up early: picks up a followed bus from before, and shows ride alerts
                    _ = BusActivityManager.shared
                    _ = RideTracker.shared
                }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { StopIndex.shared.refreshIfNeeded() }
        }
    }
}

struct ContentView: View {
    @State private var selectedTab = 0
    /// A widget's favorite, opened on the Favorites tab so Back returns to the list
    @State private var favoritesPath = NavigationPath()
    @ObservedObject private var index = StopIndex.shared

    var body: some View {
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
        .onOpenURL { url in
            guard let link = FavoriteBus.link(from: url) else { return }
            favoritesPath = NavigationPath([CountdownTarget(stopCode: link.stopCode, routeID: link.routeID,
                                                            direction: link.direction)])
            selectedTab = 2
        }
        .onChange(of: index.isLoaded, initial: true) { _, loaded in
            // Favorites saved before they kept their route type get it now, for the widgets
            if loaded { FavoritesStore.shared.fillRouteTypes { index.route($0)?.type } }
        }
    }
}
