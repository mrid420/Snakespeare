//
//  TierRules.swift
//  Snakespeare
//

import Foundation

/// FREE vs PRO limits. Ads are not wired yet; unlock sheets stand in until an ad SDK lands.
enum TierRules {
    static let textHintsPerGame = 6
    static let freeTextHints = 3
    static let purgesPerGame = 6
    static let freePurges = 3

    static let monthlyUSD = 1.99
    static let monthlyINR = 190
    static let yearlyINR = 1200
}
