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
        let env = ProcessInfo.processInfo.environment
        if env["XCODE_RUNNING_FOR_PREVIEWS"] == "1" { return true }
        let name = ProcessInfo.processInfo.processName
        return name.contains("XCPreviewAgent") || name.contains("PreviewsService")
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
        guard !PreviewHost.isActive else { return true }
        RevenueCatConfig.configureIfNeeded()
        OneSignalManager.shared.initialize(launchOptions: launchOptions)
        return true
    }
}
