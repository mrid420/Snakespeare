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
    @State private var proStore = ProStore()
    @State private var daily = DailyProgress()

    init(startsInGame: Bool = false) {
        _hasStarted = State(initialValue: startsInGame)
        _runWord = State(initialValue: startsInGame ? Array("lantern") : [])
    }

    var body: some View {
        Group {
            if hasStarted {
                WordSnakeView(startingWord: runWord)
            } else {
                StartScreen {
                    daily.rollIfNeeded()
                    runWord = proStore.isPro ? WordBank.shared.next() : daily.todaysWord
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
