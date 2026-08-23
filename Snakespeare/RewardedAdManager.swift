//
//  RewardedAdManager.swift
//  Snakespeare
//

import GoogleMobileAds
import UIKit

@MainActor
@Observable
final class RewardedAdManager: NSObject {
    static let shared = RewardedAdManager()

    enum State: Equatable {
        case idle
        case loading
        case ready
        case failed
    }

    private(set) var state: State = .idle

    private var rewardedAd: RewardedAd?

    private override init() {
        super.init()
    }

    func preload() {
        loadIfNeeded()
    }

    func loadIfNeeded() {
        if rewardedAd != nil {
            state = .ready
            return
        }
        guard state != .loading else { return }
        state = .loading

        RewardedAd.load(with: AdMobConfig.rewardedAdUnitID, request: Request()) { [weak self] ad, error in
            Task { @MainActor in
                guard let self else { return }
                if let error {
                    #if DEBUG
                    print("Snakespeare: rewarded ad load failed: \(error.localizedDescription)")
                    #endif
                    self.rewardedAd = nil
                    self.state = .failed
                    return
                }
                guard let ad else {
                    self.state = .failed
                    return
                }
                ad.fullScreenContentDelegate = self
                self.rewardedAd = ad
                self.state = .ready
            }
        }
    }

    @discardableResult
    func showRewardedAd(onReward: @escaping () -> Void) -> Bool {
        guard let ad = rewardedAd, state == .ready else { return false }
        guard let viewController = UIApplication.shared.topViewController else { return false }

        ad.present(from: viewController) {
            onReward()
        }
        return true
    }

    private func clearLoadedAd() {
        rewardedAd = nil
        state = .idle
    }
}

extension RewardedAdManager: FullScreenContentDelegate {
    nonisolated func adDidDismissFullScreenContent(_ ad: FullScreenPresentingAd) {
        Task { @MainActor in
            clearLoadedAd()
            loadIfNeeded()
        }
    }

    nonisolated func ad(
        _ ad: FullScreenPresentingAd,
        didFailToPresentFullScreenContentWithError error: Error
    ) {
        Task { @MainActor in
            #if DEBUG
            print("Snakespeare: rewarded ad present failed: \(error.localizedDescription)")
            #endif
            clearLoadedAd()
            state = .failed
        }
    }
}

private extension UIApplication {
    var topViewController: UIViewController? {
        guard let root = connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive })?
            .windows
            .first(where: \.isKeyWindow)?
            .rootViewController
        else { return nil }
        return root.topMostPresented
    }
}

private extension UIViewController {
    var topMostPresented: UIViewController {
        if let presented = presentedViewController {
            return presented.topMostPresented
        }
        if let navigation = self as? UINavigationController, let visible = navigation.visibleViewController {
            return visible.topMostPresented
        }
        if let tab = self as? UITabBarController, let selected = tab.selectedViewController {
            return selected.topMostPresented
        }
        return self
    }
}
