//
//  RunOverlays.swift
//  Snakespeare
//

import SwiftUI
import UIKit

/// Temporary pin of overlays for visual tweaking. Set both to `false` when asked to stop.
enum OverlayDebug {
    static let pinLossMenu = false
    static let pinWinMenu = false
}

struct PauseMenuOverlay: View {
    var showsSettings: Bool = false
    var showsScore: Bool = false
    var playMode: GameMode = .dailyWord
    var isTutorial: Bool = false
    var onResume: () -> Void
    var onHome: () -> Void
    var onScore: () -> Void = {}
    var onScoreBack: () -> Void = {}
    var onSettings: () -> Void
    var onSettingsBack: () -> Void = {}

    @Environment(AppAppearance.self) private var appearance

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Color.clear
                .ignoresSafeArea()
                .allowsHitTesting(false)

            if showsScore {
                ScoreMenuColumn(onBack: onScoreBack)
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    if showsSettings {
                        SettingsMenuColumn(
                            onBack: onSettingsBack,
                            playMode: playMode,
                            isTutorial: isTutorial
                        )
                    } else {
                        pauseItem("play", action: onResume)
                        pauseItem("home", action: onHome)
                        pauseItem("score", action: onScore)
                        pauseItem("settings", action: onSettings)
                    }
                }
                .background {
                    GeometryReader { geo in
                        let leftGap = geo.frame(in: .global).minX
                        Rectangle()
                            .fill(appearance.canvas)
                            .padding(.trailing, -36)
                            .padding(.vertical, -12)
                            .padding(.leading, -leftGap)
                    }
                }
                .padding(.leading, 24)
                .padding(.bottom, 40 + PauseMenuOverlay.windowBottomSafeArea)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(showsScore ? "Leaderboard" : "Paused")
    }

    private func pauseItem(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.custom("HelveticaNeue", size: 34))
            .foregroundStyle(appearance.ink)
            .buttonStyle(.menuClick)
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
    var showsSettings: Bool = false
    var playMode: GameMode = .dailyWord
    var isTutorial: Bool = false
    var onSettingsBack: () -> Void = {}
    var onShare: () -> Void

    @Environment(AppAppearance.self) private var appearance

    private var title: String {
        didWin ? winTitle : "Game Over"
    }

    var body: some View {
        endMenu
            .accessibilityElement(children: .contain)
            .accessibilityLabel("\(didWin ? "Victory" : "Vanquished"), \(epitaph ?? title), score \(score)")
    }

    /// Same bottom-left column as the start screen: lowercase, no boxes.
    private var endMenu: some View {
        ZStack {
            appearance.canvas.opacity(0.62)
                .ignoresSafeArea()
                .contentShape(Rectangle())

            VStack(alignment: .leading, spacing: 10) {
                GameOverScoreCopy(
                    score: score,
                    epitaph: epitaph ?? title,
                    didWin: didWin,
                    typesEpitaph: true
                )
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
                        if showsSettings {
                            SettingsMenuColumn(
                                onBack: onSettingsBack,
                                playMode: playMode,
                                isTutorial: isTutorial
                            )
                        } else {
                            if let continueTitle, let onContinue {
                                lossItem(continueTitle, action: onContinue)
                            }
                            lossItem("play", action: onPlayAgain)
                            lossItem("share", action: onShare)
                            lossItem("home", action: onHome)
                            lossItem("settings", action: onSettings)
                        }
                    }
                    Spacer()
                }
                .padding(.leading, 24)
                .padding(.bottom, 24 + PauseMenuOverlay.windowBottomSafeArea)
            }
        }
        .transition(.opacity)
    }

    private func lossItem(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.custom("HelveticaNeue", size: 34))
            .foregroundStyle(appearance.ink)
            .buttonStyle(.menuClick)
            .accessibilityLabel(title)
    }
}

enum TutorialHUDButton: Int, CaseIterable, Hashable {
    case boost
    case hint
    case pause
    case purge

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

    @Environment(AppAppearance.self) private var appearance
    @State private var welcomeOpacity: CGFloat = 0

    var body: some View {
        ZStack {
            appearance.canvas
                .ignoresSafeArea()
            VStack(spacing: 18) {
                if showWelcome {
                    Text("Welcome, Wordsmith.")
                        .font(.custom("HelveticaNeue-Bold", size: 26))
                        .foregroundStyle(appearance.ink.opacity(0.95))
                        .multilineTextAlignment(.center)
                        .opacity(welcomeOpacity)
                }
                if showRiddle {
                    Text(riddle)
                        .font(.custom("HelveticaNeue-Medium", size: 16))
                        .foregroundStyle(appearance.ink.opacity(0.82))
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
    @Environment(AppAppearance.self) private var appearance
    @State private var opacity: CGFloat = 0

    var body: some View {
        Text(text)
            .font(.custom("HelveticaNeue-Medium", size: 18))
            .foregroundStyle(appearance.ink.opacity(0.95))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 22)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(appearance.canvas.opacity(0.55))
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

    @Environment(AppAppearance.self) private var appearance
    @State private var appeared = false
    @State private var pulsing = false

    var body: some View {
        let center = center(in: size)
        ZStack {
            Circle()
                .stroke(appearance.ink.opacity(0.9), lineWidth: 1.5)
                .frame(width: cornerHitSize + 4, height: cornerHitSize + 4)
                .scaleEffect((appeared ? 1 : 0.45) * (pulsing ? 1.06 : 1))
                .position(center)

            Text(button.label)
                .font(.custom("HelveticaNeue-Bold", size: 15))
                .foregroundStyle(appearance.ink)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(appearance.canvas.opacity(0.7))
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
        case .boost:
            return CGPoint(x: cornerInset + half, y: cornerTop + half)
        case .hint:
            return CGPoint(x: size.width - cornerInset - half, y: cornerTop + half)
        case .pause:
            return CGPoint(x: cornerInset + half, y: size.height - cornerBottom - half)
        case .purge:
            return CGPoint(x: size.width - cornerInset - half, y: size.height - cornerBottom - half)
        }
    }

    private func labelCenter(from buttonCenter: CGPoint) -> CGPoint {
        let offset: CGFloat = 62
        switch button {
        case .boost, .pause:
            return CGPoint(x: buttonCenter.x + offset, y: buttonCenter.y)
        case .hint, .purge:
            return CGPoint(x: buttonCenter.x - offset, y: buttonCenter.y)
        }
    }
}

#Preview("Pause") {
    PauseMenuOverlay(onResume: {}, onHome: {}, onSettings: {})
        .environment(SnakeSpeedSettings())
        .environment(AppAppearance())
        .environment(AppAudioSettings.shared)
        .preferredColorScheme(.dark)
}

#Preview("Pause settings") {
    PauseMenuOverlay(
        showsSettings: true,
        onResume: {},
        onHome: {},
        onSettings: {},
        onSettingsBack: {}
    )
    .environment(SnakeSpeedSettings())
    .environment(AppAppearance())
    .environment(AppAudioSettings.shared)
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
    .environment(SnakeSpeedSettings())
    .environment(AppAppearance())
    .environment(AppAudioSettings.shared)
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
    .environment(SnakeSpeedSettings())
    .environment(AppAppearance())
    .environment(AppAudioSettings.shared)
    .preferredColorScheme(.dark)
}
