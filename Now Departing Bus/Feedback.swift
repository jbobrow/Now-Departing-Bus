//
//  Feedback.swift
//  Now Departing Bus
//
//  Haptics and motion, kept in one place so every screen answers a tap the
//  same way and every animation honours Reduce Motion.
//

import SwiftUI
import UIKit

/// The taps the subway app gives: a firmer one for adding or switching,
/// a lighter one for taking something away
enum Haptics {
    /// Adding a favorite, starting to wait or ride, switching direction or side
    static func add() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    /// Removing a favorite, ending a wait or a ride
    static func remove() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    /// Your bus is here, or you're at your stop: hard to miss in a pocket
    static func arrived() {
        let haptic = UINotificationFeedbackGenerator()
        haptic.notificationOccurred(.success)
    }

    /// Picking one of a few choices (a borough)
    static func select() {
        UISelectionFeedbackGenerator().selectionChanged()
    }
}

/// Animations that move things for most people, and simply fade with Reduce
/// Motion on: sliding and scaling are what bother people, fades don't.
enum Motion {
    static var isReduced: Bool { UIAccessibility.isReduceMotionEnabled }

    static func animation(_ animation: Animation = .snappy) -> Animation {
        isReduced ? .easeInOut(duration: 0.2) : animation
    }

    static func transition(_ transition: AnyTransition) -> AnyTransition {
        isReduced ? .opacity : transition
    }
}

/// `withAnimation`, faded instead of moved when Reduce Motion is on
@discardableResult
func withMotion<Result>(_ animation: Animation = .snappy, _ body: () throws -> Result) rethrows -> Result {
    try withAnimation(Motion.animation(animation), body)
}
