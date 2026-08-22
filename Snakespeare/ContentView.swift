//
//  ContentView.swift
//  Snakespeare
//
//  Created by Mridul Bhagat on 12/08/26.
//

import SwiftUI

struct ContentView: View {
    @State private var hasStarted = false
    @State private var runWord: [Character] = []
    @State private var proStore = ProStore()
    @State private var daily = DailyProgress()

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

#Preview {
    ContentView()
}
