//
//  NowDepartingBusWatchApp.swift
//  Now Departing Bus Watch App
//
//  Two pages, as in the subway app's watch app: the stops around you and
//  your favorites (synced from the phone). A row opens its countdown.
//

import SwiftUI
import WatchKit

@main
struct NowDepartingBusWatchApp: App {
    @StateObject private var locationManager = LocationManager()

    init() {
        WatchSyncManager.shared.activate()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(locationManager)
        }
    }
}

struct ContentView: View {
    enum Page: Hashable { case nearby, favorites }

    @EnvironmentObject private var locationManager: LocationManager
    @ObservedObject private var favorites = FavoritesStore.shared
    @ObservedObject private var index = StopIndex.shared
    @Environment(\.scenePhase) private var scenePhase

    /// Favorites first when there are any: they're why most people open it
    @State private var page: Page = FavoritesStore.shared.favorites.isEmpty ? .nearby : .favorites
    @State private var path: [WatchTarget] = []

    var body: some View {
        NavigationStack(path: $path) {
            TabView(selection: $page) {
                NearbyView(isActive: isShowing(.nearby), onSelect: open)
                    .tag(Page.nearby)
                FavoritesView(isActive: isShowing(.favorites), onSelect: open)
                    .tag(Page.favorites)
            }
            .tabViewStyle(.page)
            .navigationDestination(for: WatchTarget.self) { target in
                CountdownView(target: target)
            }
        }
        // A complication's tap: its bus's countdown, over Favorites so Back lands there
        .onOpenURL { url in
            guard let link = FavoriteBus.link(from: url) else { return }
            let saved = favorites.favorites.first {
                $0.stopCode == link.stopCode && $0.routeID == link.routeID && $0.direction == link.direction
            }
            page = .favorites
            path = [WatchTarget(stopCode: link.stopCode, routeID: link.routeID, direction: link.direction,
                                stopName: saved?.stopName ?? index.stop(link.stopCode)?.name ?? "",
                                headsign: saved?.headsign ?? "")]
        }
        .onChange(of: isShowing(.nearby), initial: true) { _, showing in
            // Location only while Nearby is on screen
            if showing {
                locationManager.startLocationUpdates()
            } else {
                locationManager.stopLocationUpdates()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { StopIndex.shared.refreshIfNeeded() }
        }
    }

    /// The page is the one on screen, with no countdown over it, and the app in front
    private func isShowing(_ candidate: Page) -> Bool {
        page == candidate && path.isEmpty && scenePhase == .active
    }

    private func open(_ target: WatchTarget) {
        WKInterfaceDevice.current().play(.click)
        path.append(target)
    }
}
