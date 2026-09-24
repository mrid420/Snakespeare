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

    /// OneSignal retains push-subscription observers weakly — keep the returned object alive.
    func observePushSubscription(onRegistered: @escaping () -> Void) -> OneSignalPushSubscriptionObserver {
        let observer = OneSignalPushSubscriptionObserver(onSubscribed: onRegistered)
        OneSignal.User.pushSubscription.addObserver(observer)
        observer.evaluate(OneSignal.User.pushSubscription.id)
        return observer
    }

    func requestPushPermission() {
        OneSignal.Notifications.requestPermission({ accepted in
            print("User accepted notifications: \(accepted)")
        }, fallbackToSettings: true)
    }
}

final class OneSignalPushSubscriptionObserver: NSObject, OSPushSubscriptionObserver {
    private let onSubscribed: () -> Void
    private var hasShown = false

    init(onSubscribed: @escaping () -> Void) {
        self.onSubscribed = onSubscribed
    }

    func onPushSubscriptionDidChange(state: OSPushSubscriptionChangedState) {
        evaluate(state.current.id)
    }

    func evaluate(_ subscriptionId: String?) {
        guard Self.isRegistered(subscriptionId) else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.hasShown else { return }
            self.hasShown = true
            self.onSubscribed()
        }
    }

    private static func isRegistered(_ subscriptionId: String?) -> Bool {
        guard let id = subscriptionId else { return false }
        return !id.isEmpty && !id.hasPrefix("local-")
    }
}
