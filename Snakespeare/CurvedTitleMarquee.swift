//
//  CurvedTitleMarquee.swift
//  Snakespeare
//

import SwiftUI
import UIKit

/// Launch title: a continuous "snakespeare" ribbon cruising right to left along the path.
struct CurvedTitleMarquee: View {
    var word: String = "snakespeare"
    /// Title ribbon only — independent of the in-game speed slider.
    var speed: CGFloat = Self.titleRibbonSpeed
    var layers: [MarqueeLayer]
    /// Freeze the ribbon without advancing wall-clock motion.
    var isPaused: Bool = false

    static let titleRibbonSpeed: CGFloat = 120

    init(
        word: String = "snakespeare",
        speed: CGFloat = Self.titleRibbonSpeed,
        verticalOffset: CGFloat = 0,
        fontSize: CGFloat? = nil,
        isPaused: Bool = false
    ) {
        self.word = word
        self.speed = speed
        self.layers = [MarqueeLayer(verticalOffset: verticalOffset, fontSize: fontSize)]
        self.isPaused = isPaused
    }

    init(
        word: String = "snakespeare",
        speed: CGFloat = Self.titleRibbonSpeed,
        layers: [MarqueeLayer],
        isPaused: Bool = false
    ) {
        self.word = word
        self.speed = speed
        self.layers = layers
        self.isPaused = isPaused
    }

    var body: some View {
        GeometryReader { geo in
            AnimatedCurvedTitle(
                word: word,
                size: geo.size,
                speed: speed,
                layers: layers,
                isPaused: isPaused
            )
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct MarqueeLayer {
    var verticalOffset: CGFloat = 0
    var fontSize: CGFloat? = nil
}

private struct AnimatedCurvedTitle: View {
    let speed: CGFloat
    let layouts: [MarqueeLayout]
    let isPaused: Bool
    /// Wall-clock seconds skipped while paused, so resume continues from the freeze frame.
    @Environment(AppAppearance.self) private var appearance
    @State private var pauseOffset: TimeInterval = 0
    @State private var pauseBegan: TimeInterval?

    init(word: String, size: CGSize, speed: CGFloat, layers: [MarqueeLayer], isPaused: Bool) {
        self.speed = speed
        self.isPaused = isPaused
        self.layouts = layers.map { layer in
            MarqueeLayout(
                word: word,
                size: size,
                verticalOffset: layer.verticalOffset,
                fontSize: layer.fontSize
            )
        }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: isPaused)) { timeline in
            let wall = timeline.date.timeIntervalSinceReferenceDate
            let elapsed: TimeInterval = {
                if let began = pauseBegan {
                    return began - pauseOffset
                }
                return wall - pauseOffset
            }()
            let shift = CGFloat(elapsed) * speed
            Canvas { context, _ in
                for layout in layouts {
                    let wrapped = shift.truncatingRemainder(dividingBy: max(layout.cycleLength, 1))
                    for glyph in layout.glyphs(shift: wrapped, time: elapsed) {
                        let resolved = context.resolve(
                            Text(glyph.character)
                                .font(Font(layout.font))
                                .foregroundColor(appearance.ink)
                        )
                        context.drawLayer { layer in
                            layer.translateBy(x: glyph.point.x, y: glyph.point.y)
                            layer.rotate(by: .radians(glyph.angle))
                            layer.draw(resolved, at: .zero, anchor: .center)
                        }
                    }
                }
            }
        }
        .onChange(of: isPaused, initial: false) { _, paused in
            let now = Date.timeIntervalSinceReferenceDate
            if paused {
                if pauseBegan == nil {
                    pauseBegan = now
                }
            } else if let began = pauseBegan {
                pauseOffset += now - began
                pauseBegan = nil
            }
        }
        .onAppear {
            if isPaused, pauseBegan == nil {
                pauseBegan = Date.timeIntervalSinceReferenceDate
            }
        }
    }
}

private struct MarqueeLayout {
    struct Glyph {
        let id: String
        let character: String
        let point: CGPoint
        let angle: CGFloat
    }

    let word: String
    let size: CGSize
    let font: UIFont
    let fontSize: CGFloat
    let cycleLength: CGFloat

    private let advances: [CGFloat]
    private let samples: [(point: CGPoint, angle: CGFloat, length: CGFloat)]
    private let pathLength: CGFloat
    /// Arc-length of the original offset curve inside the extended path (wave uses this range).
    private let waveStart: CGFloat
    private let waveEnd: CGFloat
    /// How far the ribbon can drift off the drawn baseline, in points.
    private let waveAmplitude: CGFloat = 14
    /// Seconds for one full undulation.
    private let wavePeriod: CGFloat = 5.5

    init(word: String, size: CGSize, verticalOffset: CGFloat = 0, fontSize: CGFloat? = nil) {
        self.word = word
        self.size = size
        let autoSize = Self.defaultFontSize(in: size)
        let fontSize = fontSize ?? autoSize
        self.fontSize = fontSize
        let font = UIFont(name: "Helvetica-Bold", size: fontSize) ?? .boldSystemFont(ofSize: fontSize)
        self.font = font

        var advances: [CGFloat] = []
        advances.reserveCapacity(word.count)
        for ch in word {
            let w = (String(ch) as NSString).size(withAttributes: [.font: font]).width
            advances.append(w)
        }
        self.advances = advances

        let wordWidth = advances.reduce(0, +)
        self.cycleLength = wordWidth

        let base = Self.sample(Self.makePath(in: size))
        let offsetSamples = Self.offset(base, by: verticalOffset)
        let lead = max(size.width, abs(verticalOffset) + fontSize * 1.6)
        let samples = Self.extendEnds(offsetSamples, by: lead)
        self.samples = samples
        self.pathLength = samples.last?.length ?? 0
        let originalLength = offsetSamples.last?.length ?? 0
        self.waveStart = lead
        self.waveEnd = lead + originalLength
    }

    static func defaultFontSize(in size: CGSize) -> CGFloat {
        max(min(size.width * 0.31, 140), 72)
    }

    func glyphs(shift: CGFloat, time: TimeInterval) -> [Glyph] {
        guard pathLength > 1, cycleLength > 1 else { return [] }

        let copyCount = Int(ceil((pathLength + cycleLength) / cycleLength)) + 2
        var result: [Glyph] = []
        result.reserveCapacity(copyCount * word.count)

        for copy in -1..<copyCount {
            var cursor: CGFloat = 0
            for (index, ch) in word.enumerated() {
                let advance = advances[index]
                let distance = CGFloat(copy) * cycleLength + cursor + advance / 2 - shift
                cursor += advance
                guard distance >= 0, distance <= pathLength else { continue }
                guard let pose = pose(at: distance, time: time) else { continue }
                let pad = fontSize
                guard pose.point.x >= -pad, pose.point.x <= size.width + pad,
                      pose.point.y >= -pad, pose.point.y <= size.height + pad
                else { continue }
                result.append(
                    Glyph(
                        id: "\(copy)-\(index)",
                        character: String(ch),
                        point: pose.point,
                        angle: pose.angle
                    )
                )
            }
        }
        return result
    }

    private func pose(at distance: CGFloat, time: TimeInterval) -> (point: CGPoint, angle: CGFloat)? {
        guard let base = basePose(at: distance) else { return nil }
        let inner = max(waveEnd - waveStart, 1)
        let u = min(max((distance - waveStart) / inner, 0), 1)
        let envelope = sin(.pi * u)
        let phase = CGFloat(time) * (2 * .pi / wavePeriod)
        let wave =
            sin(u * 2 * .pi * 1.15 - phase) * 0.7
            + sin(u * 2 * .pi * 0.55 + phase * 0.65) * 0.3
        let offset = wave * waveAmplitude * envelope
        let spatial = (2 * .pi * 1.15 / inner) * cos(u * 2 * .pi * 1.15 - phase) * 0.7
            + (2 * .pi * 0.55 / inner) * cos(u * 2 * .pi * 0.55 + phase * 0.65) * 0.3
        let slope = spatial * waveAmplitude * envelope
            + wave * waveAmplitude * cos(.pi * u) * (.pi / inner)
        let nx = -sin(base.angle)
        let ny = cos(base.angle)
        let point = CGPoint(x: base.point.x + nx * offset, y: base.point.y + ny * offset)
        return (point, base.angle + atan(slope))
    }

    private func basePose(at distance: CGFloat) -> (point: CGPoint, angle: CGFloat)? {
        guard let last = samples.last else { return nil }
        if distance <= 0 { return (samples[0].point, samples[0].angle) }
        if distance >= last.length { return (last.point, last.angle) }

        var lo = 0
        var hi = samples.count - 1
        while lo + 1 < hi {
            let mid = (lo + hi) / 2
            if samples[mid].length < distance {
                lo = mid
            } else {
                hi = mid
            }
        }
        let a = samples[lo]
        let b = samples[hi]
        let span = b.length - a.length
        let t = span > 0 ? (distance - a.length) / span : 0
        let point = CGPoint(
            x: a.point.x + (b.point.x - a.point.x) * t,
            y: a.point.y + (b.point.y - a.point.y) * t
        )
        return (point, Self.lerpAngle(a.angle, b.angle, t: t))
    }

    /// SVG curve shape, pinned to the original off-screen start and end.
    /// M 0.14 14.19 C 89.47 -12.15, 307.14 -18.51, 463.14 166.69
    /// C 658.14 398.19, 563.14 592.69, 831.64 740.19
    /// C 1046.44 858.19, 1275.47 821.02, 1363.14 787.69
    private static func makePath(in size: CGSize) -> [(start: CGPoint, c1: CGPoint, c2: CGPoint, end: CGPoint)] {
        let svgStart = CGPoint(x: 0.141602, y: 14.1874)
        let svgEnd = CGPoint(x: 1363.14, y: 787.688)
        let dx = size.width * 0.21
        let dy = size.height * 0.21
        let start = CGPoint(x: -size.width * 0.55 + dx, y: size.height * 0.29 + dy)
        let end = CGPoint(x: size.width * 1.43 + dx, y: size.height * 0.63 + dy)

        let svgDX = svgEnd.x - svgStart.x
        let svgDY = svgEnd.y - svgStart.y
        let dstDX = end.x - start.x
        let dstDY = end.y - start.y
        let svgLen = hypot(svgDX, svgDY)
        let scale = svgLen > 0 ? hypot(dstDX, dstDY) / svgLen : 1
        let rotation = atan2(dstDY, dstDX) - atan2(svgDY, svgDX)
        let cosR = cos(rotation)
        let sinR = sin(rotation)

        func mapped(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            let dx = x - svgStart.x
            let dy = y - svgStart.y
            return CGPoint(
                x: start.x + (dx * cosR - dy * sinR) * scale,
                y: start.y + (dx * sinR + dy * cosR) * scale
            )
        }

        let p1 = mapped(463.142, 166.687)
        let p2 = mapped(831.642, 740.188)
        return [
            (start, mapped(89.4749, -12.1459), mapped(307.142, -18.5126), p1),
            (p1, mapped(658.142, 398.187), mapped(563.142, 592.688), p2),
            (p2, mapped(1046.44, 858.188), mapped(1275.47, 821.021), end),
        ]
    }

    private static func sample(
        _ segments: [(start: CGPoint, c1: CGPoint, c2: CGPoint, end: CGPoint)]
    ) -> [(point: CGPoint, angle: CGFloat, length: CGFloat)] {
        let stepsPerSegment = 80
        var samples: [(point: CGPoint, angle: CGFloat, length: CGFloat)] = []
        samples.reserveCapacity(segments.count * stepsPerSegment + 1)
        var length: CGFloat = 0
        var previous: CGPoint?
        for segment in segments {
            for i in 0...stepsPerSegment {
                if i == 0, previous != nil { continue }
                let t = CGFloat(i) / CGFloat(stepsPerSegment)
                let point = cubic(segment.start, segment.c1, segment.c2, segment.end, t: t)
                let deriv = cubicDerivative(segment.start, segment.c1, segment.c2, segment.end, t: t)
                if let previous {
                    length += hypot(point.x - previous.x, point.y - previous.y)
                }
                samples.append((point, atan2(deriv.y, deriv.x), length))
                previous = point
            }
        }
        return samples
    }

    /// Moves the polyline along its left-hand normal, keeping the *original* curve's tangent
    /// angle for letter orientation. Recomputing tangents from the shifted points fails at
    /// cusps (where the offset exceeds the local radius of curvature and the polyline folds
    /// back on itself). Using the source angle means letters always face the right way.
    private static func offset(
        _ samples: [(point: CGPoint, angle: CGFloat, length: CGFloat)],
        by distance: CGFloat
    ) -> [(point: CGPoint, angle: CGFloat, length: CGFloat)] {
        guard abs(distance) > 0.5, samples.count >= 2 else { return samples }

        var result: [(point: CGPoint, angle: CGFloat, length: CGFloat)] = []
        result.reserveCapacity(samples.count)
        var length: CGFloat = 0
        var prevPoint: CGPoint?
        for sample in samples {
            let nx = -sin(sample.angle)
            let ny = cos(sample.angle)
            let point = CGPoint(
                x: sample.point.x + nx * distance,
                y: sample.point.y + ny * distance
            )
            if let prev = prevPoint {
                let step = hypot(point.x - prev.x, point.y - prev.y)
                let progress = (point.x - prev.x) * cos(sample.angle)
                    + (point.y - prev.y) * sin(sample.angle)
                if progress <= 0 || step < 0.35 { continue }
                length += step
            }
            prevPoint = point
            result.append((point, sample.angle, length))
        }
        return result.count >= 2 ? result : samples
    }

    /// Straight runways off both ends so letters are born and die off-screen,
    /// even after a large parallel offset has pulled the curve inward.
    private static func extendEnds(
        _ samples: [(point: CGPoint, angle: CGFloat, length: CGFloat)],
        by distance: CGFloat
    ) -> [(point: CGPoint, angle: CGFloat, length: CGFloat)] {
        guard distance > 1, let first = samples.first, let last = samples.last else { return samples }

        let steps = 8
        var result: [(point: CGPoint, angle: CGFloat, length: CGFloat)] = []
        result.reserveCapacity(samples.count + steps * 2)

        var length: CGFloat = 0
        for i in 0..<steps {
            let t = CGFloat(steps - i) / CGFloat(steps)
            let point = CGPoint(
                x: first.point.x - cos(first.angle) * distance * t,
                y: first.point.y - sin(first.angle) * distance * t
            )
            result.append((point, first.angle, length))
            if i + 1 < steps {
                length += distance / CGFloat(steps)
            }
        }
        length += distance / CGFloat(steps)

        for sample in samples {
            result.append((sample.point, sample.angle, sample.length + length))
        }

        let base = length + last.length
        for i in 1...steps {
            let t = CGFloat(i) / CGFloat(steps)
            let point = CGPoint(
                x: last.point.x + cos(last.angle) * distance * t,
                y: last.point.y + sin(last.angle) * distance * t
            )
            result.append((point, last.angle, base + distance * t))
        }
        return result
    }

    private static func lerpAngle(_ a: CGFloat, _ b: CGFloat, t: CGFloat) -> CGFloat {
        var delta = b - a
        while delta > .pi { delta -= 2 * .pi }
        while delta < -.pi { delta += 2 * .pi }
        return a + delta * t
    }

    private static func cubic(_ p0: CGPoint, _ c1: CGPoint, _ c2: CGPoint, _ p1: CGPoint, t: CGFloat) -> CGPoint {
        let u = 1 - t
        let uu = u * u
        let tt = t * t
        return CGPoint(
            x: uu * u * p0.x + 3 * uu * t * c1.x + 3 * u * tt * c2.x + tt * t * p1.x,
            y: uu * u * p0.y + 3 * uu * t * c1.y + 3 * u * tt * c2.y + tt * t * p1.y
        )
    }

    private static func cubicDerivative(_ p0: CGPoint, _ c1: CGPoint, _ c2: CGPoint, _ p1: CGPoint, t: CGFloat) -> CGPoint {
        let u = 1 - t
        return CGPoint(
            x: 3 * u * u * (c1.x - p0.x) + 6 * u * t * (c2.x - c1.x) + 3 * t * t * (p1.x - c2.x),
            y: 3 * u * u * (c1.y - p0.y) + 6 * u * t * (c2.y - c1.y) + 3 * t * t * (p1.y - c2.y)
        )
    }
}

#Preview {
    CurvedTitleMarquee()
        .background(Color.canvasBlack)
        .environment(AppAppearance())
}