//
//  ProStore.swift
//  Snakespeare
//

import Foundation
import RevenueCat

@Observable
@MainActor
final class ProStore {
    private(set) var isPro = false
    /// Active auto-renewing Pro, or a lifetime unlock. Cancelled subs drop this so the menu
    /// shows Go Pro / paywall even if access continues until the paid period ends.
    private(set) var showsProManagement = false
    private(set) var restoreMessage: String?
    private var listenTask: Task<Void, Never>?
    private var latestInfoDate: Date = .distantPast

    var isConfigured: Bool { Purchases.isConfigured }

    init() {
        startListeningIfPossible()
    }

    func startListeningIfPossible() {
        guard Purchases.isConfigured, listenTask == nil else { return }
        listenTask = Task { [weak self] in
            for await info in Purchases.shared.customerInfoStream {
                self?.apply(info)
            }
        }
    }

    func presentNotice(_ message: String) {
        restoreMessage = message
    }

    func restore() async {
        guard Purchases.isConfigured else {
            presentNotice("Add your RevenueCat API key in RevenueCatConfig.swift.")
            return
        }
        do {
            let info = try await Purchases.shared.restorePurchases()
            apply(info)
            restoreMessage = isPro ? "Pro restored." : "No Pro purchase found."
        } catch {
            restoreMessage = "Couldn’t restore purchases."
        }
    }

    /// Pulls current CustomerInfo from the network so a just-finished purchase is not missed.
    func refresh() async {
        guard Purchases.isConfigured else { return }
        do {
            let info = try await Purchases.shared.customerInfo(fetchPolicy: .fetchCurrent)
            apply(info)
        } catch {
            #if DEBUG
            print("Snakespeare: customerInfo refresh failed: \(error)")
            #endif
        }
    }

    func apply(_ info: CustomerInfo) {
        if info.requestDate < latestInfoDate { return }
        latestInfoDate = info.requestDate
        isPro = Self.isUnlocked(info)
        showsProManagement = Self.shouldShowManagement(info)

        #if DEBUG
        let all = info.entitlements.all.keys.sorted().joined(separator: ",")
        let active = info.entitlements.active.keys.sorted().joined(separator: ",")
        let subs = info.activeSubscriptions.sorted().joined(separator: ",")
        print(
            "Snakespeare: entitlements all=[\(all)] active=[\(active)] subs=[\(subs)] lookingFor=\(RevenueCatConfig.entitlementID) isPro=\(isPro) manage=\(showsProManagement)"
        )
        #endif
    }

    /// True when the named Pro entitlement is active, or a lifetime (non-subscription) buy is on file.
    private static func isUnlocked(_ info: CustomerInfo) -> Bool {
        if let match = namedEntitlement(info), match.isActive { return true }
        return !info.nonSubscriptions.isEmpty
    }

    /// Customer Center only while Pro will auto-renew (or is lifetime). A cancel sets `willRenew` false.
    private static func shouldShowManagement(_ info: CustomerInfo) -> Bool {
        if let match = namedEntitlement(info), match.isActive {
            if match.expirationDate == nil { return true }
            return match.willRenew
        }
        return !info.nonSubscriptions.isEmpty
    }

    private static func namedEntitlement(_ info: CustomerInfo) -> EntitlementInfo? {
        let wanted = RevenueCatConfig.entitlementID
        if let match = info.entitlements[wanted] { return match }
        return info.entitlements.all.first(where: {
            $0.key.compare(wanted, options: .caseInsensitive) == .orderedSame
        })?.value
    }
}
