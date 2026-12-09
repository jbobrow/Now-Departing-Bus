//
//  FavoriteBadge.swift
//  Now Departing Bus
//
//  The pink heart on a route tile when you've favorited it, cut out of the
//  background like the subway app's service-change sign on a line's bullet.
//

import SwiftUI
import UIKit

/// A symbol outlined in the background's color, so it looks cut out of the tile.
/// Drawn once per size and kept, since the outline takes many passes.
struct OutlinedSymbolBadge: View {
    var symbol: String = "heart.fill"
    var color: Color = Color(hex: 0xFF4F8B)
    var size: CGFloat = 13
    var outline: CGFloat = 2
    /// The color behind the tile
    var outlineColor: Color = .black

    @Environment(\.displayScale) private var displayScale

    private static var rendered: [String: UIImage] = [:]

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
            } else {
                OutlinedSymbol(symbol: symbol, color: color, size: size, outline: outline, outlineColor: outlineColor)
            }
        }
        .padding(-outline)
        .accessibilityHidden(true)
    }

    private var image: UIImage? {
        let key = "\(symbol)/\(color)/\(size)/\(outline)/\(outlineColor)/\(displayScale)"
        if let image = Self.rendered[key] { return image }
        let renderer = ImageRenderer(content: OutlinedSymbol(symbol: symbol, color: color, size: size,
                                                             outline: outline, outlineColor: outlineColor))
        renderer.scale = displayScale
        let image = renderer.uiImage
        Self.rendered[key] = image
        return image
    }
}

/// The symbol with an even outline, traced around a circle. Padded by the outline's width.
private struct OutlinedSymbol: View {
    let symbol: String
    let color: Color
    let size: CGFloat
    let outline: CGFloat
    let outlineColor: Color

    private static let steps = 48

    var body: some View {
        let sign = Image(systemName: symbol).font(.system(size: size, weight: .bold))
        sign
            .foregroundStyle(color)
            .padding(outline)
            .background {
                outlineColor.mask { outlineShape(sign) }
            }
    }

    private func outlineShape(_ sign: some View) -> some View {
        ZStack {
            ForEach(0..<Self.steps, id: \.self) { step in
                let angle = Double(step) / Double(Self.steps) * 2 * .pi
                sign.offset(x: outline * cos(angle), y: outline * sin(angle))
                    .blendMode(.lighten)
            }
            sign.blendMode(.lighten)
        }
        .foregroundStyle(.white)
        .padding(outline)
        .background(.black)
        .compositingGroup()
        .luminanceToAlpha()
    }
}

extension View {
    /// A pink heart on the top right corner when `favorite` is true
    func favoriteBadge(_ favorite: Bool, outlineColor: Color = .black, size: CGFloat = 13) -> some View {
        modifier(FavoriteBadgeModifier(favorite: favorite, outlineColor: outlineColor, size: size))
    }
}

private struct FavoriteBadgeModifier: ViewModifier {
    let favorite: Bool
    let outlineColor: Color
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .topTrailing) {
                if favorite {
                    OutlinedSymbolBadge(size: size, outlineColor: outlineColor)
                        .offset(x: size * 0.4, y: -size * 0.4)
                        // It pops in; with Reduce Motion it fades in
                        .transition(reduceMotion ? .opacity : .scale.combined(with: .opacity))
                }
            }
            // The heart itself is decoration: say it in words
            .accessibilityValue(favorite ? "Favorite" : "")
    }
}
