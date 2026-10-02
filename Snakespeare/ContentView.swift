//
//  ContentView.swift
//  Snakespeare
//
//  Created by Mridul Bhagat on 12/08/26.
//

import SwiftUI

struct ContentView: View {
    @State private var hasStarted: Bool
    @State private var runWord: [Character]
    @State private var runMode: GameMode
    @State private var isTutorial = false
    @State private var proStore = ProStore()
    @State private var daily = DailyProgress()
    @State private var speedSettings = SnakeSpeedSettings()
    @State private var appearance = AppAppearance()
    @State private var gameCenter = GameCenter()
    @Environment(\.scenePhase) private var scenePhase

    init(startsInGame: Bool = false) {
        _hasStarted = State(initialValue: startsInGame)
        _runWord = State(initialValue: startsInGame ? Array("lantern") : [])
        _runMode = State(initialValue: .dailyWord)
    }

    var body: some View {
        ZStack {
            if OverlayDebug.pinWinMenu || OverlayDebug.pinLossMenu {
                WordSnakeView(mode: .dailyWord, startingWord: Array("snakespeare")) {}
            } else if hasStarted {
                WordSnakeView(mode: runMode, startingWord: runWord, isTutorial: isTutorial) {
                    hasStarted = false
                    isTutorial = false
                }
            } else {
                StartScreen(
                    onPlay: { mode in
                        isTutorial = false
                        beginRun(mode: mode)
                    },
                    onTutorial: { mode in
                        isTutorial = true
                        beginRun(mode: mode)
                    }
                )
            }
        }
        .environment(proStore)
        .environment(daily)
        .environment(speedSettings)
        .environment(appearance)
        .environment(AppAudioSettings.shared)
        .environment(gameCenter)
        .task {
            guard !PreviewHost.isActive else { return }
            await AdsConsent.shared.gatherThenStartAds()
            await gameCenter.restoreSession()
        }
        .onAppear {
            guard !PreviewHost.isActive else { return }
            OneSignalManager.shared.requestPushPermissionIfNeeded()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, !PreviewHost.isActive else { return }
            Task { await proStore.refresh() }
        }
        .environment(\.font, .custom("HelveticaNeue", size: 17))
        .preferredColorScheme(appearance.invertColors ? .light : .dark)
        .alert("Game Center", isPresented: gameCenterNoticePresented) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(gameCenter.notice ?? "")
        }
    }

    private var gameCenterNoticePresented: Binding<Bool> {
        Binding(
            get: { gameCenter.notice != nil },
            set: { if !$0 { gameCenter.notice = nil } }
        )
    }

    private func beginRun(mode: GameMode) {
        runMode = mode
        if isTutorial {
            runWord = mode == .dailyWord ? Array("snakespeare") : []
        } else if mode == .dailyWord {
            daily.rollIfNeeded()
            runWord = daily.todaysWord
        } else {
            runWord = []
        }
        appearance.settingsMenuPresented = false
        hasStarted = true
    }
}

#Preview("Start") {
    ContentView()
}

#Preview("Game") {
    ContentView(startsInGame: true)
}
