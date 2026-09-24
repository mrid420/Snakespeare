//
//  TierRules.swift
//  Snakespeare
//

import Foundation

/// FREE vs PRO limits. Rewarded AdMob unlocks extend free hint/purge caps per run.
enum TierRules {
    static let textHintsPerGame = 6
    static let freeTextHints = 2
    static let freeTimeAttackHints = 2
    static let purgesPerGame = 6
    static let freePurges = 3
    static let timeAttackAdBonusSeconds: TimeInterval = 20
    static let timeAttackAdBonusesPerRun = 3

    static let monthlyUSD = 1.99
    static let monthlyINR = 190
    static let yearlyINR = 1200
}
