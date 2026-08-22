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
        let wanted = RevenueCatConfig.entitlementID
        let match = info.entitlements[wanted]
            ?? info.entitlements.all.first {
                $0.key.compare(wanted, options: .caseInsensitive) == .orderedSame
            }?.value
        isPro = match?.isActive == true

        #if DEBUG
        let all = info.entitlements.all.keys.sorted().joined(separator: ",")
        let active = info.entitlements.active.keys.sorted().joined(separator: ",")
        print("Snakespeare: entitlements all=[\(all)] active=[\(active)] lookingFor=\(wanted) isPro=\(isPro)")
        #endif
    }
}
