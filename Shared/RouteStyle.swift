//
//  RouteStyle.swift
//  Now Departing Bus
//
//  Badge colour and tag by service type. MTA gives bus routes no colours, so
//  these mark what matters to a rider: local, limited, SBS, express or rush.
//

import SwiftUI

struct RouteStyle: Hashable {
    let color: Color
    /// The small white tag after the number: "L", "+", "R", or none
    let tag: String?

    static let local = RouteStyle(color: Color(hex: 0x2F6FE4), tag: nil)
    static let limited = RouteStyle(color: Color(hex: 0xE0312F), tag: "L")
    static let sbs = RouteStyle(color: Color(hex: 0x0AA0E0), tag: "+")
    static let express = RouteStyle(color: Color(hex: 0x119A55), tag: nil)
    static let rush = RouteStyle(color: Color(hex: 0xF08A00), tag: "R")
    /// No live bus: only the schedule to go on
    static let scheduled = RouteStyle(color: Color(hex: 0x4B4E57), tag: nil)

    static func forType(_ type: RouteType?) -> RouteStyle {
        switch type {
        case .local, .none: return .local
        case .limited: return .limited
        case .sbs: return .sbs
        case .express: return .express
        case .rush: return .rush
        }
    }

    /// The style for a route id, guessing from the id when the index doesn't know it
    static func forRoute(_ routeID: String, type: RouteType?) -> RouteStyle {
        if let type { return forType(type) }
        return routeID.hasSuffix("+") ? .sbs : .local
    }

    /// The same tag on the grey of a scheduled-only time
    func greyed() -> RouteStyle {
        RouteStyle(color: RouteStyle.scheduled.color, tag: tag)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}
