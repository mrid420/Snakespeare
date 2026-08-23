//
//  AdMobConfig.swift
//  Snakespeare
//

import Foundation

enum AdMobConfig {
    /// AdMob iOS app ID. Also set as `GADApplicationIdentifier` in the target Info settings.
    /// Google's sample ID works for local builds; swap for your live `ca-app-pub-…~…` before release.
    static let applicationID = "ca-app-pub-3940256099942544~1458002511"

    /// Rewarded ad unit used for hint / purge unlocks.
    #if DEBUG
    static let rewardedAdUnitID = "ca-app-pub-3940256099942544/1712485313"
    #else
    /// Replace with your live rewarded unit from AdMob before App Store release.
    static let rewardedAdUnitID = "ca-app-pub-3940256099942544/1712485313"
    #endif
}
