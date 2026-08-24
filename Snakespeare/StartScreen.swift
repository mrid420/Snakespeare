//
//  StartScreen.swift
//  Snakespeare
//

import SwiftUI

/// Placeholder launch screen shown on every app start, before a run begins.
struct StartScreen: View {
    var onPlay: (GameMode) -> Void

    @Environment(ProStore.self) private var proStore
    @State private var showPaywall = false
    @State private var showRestoreAlert = false
    @State private var comingSoonTitle: String?
    @State private var careerScore = 0

    var body: some View {
        ZStack {
            Color.black
                .ignoresSafeArea()

            VStack(spacing: 20) {
                Text("\(careerScore)")
                    .font(.system(size: 28, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.9))
                    .monospacedDigit()
                    .accessibilityLabel("Score \(careerScore)")

                outlinedButton("Daily Word") { onPlay(.dailyWord) }
                    .accessibilityLabel("Daily Word")

                outlinedButton("Time Attack") { onPlay(.timeAttack) }
                    .accessibilityLabel("Time Attack")

                outlinedButton("Classic") { onPlay(.classic) }
                    .accessibilityLabel("Classic")

                if proStore.isPro {
                    Text("Pro")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.4))
                }

                VStack(spacing: 12) {
                    featureButton("Categories") { openProFeature("Categories") }
                    featureButton("Create a game") { openProFeature("Create a game") }
                    featureButton("Archives") { openProFeature("Archives") }
                }

                if !proStore.isPro {
                    Button("Go Pro") {
                        guard proStore.isConfigured else {
                            proStore.presentNotice("Add your RevenueCat API key in RevenueCatConfig.swift.")
                            showRestoreAlert = true
                            return
                        }
                        showPaywall = true
                    }
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.85))
                    .buttonStyle(.plain)
                    .accessibilityLabel("Go Pro")
                }

                Button("Restore") {
                    Task {
                        await proStore.restore()
                        showRestoreAlert = proStore.restoreMessage != nil
                    }
                }
                .font(.system(size: 15, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.45))
                .buttonStyle(.plain)
                .accessibilityLabel("Restore Purchases")
            }
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .task {
            ScoreStore.ensureCareerSeeded()
            careerScore = ScoreStore.careerScore
            WordLexicon.prewarm()
            GameMusicPlayer.prewarm()
            await proStore.refresh()
        }
        .proPaywall(isPresented: $showPaywall)
        .alert("Purchases", isPresented: $showRestoreAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(proStore.restoreMessage ?? "")
        }
        .alert("Coming soon", isPresented: Binding(
            get: { comingSoonTitle != nil },
            set: { if !$0 { comingSoonTitle = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("\(comingSoonTitle ?? "") is a Pro feature and isn’t in this build yet.")
        }
    }

    private func openProFeature(_ name: String) {
        if proStore.isPro {
            comingSoonTitle = name
        } else if proStore.isConfigured {
            showPaywall = true
        } else {
            proStore.presentNotice("Add your RevenueCat API key in RevenueCatConfig.swift.")
            showRestoreAlert = true
        }
    }

    private func featureButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.system(size: 15, weight: .medium, design: .rounded))
            .foregroundStyle(.white.opacity(proStore.isPro ? 0.7 : 0.4))
            .buttonStyle(.plain)
    }

    private func outlinedButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.9))
                .padding(.horizontal, 36)
                .padding(.vertical, 14)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(.white.opacity(0.45), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    StartScreen(onPlay: { _ in })
        .environment(ProStore())
        .environment(DailyProgress())
        .preferredColorScheme(.dark)
}
