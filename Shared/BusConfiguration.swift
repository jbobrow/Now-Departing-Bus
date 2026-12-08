//
//  BusConfiguration.swift
//  Now Departing Bus
//
//  Where the data lives, shared by the app and (later) its extensions.
//

import Foundation

enum BusConfiguration {
    static let appGroup = "group.com.jonbobrow.Now-Departing-Bus"

    /// The weekly stop and route index on GitHub Pages
    static let indexBaseURL = URL(string: "https://jbobrow.github.io/Now-Departing-Bus/v1/")!
    /// The live-times Worker, which caches MTA Bus Time per stop
    static let liveBaseURL = URL(string: "https://now-departing-bus.jonathanbobrow.workers.dev/v1/")!

    /// Shared defaults, so widgets and the Watch can read favorites later
    static var defaults: UserDefaults {
        UserDefaults(suiteName: appGroup) ?? .standard
    }

    /// A folder for the downloaded index: in the app group when it's there,
    /// so extensions read the same copy
    static var cacheDirectory: URL {
        let base = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)
            ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Library/Caches/Index", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}
