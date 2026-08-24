//
//  RunOverlays.swift
//  Snakespeare
//

import SwiftUI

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

    var body: some View {
        RunOverlayCard(title: "Paused") {
            VStack(spacing: 12) {
                RunOverlayButton(title: "Resume", action: onResume)
                RunOverlayButton(title: "Home", action: onHome)
                RunOverlayButton(title: "Settings", action: onSettings)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Paused")
    }
}

struct GameOverOverlay: View {
    var epitaph: String?
    var didWin: Bool
    var winTitle: String = "Solved"
    var onPlayAgain: () -> Void
    var onHome: () -> Void
    var onSettings: () -> Void

    private var title: String {
        didWin ? winTitle : "Game Over"
    }

    var body: some View {
        RunOverlayCard(title: title) {
            VStack(spacing: 16) {
                if let epitaph {
                    Text(epitaph)
                        .font(.system(size: 15, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.8))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(spacing: 12) {
                    RunOverlayButton(title: "Play Again", action: onPlayAgain)
                    RunOverlayButton(title: "Home", action: onHome)
                    RunOverlayButton(title: "Settings", action: onSettings)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

#Preview("Pause") {
    PauseMenuOverlay(onResume: {}, onHome: {}, onSettings: {})
        .preferredColorScheme(.dark)
}

#Preview("Game Over") {
    GameOverOverlay(
        epitaph: "Alas, poor snake! Yet fortune favors those who play again.",
        didWin: false,
        onPlayAgain: {},
        onHome: {},
        onSettings: {}
    )
    .preferredColorScheme(.dark)
}
