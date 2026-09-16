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

    /// Ties RevenueCat to the same Sign in with Apple user as Score → connect.
    func syncIdentity(appleUserID: String?) async {
        guard Purchases.isConfigured else { return }
        startListeningIfPossible()
        let wanted = appleUserID.map(Self.revenueCatAppUserID(forAppleUserID:))
        do {
            if let wanted {
                if Purchases.shared.appUserID != wanted {
                    let (info, _) = try await Purchases.shared.logIn(wanted)
                    apply(info)
                }
            } else if !Purchases.shared.isAnonymous {
                let info = try await Purchases.shared.logOut()
                apply(info)
            }
        } catch {
            #if DEBUG
            print("Snakespeare: RevenueCat identity sync failed: \(error)")
            #endif
        }
    }

    private static func revenueCatAppUserID(forAppleUserID id: String) -> String {
        "apple_\(id)"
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

        #if DEBUG
        let all = info.entitlements.all.keys.sorted().joined(separator: ",")
        let active = info.entitlements.active.keys.sorted().joined(separator: ",")
        let subs = info.activeSubscriptions.sorted().joined(separator: ",")
        print(
            "Snakespeare: entitlements all=[\(all)] active=[\(active)] subs=[\(subs)] lookingFor=\(RevenueCatConfig.entitlementID) isPro=\(isPro)"
        )
        #endif
    }

    /// True when the named entitlement, any entitlement, a live subscription, or a lifetime buy is in effect.
    private static func isUnlocked(_ info: CustomerInfo) -> Bool {
        let wanted = RevenueCatConfig.entitlementID
        if let match = info.entitlements[wanted] ?? info.entitlements.all.first(where: {
            $0.key.compare(wanted, options: .caseInsensitive) == .orderedSame
        })?.value, match.isActive {
            return true
        }
        if !info.entitlements.active.isEmpty { return true }
        if !info.activeSubscriptions.isEmpty { return true }
        if !info.nonSubscriptions.isEmpty { return true }
        if let expiry = info.latestExpirationDate, expiry > Date() { return true }
        return false
    }
}
