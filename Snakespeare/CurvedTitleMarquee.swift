//
//  CurvedTitleMarquee.swift
//  Snakespeare
//

import SwiftUI
import UIKit

/// Launch title: a continuous "snakespeare" ribbon cruising right to left along the path.
struct CurvedTitleMarquee: View {
    var word: String = "snakespeare"
    /// Matches in-game cruise; easy to retune.
    var speed: CGFloat = 120

    var body: some View {
        GeometryReader { geo in
            AnimatedCurvedTitle(word: word, size: geo.size, speed: speed)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct AnimatedCurvedTitle: View {
    let speed: CGFloat
    let layout: MarqueeLayout

    init(word: String, size: CGSize, speed: CGFloat) {
        self.speed = speed
        self.layout = MarqueeLayout(word: word, size: size)
    }

    var body: some View {
        TimelineView(.animation) { timeline in
            let cycle = max(layout.cycleLength, 1)
            let elapsed = timeline.date.timeIntervalSinceReferenceDate
            let shift = CGFloat(elapsed) * speed
            let wrapped = shift.truncatingRemainder(dividingBy: cycle)

            ZStack {
                ForEach(layout.glyphs(shift: wrapped, time: elapsed), id: \.id) { glyph in
                    Text(glyph.character)
                        .font(Font(layout.font))
                        .foregroundStyle(.white)
                        .rotationEffect(.radians(glyph.angle))
                        .position(glyph.point)
                }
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
    /// How far the ribbon can drift off the drawn baseline, in points.
    private let waveAmplitude: CGFloat = 14
    /// Seconds for one full undulation.
    private let wavePeriod: CGFloat = 5.5

    init(word: String, size: CGSize) {
        self.word = word
        self.size = size
        let fontSize = max(min(size.width * 0.31, 140), 72)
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

        let samples = Self.sample(Self.makePath(in: size))
        self.samples = samples
        self.pathLength = samples.last?.length ?? 0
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
        let u = distance / pathLength
        let envelope = sin(.pi * u)
        let phase = CGFloat(time) * (2 * .pi / wavePeriod)
        let wave =
            sin(u * 2 * .pi * 1.15 - phase) * 0.7
            + sin(u * 2 * .pi * 0.55 + phase * 0.65) * 0.3
        let offset = wave * waveAmplitude * envelope
        let spatial = (2 * .pi * 1.15 / pathLength) * cos(u * 2 * .pi * 1.15 - phase) * 0.7
            + (2 * .pi * 0.55 / pathLength) * cos(u * 2 * .pi * 0.55 + phase * 0.65) * 0.3
        let slope = spatial * waveAmplitude * envelope
            + wave * waveAmplitude * cos(.pi * u) * (.pi / pathLength)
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
        return (point, a.angle + (b.angle - a.angle) * t)
    }

    /// SVG curve shape, pinned to the original off-screen start and end.
    /// M 0.14 14.19 C 89.47 -12.15, 307.14 -18.51, 463.14 166.69
    /// C 658.14 398.19, 563.14 592.69, 831.64 740.19
    /// C 1046.44 858.19, 1275.47 821.02, 1363.14 787.69
    private static func makePath(in size: CGSize) -> [(start: CGPoint, c1: CGPoint, c2: CGPoint, end: CGPoint)] {
        let svgStart = CGPoint(x: 0.141602, y: 14.1874)
        let svgEnd = CGPoint(x: 1363.14, y: 787.688)
        let start = CGPoint(x: -size.width * 0.30, y: size.height * 0.29)
        let end = CGPoint(x: size.width * 1.18, y: size.height * 0.63)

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
        .background(Color.black)
}