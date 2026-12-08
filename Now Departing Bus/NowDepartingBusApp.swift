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
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { StopIndex.shared.refreshIfNeeded() }
        }
    }
}

struct ContentView: View {
    var body: some View {
        TabView {
            NearbyView()
                .tabItem { Label("Nearby", systemImage: "location.fill") }
            RoutesView()
                .tabItem { Label("Routes", systemImage: "bus.fill") }
            FavoritesView()
                .tabItem { Label("Favorites", systemImage: "heart.fill") }
        }
    }
}
