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
    var didWin: Bool = false

    @Environment(AppAppearance.self) private var appearance

    private var scale: CGFloat {
        PlayfieldRenderer.sharePixelSize.width / max(crop.width, 1)
    }

    var body: some View {
        let card = PlayfieldRenderer.sharePixelSize
        ZStack {
            appearance.canvas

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
                    worldRadius: worldRadius,
                    ink: appearance.ink
                )
                PlayfieldRenderer.drawWorldBounds(in: world, arena: arena, ink: appearance.ink)
                PlayfieldRenderer.drawFloaters(
                    in: world,
                    camera: camera,
                    viewport: crop,
                    floaters: floaters,
                    fontName: font.fontName,
                    ink: appearance.ink
                )
                PlayfieldRenderer.drawGlyphs(
                    glyphs,
                    in: world,
                    camera: camera,
                    viewport: crop,
                    font: font,
                    ink: appearance.ink
                )
            }

            appearance.canvas.opacity(0.62)

            GameOverScoreCopy(
                score: score,
                epitaph: epitaph,
                didWin: didWin,
                scale: scale * Self.shareCopyScale,
                typesEpitaph: false
            )
            .padding(.leading, 24 * scale)
            .padding(.trailing, 32 * scale)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .offset(y: -40 * scale)
        }
        .frame(width: card.width, height: card.height)
        .preferredColorScheme(appearance.invertColors ? .light : .dark)
    }

    /// Uniform extra size for score + epitaph on the share card only.
    private static let shareCopyScale: CGFloat = 1.5

    @MainActor
    static func image(
        engine: WordSnakeEngine,
        score: Int,
        epitaph: String,
        appearance: AppAppearance
    ) -> UIImage? {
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
            epitaph: epitaph,
            didWin: engine.hasWon
        )
        .environment(appearance)
        return render(card)
    }

    /// Score copy on the dark field, for share when there is no live playfield.
    @MainActor
    static func image(
        score: Int,
        epitaph: String,
        didWin: Bool = false,
        appearance: AppAppearance
    ) -> UIImage? {
        let size = PlayfieldRenderer.sharePixelSize
        let scale = size.width / 390
        let card = ZStack {
            appearance.canvas
            appearance.canvas.opacity(0.62)
            GameOverScoreCopy(
                score: score,
                epitaph: epitaph,
                didWin: didWin,
                scale: scale * shareCopyScale,
                typesEpitaph: false
            )
            .padding(.leading, 24 * scale)
            .padding(.trailing, 32 * scale)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .offset(y: -40 * scale)
        }
        .frame(width: size.width, height: size.height)
        .preferredColorScheme(appearance.invertColors ? .light : .dark)
        .environment(appearance)
        return render(card)
    }

    @MainActor
    private static func render<Card: View>(_ card: Card) -> UIImage? {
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
    var didWin: Bool = false
    var scale: CGFloat = 1
    var typesEpitaph: Bool = false

    /// Point sizes before `scale` (share cards multiply). Tweak these.
    static let victoryFontSize: CGFloat = 70
    static let vanquishedFontSize: CGFloat = 55
    static let scoreFontSize: CGFloat = 120
    static let epitaphFontSize: CGFloat = 24

    @State private var revealedCount = 0
    @State private var lineWidth: CGFloat = 0

    private var banner: String { didWin ? "Victory!" : "Vanquished." }

    /// Full epitaph with wrap points already baked in, so typing cannot reshuffle lines.
    private var lockedEpitaph: String {
        EpitaphTypeset.wrap(epitaph, font: epitaphUIFont, width: lineWidth)
    }

    /// Win banner holds the slot so score and epitaph sit in the same place on a loss.
    private var victorySize: CGFloat { Self.victoryFontSize * scale }
    private var bannerSize: CGFloat {
        (didWin ? Self.victoryFontSize : Self.vanquishedFontSize) * scale
    }
    private var scoreSize: CGFloat { Self.scoreFontSize * scale }
    private var epitaphSize: CGFloat { Self.epitaphFontSize * scale }

    private var visibleEpitaph: String {
        guard typesEpitaph else { return lockedEpitaph }
        return String(Array(lockedEpitaph).prefix(revealedCount))
    }

    var body: some View {
        let copy = VStack(alignment: .leading, spacing: 10 * scale) {
            bannerSlot
            HaloedText(
                text: "\(score)",
                font: .custom("HelveticaNeue-Light", size: scoreSize),
                uiFont: scoreUIFont,
                scale: scale
            )
            epitaphSlot
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            GeometryReader { geo in
                Color.clear.preference(key: EpitaphLineWidthKey.self, value: geo.size.width)
            }
        }
        .onPreferenceChange(EpitaphLineWidthKey.self) { lineWidth = $0 }
        if typesEpitaph {
            copy.task(id: "\(Int(lineWidth.rounded()))|\(lockedEpitaph)") {
                revealedCount = 0
                guard lineWidth > 1 else { return }
                let characters = Array(lockedEpitaph)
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

    private var bannerSlot: some View {
        ZStack(alignment: .bottomLeading) {
            HaloedText(
                text: "Victory!",
                font: .custom("HelveticaNeue-Bold", size: victorySize),
                uiFont: victoryUIFont,
                scale: scale
            )
            .hidden()
            .accessibilityHidden(true)
            HaloedText(
                text: banner,
                font: .custom("HelveticaNeue-Bold", size: bannerSize),
                uiFont: bannerUIFont,
                scale: scale
            )
        }
    }

    /// Full epitaph holds the height from the first frame; typed text draws on top.
    @ViewBuilder
    private var epitaphSlot: some View {
        let drawn = HaloedText(
            text: visibleEpitaph,
            font: .custom("HelveticaNeue-Bold", size: epitaphSize),
            uiFont: epitaphUIFont,
            scale: scale
        )
        if typesEpitaph {
            ZStack(alignment: .topLeading) {
                HaloedText(
                    text: lockedEpitaph,
                    font: .custom("HelveticaNeue-Bold", size: epitaphSize),
                    uiFont: epitaphUIFont,
                    scale: scale
                )
                .hidden()
                .accessibilityHidden(true)
                drawn
            }
        } else {
            drawn
        }
    }

    private var victoryUIFont: UIFont {
        UIFont(name: "HelveticaNeue-Bold", size: victorySize)
            ?? .systemFont(ofSize: victorySize, weight: .bold)
    }

    private var bannerUIFont: UIFont {
        UIFont(name: "HelveticaNeue-Bold", size: bannerSize)
            ?? .systemFont(ofSize: bannerSize, weight: .bold)
    }

    private var scoreUIFont: UIFont {
        UIFont(name: "HelveticaNeue-Light", size: scoreSize)
            ?? .systemFont(ofSize: scoreSize, weight: .light)
    }

    private var epitaphUIFont: UIFont {
        UIFont(name: "HelveticaNeue-Bold", size: epitaphSize)
            ?? .systemFont(ofSize: epitaphSize, weight: .bold)
    }
}

/// Assigns each word to a line from the finished epitaph and the real text width.
enum EpitaphTypeset {
    static func wrap(_ text: String, font: UIFont, width: CGFloat) -> String {
        guard width > 1 else { return text }
        let limit = max(width - 2, 1)
        return text
            .split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .map { wrapParagraph(String($0), font: font, width: limit) }
            .joined(separator: "\n")
    }

    private static func wrapParagraph(_ paragraph: String, font: UIFont, width: CGFloat) -> String {
        let words = paragraph.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return "" }
        var lines: [String] = []
        var current = ""
        for word in words {
            let next = current.isEmpty ? word : current + " " + word
            if current.isEmpty || measure(next, font: font) <= width {
                current = next
            } else {
                lines.append(current)
                current = word
            }
        }
        if !current.isEmpty { lines.append(current) }
        return lines.joined(separator: "\n")
    }

    private static func measure(_ string: String, font: UIFont) -> CGFloat {
        ceil((string as NSString).size(withAttributes: [.font: font]).width)
    }
}

private struct EpitaphLineWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// Black copies behind the type. `.shadow` is invisible on the dark overlay and often dropped by ImageRenderer.
private struct HaloedText: View {
    var text: String
    var font: Font
    var uiFont: UIFont
    var scale: CGFloat

    @Environment(AppAppearance.self) private var appearance

    var body: some View {
        let ink = -GlyphInk.leading(of: text, font: uiFont)
        let sized = max(uiFont.pointSize, 1)
        let bloom = max(12 * scale, sized * 0.22)

        ZStack(alignment: .leading) {
            Text(text)
                .font(font)
                .foregroundStyle(appearance.canvas)
                .multilineTextAlignment(.leading)
                .blur(radius: bloom * 1.7)
                .opacity(0.4)
            Text(text)
                .font(font)
                .foregroundStyle(appearance.canvas)
                .multilineTextAlignment(.leading)
                .blur(radius: bloom)
                .opacity(0.7)
            Text(text)
                .font(font)
                .foregroundStyle(appearance.canvas)
                .multilineTextAlignment(.leading)
                .blur(radius: bloom * 0.4)
                .opacity(0.85)
            Text(text)
                .font(font)
                .foregroundStyle(appearance.ink.opacity(0.95))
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
    static func presentRun(score: Int, image: UIImage?) {
        var items: [Any] = []
        if let image, let data = image.pngData() {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("Snakespeare.png")
            do {
                try data.write(to: url, options: .atomic)
                items.append(url)
            } catch {
                items.append(image)
            }
        }
        items.append("\(score)\nart thee cunning enow to playeth snakespeare?")
        present(items: items)
    }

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
