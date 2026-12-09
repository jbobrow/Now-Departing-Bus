//
//  RouteBadge.swift
//  Now Departing Bus
//
//  Route tiles are rounded rectangles, like the boxes on a bus stop sign:
//  they fit "M15" or "SIM33C" where a circle can't.
//

import SwiftUI

struct RouteBadge: View {
    enum Size {
        case small, medium, large, extraLarge

        var height: CGFloat {
            switch self {
            case .small: return 30
            case .medium: return 40
            case .large: return 44
            case .extraLarge: return 58
            }
        }
        var minWidth: CGFloat {
            switch self {
            case .small: return 48
            case .medium: return 56
            case .large: return 68
            case .extraLarge: return 90
            }
        }
        var fontSize: CGFloat {
            switch self {
            case .small: return 15
            case .medium: return 19
            case .large: return 21
            case .extraLarge: return 28
            }
        }
        var cornerRadius: CGFloat {
            switch self {
            case .small: return 8
            case .medium: return 9
            case .large: return 11
            case .extraLarge: return 13
            }
        }
    }

    let routeID: String
    let style: RouteStyle
    var size: Size = .small

    var body: some View {
        HStack(spacing: size.fontSize * 0.2) {
            Text(BusRoute.shortName(for: routeID))
                .font(.system(size: size.fontSize, weight: .heavy))
                .tracking(-0.3)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if let tag = style.tag {
                Text(tag)
                    .font(.system(size: size.fontSize * 0.68, weight: .black))
                    .foregroundStyle(style.color)
                    .frame(minWidth: size.fontSize * 0.9)
                    .padding(.vertical, 1)
                    .background(.white, in: RoundedRectangle(cornerRadius: 3, style: .continuous))
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, size.fontSize * 0.45)
        .frame(minWidth: size.minWidth, minHeight: size.height, maxHeight: size.height)
        .background(style.color, in: RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.spokenName(routeID, style: style))
    }

    static func spokenName(_ routeID: String, style: RouteStyle) -> String {
        let short = BusRoute.shortName(for: routeID)
        switch style.tag {
        case "+": return "\(short) Select Bus Service"
        case "L": return "\(short) Limited"
        case "R": return "\(short) Rush"
        default: return short
        }
    }
}

/// Three small bars for how full a bus is; hidden when the bus doesn't report it
struct CrowdingBars: View {
    let occupancy: Occupancy

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<3, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(i < occupancy.level ? Color(white: 0.92) : Color(white: 0.36))
                    .frame(width: 4, height: 10)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(occupancy.label)
    }
}

#Preview {
    VStack(spacing: 12) {
        HStack {
            RouteBadge(routeID: "M15", style: .local)
            RouteBadge(routeID: "M15+", style: .sbs)
            RouteBadge(routeID: "M4", style: .limited)
            RouteBadge(routeID: "BM3", style: .express)
            RouteBadge(routeID: "Q43", style: .rush)
        }
        RouteBadge(routeID: "M15+", style: .sbs, size: .large)
        RouteBadge(routeID: "SIM33C", style: .express, size: .extraLarge)
        CrowdingBars(occupancy: .standingAvailable)
    }
    .padding()
    .background(.black)
}
