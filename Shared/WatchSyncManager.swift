//
//  WatchSyncManager.swift
//  Now Departing Bus
//
//  Sends the phone's favorites to the watch with
//  WCSession.updateApplicationContext: a "latest wins" push that the watch
//  picks up the next time it wakes, even if it was off when they changed.
//  Modeled on the subway app's. The phone owns the list; the watch keeps a copy.
//
//  Guarded by canImport(WatchConnectivity), and left out of the widget
//  extensions, which have no session of their own.
//

#if canImport(WatchConnectivity)
import Foundation
import Combine
import WatchConnectivity

final class WatchSyncManager: NSObject {
    static let shared = WatchSyncManager()

    private var cancellables = Set<AnyCancellable>()

    private override init() { super.init() }

    func activate() {
        guard WCSession.isSupported(), WCSession.default.delegate == nil else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
        #if os(iOS)
        // Every change goes out as it happens; the first comes with activation
        FavoritesStore.shared.$favorites
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] in self?.send($0) }
            .store(in: &cancellables)
        #endif
    }

    #if os(iOS)
    func send(_ favorites: [FavoriteBus]) {
        let session = WCSession.default
        // Without a paired watch running the app there's no one to tell, and the call throws
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled,
              let encoded = try? JSONEncoder().encode(favorites) else { return }
        try? session.updateApplicationContext(["favorites": encoded])
    }
    #endif
}

extension WatchSyncManager: WCSessionDelegate {
    func session(_ session: WCSession,
                 activationDidCompleteWith activationState: WCSessionActivationState,
                 error: Error?) {
        #if os(iOS)
        // Covers a watch paired, or the app installed on it, since the last change
        DispatchQueue.main.async { self.send(FavoritesStore.shared.favorites) }
        #else
        // What the phone sent while the app wasn't running
        if let favorites = Self.favorites(in: session.receivedApplicationContext) {
            DispatchQueue.main.async { FavoritesStore.shared.replace(with: favorites) }
        }
        #endif
    }

    #if os(watchOS)
    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let favorites = Self.favorites(in: applicationContext) else { return }
        DispatchQueue.main.async { FavoritesStore.shared.replace(with: favorites) }
    }
    #endif

    private static func favorites(in context: [String: Any]) -> [FavoriteBus]? {
        guard let data = context["favorites"] as? Data else { return nil }
        return try? JSONDecoder().decode([FavoriteBus].self, from: data)
    }

    #if os(iOS)
    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        // Switching to another watch: start a session for it
        WCSession.default.activate()
    }
    #endif
}
#endif
