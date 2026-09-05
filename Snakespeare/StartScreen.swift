//
//  StartScreen.swift
//  Snakespeare
//

import SwiftUI

/// Which launch layout to show. Option 1 is the current design; 2 and 3 are for exploration.
enum StartScreenVariant {
    case option1
    case option2
    case option3

    static let current: StartScreenVariant = .option2
}

/// Launch screen shown on every app start, before a run begins.
struct StartScreen: View {
    var onPlay: (GameMode) -> Void
    var onTutorial: (GameMode) -> Void

    @Environment(ProStore.self) private var proStore
    @State private var showPaywall = false
    @State private var showRestoreAlert = false
    @State private var showSettings = false
    @State private var showScore = false
    @State private var showModes = false
    @State private var tutorialMenu: TutorialMenu = .closed
    @State private var careerScore = 0
    @Environment(\.scenePhase) private var scenePhase

    private var marqueePaused: Bool {
        showPaywall
            || showRestoreAlert
            || showSettings
            || showScore
            || scenePhase != .active
    }

    var body: some View {
        optionView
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
            .alert("Score", isPresented: $showScore) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("\(careerScore)")
            }
    }

    @ViewBuilder
    private var optionView: some View {
        let session = StartScreenSession(
            isPro: proStore.isPro,
            showModes: $showModes,
            tutorialMenu: $tutorialMenu,
            marqueePaused: marqueePaused,
            onPlay: onPlay,
            onTutorial: onTutorial,
            onSettings: { showSettings = true },
            onScore: { showScore = true },
            onGoPro: presentPaywall
        )
        switch StartScreenVariant.current {
        case .option1:
            StartScreenOption1(session: session)
        case .option2:
            StartScreenOption2(session: session)
        case .option3:
            StartScreenOption3(session: session)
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
}

#Preview("Option 2") {
    StartScreen(onPlay: { _ in }, onTutorial: { _ in })
        .environment(ProStore())
        .environment(DailyProgress())
        .preferredColorScheme(.dark)
}
