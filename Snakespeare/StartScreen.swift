//
//  StartScreen.swift
//  Snakespeare
//

import SwiftUI

/// Launch screen shown on every app start, before a run begins.
struct StartScreen: View {
    var onPlay: (GameMode) -> Void
    var onTutorial: (GameMode) -> Void

    @Environment(ProStore.self) private var proStore
    @State private var showPaywall = false
    @State private var showRestoreAlert = false
    @State private var showSettings = false
    @State private var showComingSoon = false
    @State private var showScore = false
    @State private var showModes = false
    @State private var showTutorialModes = false
    @State private var careerScore = 0

    private var showingSubmenu: Bool {
        showModes || showTutorialModes
    }

    var body: some View {
        ZStack {
            Color.canvasBlack
                .ignoresSafeArea()

            CurvedTitleMarquee()
                .ignoresSafeArea()

            VStack {
                HStack {
                    Spacer()
                    if !proStore.isPro {
                        Button("go pro", action: presentPaywall)
                            .font(.system(size: 16, weight: .regular))
                            .foregroundStyle(.white)
                            .buttonStyle(.plain)
                            .accessibilityLabel("Go Pro")
                    }
                }
                .padding(.top, 54)
                .padding(.trailing, 24)

                Spacer()

                HStack {
                    VStack(alignment: .leading, spacing: 20) {
                        if showModes {
                            menuItem("daily") { onPlay(.dailyWord) }
                            menuItem("time attack") { onPlay(.timeAttack) }
                            menuItem("classic") { onPlay(.classic) }
                            menuItem("back") { showModes = false }
                                .padding(.top, 8)
                        } else if showTutorialModes {
                            menuItem("daily") { onTutorial(.dailyWord) }
                            menuItem("time attack") { showComingSoon = true }
                            menuItem("classic") { showComingSoon = true }
                            menuItem("back") { showTutorialModes = false }
                                .padding(.top, 8)
                        } else {
                            menuItem("play") { showModes = true }
                            menuItem("tutorial") { showTutorialModes = true }
                            menuItem("settings") { showSettings = true }
                            menuItem("score") { showScore = true }
                        }
                    }
                    Spacer()
                }
                .padding(.leading, 24)
                .padding(.bottom, 40)
                .animation(.easeOut(duration: 0.2), value: showingSubmenu)
            }
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .task {
            ScoreStore.ensureCareerSeeded()
            careerScore = ScoreStore.careerScore
            guard !PreviewHost.isActive else { return }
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
        .alert("Settings", isPresented: $showSettings) {
            Button("Restore") {
                Task {
                    await proStore.restore()
                    showRestoreAlert = proStore.restoreMessage != nil
                }
            }
            Button("OK", role: .cancel) {}
        } message: {
            Text("Settings will be available in a future update.")
        }
        .alert("Tutorial", isPresented: $showComingSoon) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("This tutorial isn’t in this build yet.")
        }
        .alert("Score", isPresented: $showScore) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("\(careerScore)")
        }
    }

    private func presentPaywall() {
        guard proStore.isConfigured else {
            proStore.presentNotice("Add your RevenueCat API key in RevenueCatConfig.swift.")
            showRestoreAlert = true
            return
        }
        showPaywall = true
    }

    private func menuItem(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.system(size: 26.4, weight: .regular))
            .foregroundStyle(.white)
            .buttonStyle(.plain)
            .accessibilityLabel(title)
    }
}

#Preview {
    StartScreen(onPlay: { _ in }, onTutorial: { _ in })
        .environment(ProStore())
        .environment(DailyProgress())
        .preferredColorScheme(.dark)
}
