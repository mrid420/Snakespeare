//
//  RunOverlays.swift
//  Snakespeare
//

import SwiftUI
import UIKit

/// Temporary pin of the loss menu for visual tweaking. Set to `false` when asked to stop.
enum OverlayDebug {
    static let pinLossMenu = false
}

/// Shared chrome for in-run modal menus (pause, game over).
private struct RunOverlayCard<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        ZStack {
            Color.black.opacity(0.62)
                .ignoresSafeArea()
                .contentShape(Rectangle())

            VStack(spacing: 20) {
                Text(title)
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.95))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                content
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 32)
            .frame(maxWidth: 320)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(.black.opacity(0.88))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(.white.opacity(0.22), lineWidth: 1)
                    )
            )
            .padding(.horizontal, 32)
        }
        .transition(.opacity)
    }
}

private struct RunOverlayButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 18, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.9))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(.white.opacity(0.45), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }
}

struct PauseMenuOverlay: View {
    var onResume: () -> Void
    var onHome: () -> Void
    var onSettings: () -> Void
    var onExit: () -> Void

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Color.clear
                .ignoresSafeArea()
                .allowsHitTesting(false)

            VStack(alignment: .leading, spacing: 5) {
                pauseItem("resume", action: onResume)
                pauseItem("settings", action: onSettings)
                pauseItem("home", action: onHome)
                pauseItem("exit", action: onExit)
            }
            .background {
                GeometryReader { geo in
                    let leftGap = geo.frame(in: .global).minX
                    Rectangle()
                        .fill(Color.black)
                        .padding(.trailing, -36)
                        .padding(.vertical, -12)
                        .padding(.leading, -leftGap)
                }
            }
            .padding(.leading, 24)
            .padding(.bottom, 40 + PauseMenuOverlay.windowBottomSafeArea)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Paused")
    }

    private func pauseItem(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.system(size: 34, weight: .regular))
            .foregroundStyle(.white)
            .buttonStyle(.plain)
            .accessibilityLabel(title)
    }

    /// Start-screen menu lives in the safe area; the run view ignores it, so add the
    /// home-indicator inset back to keep both columns at the same height.
    static var windowBottomSafeArea: CGFloat {
        keyWindow?.safeAreaInsets.bottom ?? 0
    }

    private static var keyWindow: UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive }?.windows.first { $0.isKeyWindow }
            ?? scenes.flatMap(\.windows).first { $0.isKeyWindow }
            ?? scenes.flatMap(\.windows).first
    }
}

struct GameOverOverlay: View {
    var epitaph: String?
    var didWin: Bool
    var winTitle: String = "Solved"
    var score: Int
    var continueTitle: String? = nil
    var onContinue: (() -> Void)? = nil
    var onPlayAgain: () -> Void
    var onHome: () -> Void
    var onSettings: () -> Void
    var onShare: () -> Void

    /// Tweak these for the run score.
    private let scoreFontSize: CGFloat = 120
    private let scoreFontWeight: Font.Weight = .light
    /// Extra space between digits. 0 is default; try 2…8 to open the gap.
    private let scoreTracking: CGFloat = 0

    private var title: String {
        didWin ? winTitle : "Game Over"
    }

    var body: some View {
        Group {
            if didWin {
                winCard
            } else {
                lossMenu
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(epitaph ?? title), score \(score)")
    }

    private var winCard: some View {
        RunOverlayCard(title: epitaph ?? winTitle) {
            VStack(spacing: 16) {
                scoreText()
                VStack(spacing: 12) {
                    Button(action: onShare) {
                        overlayButtonLabel("Share")
                    }
                    .buttonStyle(.plain)
                    RunOverlayButton(title: "Play Again", action: onPlayAgain)
                    RunOverlayButton(title: "Home", action: onHome)
                    RunOverlayButton(title: "Settings", action: onSettings)
                }
            }
        }
    }

    /// Same bottom-left column as the start screen: lowercase, no boxes.
    private var lossMenu: some View {
        ZStack {
            Color.black.opacity(0.62)
                .ignoresSafeArea()
                .contentShape(Rectangle())

            VStack(alignment: .leading, spacing: 10) {
                GameOverScoreCopy(score: score, epitaph: epitaph ?? title, typesEpitaph: true)
            }
            .padding(.leading, 24)
            .padding(.trailing, 32)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .offset(y: -40)
            .allowsHitTesting(false)

            VStack {
                Spacer()
                HStack {
                    VStack(alignment: .leading, spacing: 5) {
                        if let continueTitle, let onContinue {
                            lossItem(continueTitle, action: onContinue)
                        }
                        shareItem
                        lossItem("play again", action: onPlayAgain)
                        lossItem("home", action: onHome)
                        lossItem("settings", action: onSettings)
                    }
                    Spacer()
                }
                .padding(.leading, 24)
                .padding(.bottom, 40 + PauseMenuOverlay.windowBottomSafeArea)
            }
        }
        .transition(.opacity)
    }

    private func scoreText(alignment: TextAlignment = .center) -> some View {
        Text("\(score)")
            .font(.custom("HelveticaNeue", size: scoreFontSize).weight(scoreFontWeight))
            .tracking(scoreTracking)
            .foregroundStyle(.white.opacity(0.95))
            .multilineTextAlignment(alignment)
            .frame(maxWidth: alignment == .leading ? nil : .infinity, alignment: alignment == .leading ? .leading : .center)
            .accessibilityLabel("Score \(score)")
    }

    private var shareItem: some View {
        Button("share", action: onShare)
            .font(.system(size: 34, weight: .regular))
            .foregroundStyle(.white)
            .buttonStyle(.plain)
            .accessibilityLabel("share")
    }

    private func overlayButtonLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 18, weight: .semibold, design: .rounded))
            .foregroundStyle(.white.opacity(0.9))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(.white.opacity(0.45), lineWidth: 1)
            )
    }

    private func lossItem(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.system(size: 34, weight: .regular))
            .foregroundStyle(.white)
            .buttonStyle(.plain)
            .accessibilityLabel(title)
    }
}

enum TutorialHUDButton: Int, CaseIterable, Hashable {
    case pause
    case hint
    case purge
    case boost

    var label: String {
        switch self {
        case .pause: "pause"
        case .hint: "hint"
        case .purge: "purge"
        case .boost: "boost"
        }
    }
}

struct TutorialTitleCard: View {
    var showWelcome: Bool
    var showRiddle: Bool
    var riddle: String

    @State private var welcomeOpacity: CGFloat = 0

    var body: some View {
        ZStack {
            Color.canvasBlack
                .ignoresSafeArea()
            VStack(spacing: 18) {
                if showWelcome {
                    Text("Welcome, Wordsmith.")
                        .font(.system(size: 26, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.95))
                        .multilineTextAlignment(.center)
                        .opacity(welcomeOpacity)
                }
                if showRiddle {
                    Text(riddle)
                        .font(.system(size: 16, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.82))
                        .multilineTextAlignment(.center)
                        .lineLimit(riddle.contains("\n") ? 2 : 1)
                        .minimumScaleFactor(0.72)
                        .padding(.horizontal, 24)
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.5), value: showRiddle)
        }
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.5)) {
                welcomeOpacity = 1
            }
        }
    }
}

struct TutorialCenterPrompt: View {
    var text: String
    @State private var opacity: CGFloat = 0

    var body: some View {
        Text(text)
            .font(.system(size: 18, weight: .medium, design: .rounded))
            .foregroundStyle(.white.opacity(0.95))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 22)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(.black.opacity(0.55))
            )
            .opacity(opacity)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .allowsHitTesting(false)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.4)) {
                    opacity = 1
                }
            }
    }
}

/// Sequential pulse + name beside each corner HUD control.
struct TutorialButtonCalloutOverlay: View {
    var buttons: [TutorialHUDButton]
    var cornerInset: CGFloat
    var cornerTop: CGFloat
    var cornerBottom: CGFloat
    var cornerHitSize: CGFloat

    var body: some View {
        GeometryReader { geo in
            ZStack {
                ForEach(buttons, id: \.self) { button in
                    TutorialButtonCallout(
                        button: button,
                        size: geo.size,
                        cornerInset: cornerInset,
                        cornerTop: cornerTop,
                        cornerBottom: cornerBottom,
                        cornerHitSize: cornerHitSize
                    )
                    .id(button)
                    .transition(.opacity)
                }
            }
        }
        .allowsHitTesting(false)
    }
}

private struct TutorialButtonCallout: View {
    var button: TutorialHUDButton
    var size: CGSize
    var cornerInset: CGFloat
    var cornerTop: CGFloat
    var cornerBottom: CGFloat
    var cornerHitSize: CGFloat

    @State private var appeared = false
    @State private var pulsing = false

    var body: some View {
        let center = center(in: size)
        ZStack {
            Circle()
                .stroke(.white.opacity(0.9), lineWidth: 1.5)
                .frame(width: cornerHitSize + 4, height: cornerHitSize + 4)
                .scaleEffect((appeared ? 1 : 0.45) * (pulsing ? 1.06 : 1))
                .position(center)

            Text(button.label)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(.black.opacity(0.7))
                )
                .opacity(appeared ? 1 : 0)
                .position(labelCenter(from: center))
        }
        .task { await playCallout() }
    }

    @MainActor
    private func playCallout() async {
        appeared = false
        pulsing = false
        withAnimation(.easeInOut(duration: 0.42)) {
            appeared = true
        }
        try? await Task.sleep(for: .seconds(0.42))
        guard !Task.isCancelled else { return }
        withAnimation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true)) {
            pulsing = true
        }
    }

    private func center(in size: CGSize) -> CGPoint {
        let half = cornerHitSize / 2
        switch button {
        case .pause:
            return CGPoint(x: cornerInset + half, y: cornerTop + half)
        case .hint:
            return CGPoint(x: size.width - cornerInset - half, y: cornerTop + half)
        case .purge:
            return CGPoint(x: cornerInset + half, y: size.height - cornerBottom - half)
        case .boost:
            return CGPoint(x: size.width - cornerInset - half, y: size.height - cornerBottom - half)
        }
    }

    private func labelCenter(from buttonCenter: CGPoint) -> CGPoint {
        let offset: CGFloat = 62
        switch button {
        case .pause, .purge:
            return CGPoint(x: buttonCenter.x + offset, y: buttonCenter.y)
        case .hint, .boost:
            return CGPoint(x: buttonCenter.x - offset, y: buttonCenter.y)
        }
    }
}

#Preview("Pause") {
    PauseMenuOverlay(onResume: {}, onHome: {}, onSettings: {}, onExit: {})
        .preferredColorScheme(.dark)
}

#Preview("Game Over") {
    GameOverOverlay(
        epitaph: "Alas, poor snake!\nYet fortune favors those\nwho play again.",
        didWin: false,
        score: 699,
        onPlayAgain: {},
        onHome: {},
        onSettings: {},
        onShare: {}
    )
    .preferredColorScheme(.dark)
}

#Preview("Win") {
    GameOverOverlay(
        epitaph: "Well spoken, wordsmith!\nThe tongue hath found its glory.",
        didWin: true,
        winTitle: "Solved",
        score: 699,
        onPlayAgain: {},
        onHome: {},
        onSettings: {},
        onShare: {}
    )
    .preferredColorScheme(.dark)
}
