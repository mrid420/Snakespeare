//
//  AdMobConfig.swift
//  Snakespeare
//

import Foundation
import GoogleMobileAds
import UserMessagingPlatform

enum AdMobConfig {
    /// AdMob iOS app ID. Must also live in `Info.plist` as `GADApplicationIdentifier`.
    /// Xcode's `INFOPLIST_KEY_GADApplicationIdentifier` is ignored (not a generated key),
    /// which previously launched the SDK with no app ID and aborted the process.
    /// Google's sample ID works for local builds; swap for your live `ca-app-pub-…~…` before release.
    static let applicationID = "ca-app-pub-8574840407415628~4453066075"

    /// Rewarded ad unit used for hint / purge unlocks, Time Attack extra time, and Classic continue.
    #if DEBUG
    static let rewardedAdUnitID = "ca-app-pub-3940256099942544/1712485313"
    #else
    /// Replace with your live rewarded unit from AdMob before App Store release.
    static let rewardedAdUnitID = "ca-app-pub-8574840407415628/2998559774"
    #endif

    static var bundleApplicationID: String? {
        Bundle.main.object(forInfoDictionaryKey: "GADApplicationIdentifier") as? String
    }

    private static var didStart = false

    static func startIfAllowed() {
        guard ConsentInformation.shared.canRequestAds else { return }
        startIfConfigured()
    }

    static func startIfConfigured() {
        guard !didStart else { return }
        guard let bundleApplicationID, !bundleApplicationID.isEmpty else {
            #if DEBUG
            print("Snakespeare: skipping AdMob — GADApplicationIdentifier missing from Info.plist")
            #endif
            return
        }
        didStart = true
        MobileAds.shared.start { _ in
            Task { @MainActor in
                RewardedAdManager.shared.preload()
            }
        }
    }
}
