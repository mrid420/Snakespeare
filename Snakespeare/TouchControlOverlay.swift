//
//  TouchControlOverlay.swift
//  Snakespeare
//
//  UIKit touch capture — far more reliable than SwiftUI DragGesture for light
//  finger pressure on device. Implements a slither.io-style virtual joystick:
//  touch-down sets the stick base; drag direction is the steer heading.
//

import SwiftUI
import UIKit

struct TouchControlOverlay: UIViewRepresentable {
    /// Crashed or solved — either way the next tap starts a fresh run.
    var isGameOver: Bool
    /// Frozen overlay — swallows steering; resume is handled by the pause menu.
    var isPaused: Bool
    var onSteer: (CGFloat) -> Void
    var onBrake: () -> Void
    /// Any play-area touch: tap or drag. Used to drop a live hint and leave slow-mo.
    var onPlayTouch: () -> Void
    /// First move past the joystick dead zone. Tutorial uses this to drop the drag prompt.
    var onDragBegan: () -> Void = {}

    func makeUIView(context: Context) -> TouchControlView {
        let view = TouchControlView()
        view.onSteer = onSteer
        view.onBrake = onBrake
        view.onPlayTouch = onPlayTouch
        view.onDragBegan = onDragBegan
        view.isGameOver = isGameOver
        view.isPaused = isPaused
        return view
    }

    func updateUIView(_ uiView: TouchControlView, context: Context) {
        uiView.onSteer = onSteer
        uiView.onBrake = onBrake
        uiView.onPlayTouch = onPlayTouch
        uiView.onDragBegan = onDragBegan
        uiView.isGameOver = isGameOver
        uiView.isPaused = isPaused
    }
}

final class TouchControlView: UIView {
    var onSteer: ((CGFloat) -> Void)?
    var onBrake: (() -> Void)?
    var onPlayTouch: (() -> Void)?
    var onDragBegan: (() -> Void)?
    var isGameOver = false
    var isPaused = false

    /// Finger must move at least this far from touch-down before steering engages.
    private let deadZone: CGFloat = 0
    private let doubleTapWindow: TimeInterval = 0.28
    /// Top strip for word slots + corner controls. Hits here are left for SwiftUI.
    private let hudPassthroughHeight: CGFloat = 110
    /// Bottom band for pause / score / purge.
    private let bottomPassthroughHeight: CGFloat = 110
    /// Left/right columns for the four pinned corner buttons.
    private let cornerPassthroughWidth: CGFloat = 96
    private var joystickOrigin: CGPoint?
    private var didDrag = false
    private var lastTapTime: TimeInterval = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = false
        isExclusiveTouch = true
        backgroundColor = .clear
        isUserInteractionEnabled = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// The full-screen joystick otherwise swallows HUD taps on device.
    /// Game-over stays full-screen so a tap anywhere still retries.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if !isGameOver {
            let inCornerColumn = point.x < cornerPassthroughWidth
                || point.x > bounds.width - cornerPassthroughWidth
            if point.y < hudPassthroughHeight {
                return nil
            }
            if point.y > bounds.height - bottomPassthroughHeight {
                let scoreHalf: CGFloat = 88
                let inScore = abs(point.x - bounds.midX) < scoreHalf
                if inCornerColumn || inScore {
                    return nil
                }
            }
        }
        return super.hitTest(point, with: event)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }

        if isGameOver || isPaused {
            joystickOrigin = nil
            return
        }

        onPlayTouch?()

        let point = touch.location(in: self)
        // Second tap-down of a quick pair fires the brake; holding that touch still steers.
        if touch.timestamp - lastTapTime <= doubleTapWindow {
            onBrake?()
            lastTapTime = 0
        }
        joystickOrigin = point
        didDrag = false
        // Tap-and-hold with no movement does not steer (joystick at rest).
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard !isGameOver, !isPaused, let origin = joystickOrigin, let touch = touches.first else { return }
        // Coalesced samples keep steering fluid on ProMotion / high touch rates.
        let samples = event?.coalescedTouches(for: touch) ?? [touch]
        if let latest = samples.last {
            let point = latest.location(in: self)
            if hypot(point.x - origin.x, point.y - origin.y) >= deadZone {
                if !didDrag {
                    didDrag = true
                    onDragBegan?()
                }
            }
            reportSteer(from: origin, to: point)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        finish(touches)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        finish(touches)
    }

    private func finish(_ touches: Set<UITouch>) {
        defer { joystickOrigin = nil }
        guard !isGameOver, !isPaused, let origin = joystickOrigin, let touch = touches.first else { return }
        let point = touch.location(in: self)
        if didDrag || hypot(point.x - origin.x, point.y - origin.y) >= deadZone {
            lastTapTime = 0
            if !didDrag {
                onDragBegan?()
            }
            // Final sample so a light, brief flick still latches a heading.
            reportSteer(from: origin, to: point)
        } else {
            lastTapTime = touch.timestamp
        }
    }

    private func reportSteer(from origin: CGPoint, to point: CGPoint) {
        let dx = point.x - origin.x
        let dy = point.y - origin.y
        guard hypot(dx, dy) >= deadZone else { return }
        onSteer?(atan2(dy, dx))
    }
}
