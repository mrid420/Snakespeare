//
//  GameOverShareCard.swift
//  Snakespeare
//

import CoreText
import SwiftUI
import UIKit

/// Score + epitaph over a frozen playfield, at Instagram 4:5 (1080×1350).
struct GameOverShareCard: View {
    var camera: CGPoint
    var crop: CGSize
    var worldCenter: CGPoint
    var worldRadius: CGFloat
    var floaters: [WordSnakeEngine.Floater]
    var glyphs: [WordSnakeEngine.Glyph]
    var font: UIFont
    var score: Int
    var epitaph: String

    private var scale: CGFloat {
        PlayfieldRenderer.sharePixelSize.width / max(crop.width, 1)
    }

    var body: some View {
        let card = PlayfieldRenderer.sharePixelSize
        ZStack {
            Color.canvasBlack

            Canvas { context, _ in
                var world = context
                world.scaleBy(x: scale, y: scale)
                world.translateBy(x: -camera.x, y: -camera.y)
                let arena = CGRect(
                    x: worldCenter.x - worldRadius,
                    y: worldCenter.y - worldRadius,
                    width: worldRadius * 2,
                    height: worldRadius * 2
                )
                var dots = world
                dots.clip(to: Path(ellipseIn: arena))
                PlayfieldRenderer.drawGrid(
                    in: dots,
                    camera: camera,
                    viewport: crop,
                    worldCenter: worldCenter,
                    worldRadius: worldRadius
                )
                PlayfieldRenderer.drawWorldBounds(in: world, arena: arena)
                PlayfieldRenderer.drawFloaters(
                    in: world,
                    camera: camera,
                    viewport: crop,
                    floaters: floaters,
                    fontName: font.fontName
                )
                PlayfieldRenderer.drawGlyphs(
                    glyphs,
                    in: world,
                    camera: camera,
                    viewport: crop,
                    font: font
                )
            }

            Color.black.opacity(0.62)

            GameOverScoreCopy(
                score: score,
                epitaph: epitaph,
                scale: scale * Self.shareCopyScale,
                typesEpitaph: false
            )
            .padding(.leading, 24 * scale)
            .padding(.trailing, 32 * scale)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .offset(y: -40 * scale)
        }
        .frame(width: card.width, height: card.height)
        .preferredColorScheme(.dark)
    }

    /// Uniform extra size for score + epitaph on the share card only.
    private static let shareCopyScale: CGFloat = 1.5

    @MainActor
    static func image(engine: WordSnakeEngine, score: Int, epitaph: String) -> UIImage? {
        let viewport = engine.viewportSize
        let crop = PlayfieldRenderer.shareCrop(viewport: viewport)
        let camera = PlayfieldRenderer.shareCamera(
            origin: engine.cameraOrigin,
            viewport: viewport.width > 0 ? viewport : crop,
            crop: crop
        )
        let card = GameOverShareCard(
            camera: camera,
            crop: crop,
            worldCenter: engine.worldCenter,
            worldRadius: engine.worldRadius,
            floaters: engine.floaters,
            glyphs: engine.glyphs,
            font: engine.font,
            score: score,
            epitaph: epitaph
        )
        let renderer = ImageRenderer(content: card)
        renderer.scale = 1
        renderer.isOpaque = true
        renderer.proposedSize = ProposedViewSize(
            width: PlayfieldRenderer.sharePixelSize.width,
            height: PlayfieldRenderer.sharePixelSize.height
        )
        return renderer.uiImage
    }
}

struct GameOverScoreCopy: View {
    var score: Int
    var epitaph: String
    var scale: CGFloat = 1
    var typesEpitaph: Bool = false

    @State private var revealedCount = 0

    private var scoreFontSize: CGFloat { 120 * scale }
    private var epitaphFontSize: CGFloat { 24 * scale }

    private var visibleEpitaph: String {
        guard typesEpitaph else { return epitaph }
        return String(Array(epitaph).prefix(revealedCount))
    }

    var body: some View {
        let copy = VStack(alignment: .leading, spacing: 10 * scale) {
            HaloedText(
                text: "\(score)",
                font: .custom("HelveticaNeue", size: scoreFontSize).weight(.light),
                uiFont: scoreUIFont,
                scale: scale
            )
            HaloedText(
                text: visibleEpitaph,
                font: .system(size: epitaphFontSize, weight: .regular, design: .rounded),
                uiFont: epitaphUIFont,
                scale: scale
            )
        }
        if typesEpitaph {
            copy.task(id: epitaph) {
                revealedCount = 0
                let characters = Array(epitaph)
                guard !characters.isEmpty else { return }
                for count in 1...characters.count {
                    try? await Task.sleep(for: .milliseconds(42))
                    guard !Task.isCancelled else { return }
                    revealedCount = count
                }
            }
        } else {
            copy
        }
    }

    private var scoreUIFont: UIFont {
        UIFont(name: "HelveticaNeue-Light", size: scoreFontSize)
            ?? .systemFont(ofSize: scoreFontSize, weight: .light)
    }

    private var epitaphUIFont: UIFont {
        let base = UIFont.systemFont(ofSize: epitaphFontSize, weight: .regular)
        guard let rounded = base.fontDescriptor.withDesign(.rounded) else { return base }
        return UIFont(descriptor: rounded, size: epitaphFontSize)
    }
}

/// Black copies behind the type. `.shadow` is invisible on the dark overlay and often dropped by ImageRenderer.
private struct HaloedText: View {
    var text: String
    var font: Font
    var uiFont: UIFont
    var scale: CGFloat

    var body: some View {
        let ink = -GlyphInk.leading(of: text, font: uiFont)
        let sized = max(uiFont.pointSize, 1)
        let bloom = max(12 * scale, sized * 0.22)

        ZStack(alignment: .leading) {
            Text(text)
                .font(font)
                .foregroundStyle(.black)
                .multilineTextAlignment(.leading)
                .blur(radius: bloom * 1.7)
                .opacity(0.4)
            Text(text)
                .font(font)
                .foregroundStyle(.black)
                .multilineTextAlignment(.leading)
                .blur(radius: bloom)
                .opacity(0.7)
            Text(text)
                .font(font)
                .foregroundStyle(.black)
                .multilineTextAlignment(.leading)
                .blur(radius: bloom * 0.4)
                .opacity(0.85)
            Text(text)
                .font(font)
                .foregroundStyle(.white.opacity(0.95))
                .multilineTextAlignment(.leading)
        }
        .padding(bloom * 2.2)
        .padding(-bloom * 2.2)
        .offset(x: ink)
    }
}

enum GlyphInk {
    static func leading(of string: String, font: UIFont) -> CGFloat {
        let firstLine = string.split(whereSeparator: \.isNewline).first.map(String.init) ?? string
        guard let first = firstLine.first else { return 0 }
        var units = Array(String(first).utf16)
        var glyphs = [CGGlyph](repeating: 0, count: units.count)
        let ctFont = font as CTFont
        guard CTFontGetGlyphsForCharacters(ctFont, &units, &glyphs, units.count) else { return 0 }
        var rect = CGRect.zero
        CTFontGetBoundingRectsForGlyphs(ctFont, .horizontal, &glyphs, &rect, 1)
        return rect.minX
    }
}

enum ShareSheet {
    static func present(items: [Any]) {
        guard let root = keyWindow?.rootViewController else { return }
        var top = root
        while let presented = top.presentedViewController {
            top = presented
        }
        let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = top.view
            popover.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0)
            popover.permittedArrowDirections = []
        }
        top.present(sheet, animated: true)
    }

    private static var keyWindow: UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive }?.windows.first { $0.isKeyWindow }
            ?? scenes.flatMap(\.windows).first { $0.isKeyWindow }
            ?? scenes.flatMap(\.windows).first
    }
}
