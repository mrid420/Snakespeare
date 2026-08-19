//
//  WordSnakeView.swift
//  Snakespeare
//

import SwiftUI
import UIKit

struct WordSnakeView: View {
    @State private var engine = WordSnakeEngine()
    @State private var music = GameMusicPlayer()
    @State private var visibleHint: String?
    @State private var hintTask: Task<Void, Never>?
    @Environment(\.scenePhase) private var scenePhase

    /// Generous graph-paper spacing so motion reads even on empty stretches of the map.
    private let gridSpacing: CGFloat = 52
    private let gridDotRadius: CGFloat = 1.15
    /// Wall-clock seconds a clue stays up. World and music crawl for the same window.
    private let hintHold: TimeInterval = 4
    /// Simulation rate while a hint is showing — about a fifth of cruise.
    private let hintWorldRate: CGFloat = 0.2
    /// AVAudioPlayer’s floor; pitch drops with it so the track kneels with the snake.
    private let hintMusicRate: Float = 0.5

    private var isPlaying: Bool {
        !engine.isDead && !engine.hasWon
    }

    var body: some View {
        ZStack {
            TimelineView(.animation) { timeline in
                Canvas { context, size in
                    engine.configure(size: size)
                    engine.advance(to: timeline.date.timeIntervalSinceReferenceDate)

                    var world = context
                    world.translateBy(x: -engine.cameraOrigin.x, y: -engine.cameraOrigin.y)
                    let arena = CGRect(
                        x: engine.worldCenter.x - engine.worldRadius,
                        y: engine.worldCenter.y - engine.worldRadius,
                        width: engine.worldRadius * 2,
                        height: engine.worldRadius * 2
                    )
                    var dots = world
                    dots.clip(to: Path(ellipseIn: arena))
                    drawGrid(in: dots, camera: engine.cameraOrigin, viewport: size)
                    drawWorldBounds(in: world, arena: arena)
                    drawFloaters(in: world, camera: engine.cameraOrigin, viewport: size)
                    draw(engine.glyphs, in: world)
                }
            }

            // UIKit joystick on top — reliable light-touch steering on real devices.
            TouchControlOverlay(
                isGameOver: engine.isDead || engine.hasWon,
                onSteer: { engine.desiredHeading = $0 },
                onBoost: { engine.tryBoost() },
                onRetry: {
                    endHint()
                    engine.reset()
                    music.play()
                },
                onPlayTouch: {
                    if visibleHint != nil { endHint() }
                }
            )
            .allowsHitTesting(true)

            VStack {
                HStack(spacing: 8) {
                    purgeButton
                    progressBoard
                        .allowsHitTesting(false)
                    hintButton
                }
                if let visibleHint {
                    Text(visibleHint)
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.9))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(.black.opacity(0.62))
                        )
                        .padding(.horizontal, 20)
                        .allowsHitTesting(false)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
                Spacer()
                    .allowsHitTesting(false)
            }
            .padding(.top, 54)
            .animation(.easeOut(duration: 0.2), value: visibleHint)

            if engine.isDead || engine.hasWon {
                Text(engine.epitaph ?? (engine.hasWon ? "solved · tap to play again" : "tap to retry"))
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.85))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .background(.black)
        .animation(.easeOut(duration: 0.2), value: engine.isDead)
        .animation(.easeOut(duration: 0.2), value: engine.hasWon)
        .ignoresSafeArea()
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .onAppear { music.play() }
        .onDisappear {
            endHint()
            music.stop()
        }
        .onChange(of: isPlaying) { _, playing in
            if playing {
                music.play()
            } else {
                endHint()
                music.pause()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, isPlaying {
                music.resume()
            } else {
                music.pause()
            }
        }
    }

    /// Wordle-style slots: a collected letter lights up the block it belongs to, wherever that is.
    private var progressBoard: some View {
        HStack(spacing: 5) {
            ForEach(Array(engine.word.enumerated()), id: \.offset) { index, character in
                let isFound = engine.revealedSlots.contains(index)
                Text(isFound ? String(character) : " ")
                    .font(.system(size: 15, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white.opacity(isFound ? 0.95 : 0.3))
                    .frame(width: 20, height: 26)
                    .background(
                        RoundedRectangle(cornerRadius: 5)
                            .stroke(.white.opacity(isFound ? 0.5 : 0.16), lineWidth: 1)
                    )
            }
        }
        .animation(.easeOut(duration: 0.18), value: engine.revealedSlots)
    }

    private var purgeButton: some View {
        Button(action: { engine.tryPurge() }) {
            Image("puke")
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
                .background(Color.white.opacity(0.001))
        }
        .buttonStyle(.plain)
        .disabled(!isPlaying || !engine.canPurge)
        .opacity(isPlaying && engine.canPurge ? 1 : 0.28)
        .accessibilityLabel("Purge")
    }

    private var hintButton: some View {
        Button(action: showHint) {
            Image(visibleHint == nil ? "hint off" : "hint on")
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
                // Opaque enough that SwiftUI owns the hit, instead of passing it to UIKit.
                .background(Color.white.opacity(0.001))
        }
        .buttonStyle(.plain)
        .disabled(!isPlaying)
        .opacity(isPlaying ? 1 : 0.28)
        .accessibilityLabel("Hint")
    }

    private func showHint() {
        guard isPlaying else { return }
        visibleHint = WordHints.shared.next(for: engine.word)
        engine.timeScale = hintWorldRate
        music.setPlaybackRate(hintMusicRate)
        hintTask?.cancel()
        hintTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(hintHold))
            guard !Task.isCancelled else { return }
            endHint()
        }
    }

    private func endHint() {
        hintTask?.cancel()
        hintTask = nil
        visibleHint = nil
        engine.timeScale = 1
        if isPlaying {
            music.setPlaybackRate(1)
        }
    }

    private func drawGrid(in context: GraphicsContext, camera: CGPoint, viewport: CGSize) {
        let cx = engine.worldCenter.x
        let cy = engine.worldCenter.y
        let maxR = engine.worldRadius
        let visible = CGRect(origin: camera, size: viewport).insetBy(dx: -gridSpacing, dy: -gridSpacing)
        let bounds = CGRect(
            x: cx - maxR,
            y: cy - maxR,
            width: maxR * 2,
            height: maxR * 2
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
                if hypot(x - cx, y - cy) <= maxR {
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

        context.fill(path, with: .color(Color(white: 0.32)))
    }

    private func drawWorldBounds(in context: GraphicsContext, arena: CGRect) {
        let rim = Path(ellipseIn: arena)

        var bloom = context
        bloom.addFilter(.blur(radius: 18))
        bloom.stroke(rim, with: .color(.white.opacity(0.22)), lineWidth: 22)

        var glow = context
        glow.addFilter(.blur(radius: 7))
        glow.stroke(rim, with: .color(.white.opacity(0.4)), lineWidth: 8)

        context.stroke(rim, with: .color(.white.opacity(0.18)), lineWidth: 5)
        context.stroke(rim, with: .color(.white.opacity(0.85)), lineWidth: 1.5)
    }

    private func drawFloaters(in context: GraphicsContext, camera: CGPoint, viewport: CGSize) {
        let visible = CGRect(origin: camera, size: viewport).insetBy(dx: -80, dy: -80)
        var resolved: [Int: GraphicsContext.ResolvedText] = [:]
        let fontName = engine.font.fontName

        for floater in engine.floaters {
            guard visible.contains(floater.position) else { continue }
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
                        .foregroundStyle(.white)
                )
                resolved[cacheKey] = text
            }

            var layer = context
            layer.opacity = Double(floater.opacity)
            layer.translateBy(x: floater.position.x, y: floater.position.y)
            layer.rotate(by: .radians(Double(floater.angle)))
            layer.draw(text, at: .zero, anchor: .center)
        }
    }

    private func draw(_ glyphs: [WordSnakeEngine.Glyph], in context: GraphicsContext) {
        let font = Font(engine.font)
        var resolved: [Character: GraphicsContext.ResolvedText] = [:]

        for glyph in glyphs where !glyph.character.isWhitespace {
            let text: GraphicsContext.ResolvedText
            if let cached = resolved[glyph.character] {
                text = cached
            } else {
                text = context.resolve(
                    Text(String(glyph.character)).font(font).foregroundStyle(.white)
                )
                resolved[glyph.character] = text
            }

            var layer = context
            layer.opacity = Double(glyph.opacity)
            layer.translateBy(x: glyph.position.x, y: glyph.position.y)
            layer.rotate(by: .radians(Double(glyph.angle)))
            layer.scaleBy(x: glyph.scale, y: glyph.scale)
            layer.draw(text, at: .zero, anchor: .center)
        }
    }
}

#Preview {
    WordSnakeView()
}
