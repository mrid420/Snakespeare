//
//  RevenueCatConfig.swift
//  Snakespeare
//

import RevenueCat

enum RevenueCatConfig {
    /// Public iOS SDK key from RevenueCat → Project settings → API keys (`appl_...`).
    static let apiKey = "test_hqscYLekMtHIVjlTacBejZLAbNm"
    /// Entitlement identifier in the RevenueCat dashboard.
    static let entitlementID = "pro"

    static var canConfigure: Bool {
        apiKey.hasPrefix("appl_") || apiKey.hasPrefix("test_")
    }

    static func configureIfNeeded() {
        guard canConfigure, !Purchases.isConfigured else { return }
        #if DEBUG
        Purchases.logLevel = .debug
        #endif
        Purchases.configure(withAPIKey: apiKey)
    }
}
