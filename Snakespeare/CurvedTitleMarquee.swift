//
//  CurvedTitleMarquee.swift
//  Snakespeare
//

import SwiftUI
import UIKit

/// "snakespeare" marching left-to-right along a U-shaped path, looping forever.
struct CurvedTitleMarquee: View {
    var word: String = "snakespeare"
    var duration: TimeInterval = 9

    var body: some View {
        GeometryReader { geo in
            MarqueeDriven(word: word, size: geo.size, duration: duration)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct MarqueeDriven: View {
    let duration: TimeInterval
    let layout: MarqueeLayout

    init(word: String, size: CGSize, duration: TimeInterval) {
        self.duration = duration
        self.layout = MarqueeLayout(word: word, size: size)
    }

    var body: some View {
        TimelineView(.animation) { timeline in
            let cycle = max(layout.cycleLength, 1)
            let elapsed = timeline.date.timeIntervalSinceReferenceDate
            let phase = CGFloat(elapsed.truncatingRemainder(dividingBy: duration) / duration)
            let shift = phase * cycle

            ZStack {
                ForEach(layout.glyphs(shift: shift), id: \.id) { glyph in
                    Text(glyph.character)
                        .font(.system(size: layout.fontSize, weight: .bold, design: .default))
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
    let fontSize: CGFloat
    let cycleLength: CGFloat

    private let advances: [CGFloat]
    private let samples: [(point: CGPoint, angle: CGFloat, length: CGFloat)]
    private let pathLength: CGFloat

    init(word: String, size: CGSize) {
        self.word = word
        self.size = size
        let fontSize = max(min(size.width * 0.2, 86), 48)
        self.fontSize = fontSize
        let font = UIFont.systemFont(ofSize: fontSize, weight: .bold)

        var advances: [CGFloat] = []
        advances.reserveCapacity(word.count)
        for ch in word {
            let w = (String(ch) as NSString).size(withAttributes: [.font: font]).width
            advances.append(w)
        }
        self.advances = advances

        let wordWidth = advances.reduce(0, +)
        let gap = max(fontSize * 1.15, 48)
        self.cycleLength = wordWidth + gap

        let path = Self.makePath(in: size)
        let samples = Self.sample(path)
        self.samples = samples
        self.pathLength = samples.last?.length ?? 0
    }

    func glyphs(shift: CGFloat) -> [Glyph] {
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
                guard let pose = pose(at: distance) else { continue }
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

    private func pose(at distance: CGFloat) -> (point: CGPoint, angle: CGFloat)? {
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

    /// Deep U: left mid-height, trough near lower-center, rise to the right.
    private static func makePath(in size: CGSize) -> (start: CGPoint, c1: CGPoint, c2: CGPoint, end: CGPoint) {
        let inset = size.width * 0.04
        let yTop = size.height * 0.33
        let yBottom = size.height * 0.56
        return (
            CGPoint(x: inset, y: yTop),
            CGPoint(x: size.width * 0.28, y: yBottom),
            CGPoint(x: size.width * 0.72, y: yBottom),
            CGPoint(x: size.width - inset, y: yTop)
        )
    }

    private static func sample(
        _ path: (start: CGPoint, c1: CGPoint, c2: CGPoint, end: CGPoint)
    ) -> [(point: CGPoint, angle: CGFloat, length: CGFloat)] {
        let steps = 240
        var samples: [(point: CGPoint, angle: CGFloat, length: CGFloat)] = []
        samples.reserveCapacity(steps + 1)
        var length: CGFloat = 0
        var previous = path.start
        for i in 0...steps {
            let t = CGFloat(i) / CGFloat(steps)
            let point = cubic(path.start, path.c1, path.c2, path.end, t: t)
            let deriv = cubicDerivative(path.start, path.c1, path.c2, path.end, t: t)
            if i > 0 {
                length += hypot(point.x - previous.x, point.y - previous.y)
            }
            samples.append((point, atan2(deriv.y, deriv.x), length))
            previous = point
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