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
    /// Frozen overlay — swallows steering so a resume tap cannot flick the snake.
    var isPaused: Bool
    var onSteer: (CGFloat) -> Void
    var onBoost: () -> Void
    var onRetry: () -> Void
    /// Any play-area touch: tap or drag. Used to drop a live hint and leave slow-mo.
    var onPlayTouch: () -> Void
    var onResume: () -> Void

    func makeUIView(context: Context) -> TouchControlView {
        let view = TouchControlView()
        view.onSteer = onSteer
        view.onBoost = onBoost
        view.onRetry = onRetry
        view.onPlayTouch = onPlayTouch
        view.onResume = onResume
        view.isGameOver = isGameOver
        view.isPaused = isPaused
        return view
    }

    func updateUIView(_ uiView: TouchControlView, context: Context) {
        uiView.onSteer = onSteer
        uiView.onBoost = onBoost
        uiView.onRetry = onRetry
        uiView.onPlayTouch = onPlayTouch
        uiView.onResume = onResume
        uiView.isGameOver = isGameOver
        uiView.isPaused = isPaused
    }
}

final class TouchControlView: UIView {
    var onSteer: ((CGFloat) -> Void)?
    var onBoost: (() -> Void)?
    var onRetry: (() -> Void)?
    var onPlayTouch: (() -> Void)?
    var onResume: (() -> Void)?
    var isGameOver = false
    var isPaused = false

    /// Finger must move at least this far from touch-down before steering engages.
    private let deadZone: CGFloat = 2
    private let doubleTapWindow: TimeInterval = 0.28
    /// Top strip for the HUD (purge, word, hint) and the pause control above it. Hits here are left for SwiftUI.
    private let hudPassthroughHeight: CGFloat = 110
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
        if !isGameOver, point.y < hudPassthroughHeight {
            return nil
        }
        return super.hitTest(point, with: event)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }

        if isGameOver {
            onRetry?()
            joystickOrigin = nil
            return
        }

        if isPaused {
            onResume?()
            joystickOrigin = nil
            return
        }

        onPlayTouch?()

        let point = touch.location(in: self)
        // Second tap-down of a quick pair fires the boost; holding that touch still steers.
        if touch.timestamp - lastTapTime <= doubleTapWindow {
            onBoost?()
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
                didDrag = true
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
