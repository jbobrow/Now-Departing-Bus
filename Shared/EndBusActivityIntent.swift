//
//  EndBusActivityIntent.swift
//  Now Departing Bus
//
//  The End button on the Live Activity. It runs in the app, which ends the
//  activity; the app notices and stops what goes with it (riding turns
//  location off, following stops refreshing). Swiping the activity away on
//  the Lock Screen does the same.
//

#if os(iOS)
import ActivityKit
import AppIntents

struct EndBusActivityIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "End"
    static let isDiscoverable = false

    init() {}

    func perform() async throws -> some IntentResult {
        for activity in Activity<BusActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        return .result()
    }
}
#endif
