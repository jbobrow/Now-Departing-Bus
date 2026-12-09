//
//  ReviewMoments.swift
//  Now Departing Bus
//
//  When this app tells the shared ReviewPrompter (kept identical to the
//  subway app's) that something went well, and when it may ask. It asks only
//  right after a favorite is saved, as the subway app does, and never while
//  you're riding or waiting for a bus, or when Bus Time just failed.
//

import Foundation

/// The App Store's number for this app, for Share and Rate on the About page.
/// TODO(Jon): set to the id from App Store Connect (the digits in the app's
/// App Store link). While it's nil, About leaves out Share and Rate.
let busAppStoreID: String? = nil

@MainActor
enum ReviewMoments {
    /// Checked many times a day, often on the way to a bus: ask only people
    /// who've relied on it for a week or so. The subway app's numbers.
    static func configure() {
        let policy = ReviewPrompter.shared
        policy.policy.minActiveDays = 7
        policy.policy.minDaysSinceFirstUse = 10
        policy.policy.minSignificantEvents = 10
        policy.policy.presentationDelay = 2
    }

    /// Live times came in for the bus someone opened: what the app is for
    static func liveTimesShown() {
        ReviewPrompter.shared.recordSignificantEvent()
    }

    /// A ride counted all the way to its stop: worth more than a glance at times.
    /// No ask here: they're stepping off a bus.
    static func rideCompleted() {
        ReviewPrompter.shared.recordSignificantEvent(weight: 2)
    }

    /// Saving a bus is a calm, deliberate moment, so it's when we may ask
    static func favoriteSaved(afterError: Bool = false) {
        let busy = RideTracker.shared.ride != nil || BusActivityManager.shared.followed != nil
        ReviewPrompter.shared.recordSignificantEvent(promptIfAppropriate: !busy && !afterError)
    }

    /// Someone opened a countdown: they're checking a bus, so not now
    static func checkingABus() {
        ReviewPrompter.shared.cancelPendingRequest()
    }
}
