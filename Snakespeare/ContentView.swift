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
    @State private var proStore = ProStore()
    @State private var daily = DailyProgress()

    init(startsInGame: Bool = false) {
        _hasStarted = State(initialValue: startsInGame)
        _runWord = State(initialValue: startsInGame ? Array("lantern") : [])
        _runMode = State(initialValue: .dailyWord)
    }

    var body: some View {
        Group {
            if hasStarted {
                WordSnakeView(mode: runMode, startingWord: runWord) {
                    hasStarted = false
                }
            } else {
                StartScreen { mode in
                    runMode = mode
                    if mode == .dailyWord {
                        daily.rollIfNeeded()
                        runWord = proStore.isPro ? WordBank.shared.next() : daily.todaysWord
                    } else {
                        runWord = []
                    }
                    hasStarted = true
                }
            }
        }
        .environment(proStore)
        .environment(daily)
        .preferredColorScheme(.dark)
    }
}

#Preview("Start") {
    ContentView()
}

#Preview("Game") {
    ContentView(startsInGame: true)
}
