//
//  OneSignalManager.swift
//  Snakespeare
//

import OneSignalFramework
import UIKit

enum OneSignalConfig {
    static let appID = "1e89f067-6ccc-4a2c-aa94-15f69a32ac7f"
}

/// Isolates all OneSignal SDK calls. Other files should use this type only.
final class OneSignalManager {
    static let shared = OneSignalManager()

    private init() {}

    func initialize(launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) {
        #if DEBUG
        OneSignal.Debug.setLogLevel(.LL_VERBOSE)
        #endif
        OneSignal.initialize(OneSignalConfig.appID, withLaunchOptions: launchOptions)
    }

    func login(externalId: String) {
        OneSignal.login(externalId)
    }

    func logout() {
        OneSignal.logout()
    }

    func setEmail(_ email: String) {
        OneSignal.User.addEmail(email)
    }

    func setSmsNumber(_ number: String) {
        OneSignal.User.addSms(number)
    }

    func setTag(key: String, value: String) {
        OneSignal.User.addTag(key: key, value: value)
    }

    func setLogLevel(_ level: ONE_S_LOG_LEVEL) {
        OneSignal.Debug.setLogLevel(level)
    }

    /// Shows the system prompt only while iOS still allows it. Already granted or denied stays quiet.
    func requestPushPermissionIfNeeded() {
        guard OneSignal.Notifications.canRequestPermission else { return }
        OneSignal.Notifications.requestPermission(nil, fallbackToSettings: false)
    }
}
