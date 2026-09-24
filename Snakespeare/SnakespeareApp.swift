//
//  SnakespeareApp.swift
//  Snakespeare
//
//  Created by Mridul Bhagat on 12/08/26.
//

import SwiftUI
import UIKit

enum PreviewHost {
    static var isActive: Bool {
        ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
    }
}

@main
struct SnakespeareApp: App {
    @UIApplicationDelegateAdaptor(SnakespeareAppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

/// SDKs must start after UIApplication is up. `App.init` is too early and can abort
/// on a background ads/RevenueCat queue (`EXC_BAD_ACCESS` / `EXC_I386_GPFLT`).
final class SnakespeareAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        RevenueCatConfig.configureIfNeeded()
        OneSignalManager.shared.initialize(launchOptions: launchOptions)
        return true
    }
}
