//
//  SnakespeareApp.swift
//  Snakespeare
//
//  Created by Mridul Bhagat on 12/08/26.
//

import GoogleMobileAds
import SwiftUI

@main
struct SnakespeareApp: App {
    init() {
        RevenueCatConfig.configureIfNeeded()
        MobileAds.shared.start { _ in
            Task { @MainActor in
                RewardedAdManager.shared.preload()
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
