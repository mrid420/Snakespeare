//
//  PlayfieldRenderer.swift
//  Snakespeare
//

import SwiftUI
import UIKit

/// Shared playfield drawing for the live canvas and the game-over share card.
enum PlayfieldRenderer {
    static let gridSpacing: CGFloat = 52
    static let gridDotRadius: CGFloat = 1.15
    static let sharePixelSize = CGSize(width: 1080, height: 1350)

    static func drawGrid(
        in context: GraphicsContext,
        camera: CGPoint,
        viewport: CGSize,
        worldCenter: CGPoint,
        worldRadius: CGFloat,
        ink: Color
    ) {
        let visible = CGRect(origin: camera, size: viewport).insetBy(dx: -gridSpacing, dy: -gridSpacing)
        let bounds = CGRect(
            x: worldCenter.x - worldRadius,
            y: worldCenter.y - worldRadius,
            width: worldRadius * 2,
            height: worldRadius * 2
        ).intersection(visible)
        guard !bounds.isNull, !bounds.isEmpty else { return }

        let startX = (bounds.minX / gridSpacing).rounded(.down) * gridSpacing
        let startY = (bounds.minY / gridSpacing).rounded(.down) * gridSpacing

        var path = Path()
        var y = startY
        var row = Int((startY / gridSpacing).rounded(.down))
        while y <= bounds.maxY {
            let rowOffset = row.isMultiple(of: 2) ? 0 : gridSpacing / 2
            var x = startX + rowOffset
            while x <= bounds.maxX {
                if hypot(x - worldCenter.x, y - worldCenter.y) <= worldRadius {
                    path.addEllipse(
                        in: CGRect(
                            x: x - gridDotRadius,
                            y: y - gridDotRadius,
                            width: gridDotRadius * 2,
                            height: gridDotRadius * 2
                        )
                    )
                }
                x += gridSpacing
            }
            y += gridSpacing
            row += 1
        }

        context.fill(path, with: .color(ink.opacity(0.32)))
    }

    static func drawWorldBounds(in context: GraphicsContext, arena: CGRect, ink: Color) {
        let rim = Path(ellipseIn: arena)

        var bloom = context
        bloom.addFilter(.blur(radius: 18))
        bloom.stroke(rim, with: .color(ink.opacity(0.22)), lineWidth: 22)

        var glow = context
        glow.addFilter(.blur(radius: 7))
        glow.stroke(rim, with: .color(ink.opacity(0.4)), lineWidth: 8)

        context.stroke(rim, with: .color(ink.opacity(0.18)), lineWidth: 5)
        context.stroke(rim, with: .color(ink.opacity(0.85)), lineWidth: 1.5)
    }

    static func drawFloaters(
        in context: GraphicsContext,
        camera: CGPoint,
        viewport: CGSize,
        floaters: [WordSnakeEngine.Floater],
        fontName: String,
        ink: Color,
        scaleForIndex: (Int) -> CGFloat = { _ in 1 },
        isVisible: (Int) -> Bool = { _ in true }
    ) {
        let visible = CGRect(origin: camera, size: viewport).insetBy(dx: -80, dy: -80)
        var resolved: [Int: GraphicsContext.ResolvedText] = [:]

        func drawFloater(index: Int, floater: WordSnakeEngine.Floater) {
            guard !floater.isCollected else { return }
            guard isVisible(index) else { return }
            guard visible.contains(floater.position) else { return }
            let sizeKey = Int(floater.fontSize.rounded())
            let cacheKey = sizeKey &* 64 &+ Int(floater.character.asciiValue ?? 0)
            let text: GraphicsContext.ResolvedText
            if let cached = resolved[cacheKey] {
                text = cached
            } else {
                let uiFont = UIFont(name: fontName, size: CGFloat(sizeKey)) ?? .boldSystemFont(ofSize: CGFloat(sizeKey))
                text = context.resolve(
                    Text(String(floater.character))
                        .font(Font(uiFont))
                        .foregroundStyle(ink)
                )
                resolved[cacheKey] = text
            }

            let pop = scaleForIndex(index) * floater.visualScale
            var layer = context
            layer.opacity = Double(floater.opacity) * Double(min(1, pop * 1.4))
            layer.translateBy(x: floater.position.x, y: floater.position.y)
            layer.rotate(by: .radians(Double(floater.angle)))
            if pop != 1 {
                layer.scaleBy(x: pop, y: pop)
            }
            layer.draw(text, at: .zero, anchor: .center)
        }

        for (index, floater) in floaters.enumerated() where !floater.isIngesting {
            drawFloater(index: index, floater: floater)
        }
        for (index, floater) in floaters.enumerated() where floater.isIngesting {
            drawFloater(index: index, floater: floater)
        }
    }

    static func drawGlyphs(
        _ glyphs: [WordSnakeEngine.Glyph],
        in context: GraphicsContext,
        camera: CGPoint,
        viewport: CGSize,
        font: UIFont,
        ink: Color,
        headGlow: CGFloat = 0,
        headOpacity: CGFloat = 1
    ) {
        let resolvedFont = Font(font)
        var resolved: [Character: GraphicsContext.ResolvedText] = [:]
        let visible = CGRect(origin: camera, size: viewport).insetBy(dx: -80, dy: -80)

        for (index, glyph) in glyphs.enumerated() where !glyph.character.isWhitespace {
            guard visible.contains(glyph.position) else { continue }
            let text: GraphicsContext.ResolvedText
            if let cached = resolved[glyph.character] {
                text = cached
            } else {
                text = context.resolve(
                    Text(String(glyph.character)).font(resolvedFont).foregroundStyle(ink)
                )
                resolved[glyph.character] = text
            }

            let introGlow = index == 0 ? headGlow : 0
            let glow = max(glyph.glow, introGlow)
            let fade = index == 0 ? headOpacity : 1

            var layer = context
            layer.opacity = Double(glyph.opacity) * Double(fade)
            layer.translateBy(x: glyph.position.x, y: glyph.position.y)
            layer.rotate(by: .radians(Double(glyph.angle)))
            layer.scaleBy(x: glyph.scale, y: glyph.scale)
            if glow > 0.02 {
                var bloom = layer
                bloom.addFilter(.blur(radius: 12))
                bloom.opacity = Double(glow) * 0.9
                bloom.draw(text, at: .zero, anchor: .center)
                var halo = layer
                halo.addFilter(.blur(radius: 5))
                halo.opacity = Double(glow)
                halo.draw(text, at: .zero, anchor: .center)
            }
            layer.draw(text, at: .zero, anchor: .center)
        }
    }

    static func drawFireworks(
        _ cubes: [WordSnakeEngine.FireworkCube],
        in context: GraphicsContext,
        camera: CGPoint,
        viewport: CGSize,
        ink: Color
    ) {
        guard !cubes.isEmpty else { return }
        let visible = CGRect(origin: camera, size: viewport).insetBy(dx: -24, dy: -24)
        var resolved: [String: GraphicsContext.ResolvedText] = [:]
        for cube in cubes {
            guard visible.contains(cube.position) else { continue }
            let t = min(max(cube.age / max(cube.life, 0.001), 0), 1)
            let fade = 1 - t * t
            let sizeKey = Int(cube.size.rounded())
            let cacheKey = "\(cube.character)-\(sizeKey)"
            let text: GraphicsContext.ResolvedText
            if let cached = resolved[cacheKey] {
                text = cached
            } else {
                let drawn = context.resolve(
                    Text(String(cube.character))
                        .font(.custom("HelveticaNeue", size: cube.size))
                        .foregroundStyle(ink)
                )
                resolved[cacheKey] = drawn
                text = drawn
            }
            var layer = context
            layer.opacity = Double(fade)
            layer.translateBy(x: cube.position.x, y: cube.position.y)
            layer.rotate(by: .radians(Double(cube.angle)))
            layer.draw(text, at: .zero, anchor: .center)
        }
    }

    /// 4:5 window centered on the live camera, in world points.
    static func shareCrop(viewport: CGSize) -> CGSize {
        let fallback = CGSize(width: 390, height: 844)
        let view = viewport.width > 0 && viewport.height > 0 ? viewport : fallback
        let aspect = sharePixelSize.width / sharePixelSize.height
        if view.width / view.height < aspect {
            return CGSize(width: view.height * aspect, height: view.height)
        }
        return CGSize(width: view.width, height: view.width / aspect)
    }

    static func shareCamera(origin: CGPoint, viewport: CGSize, crop: CGSize) -> CGPoint {
        CGPoint(
            x: origin.x + (viewport.width - crop.width) / 2,
            y: origin.y + (viewport.height - crop.height) / 2
        )
    }
}
