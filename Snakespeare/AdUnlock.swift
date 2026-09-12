//
//  AdUnlock.swift
//  Snakespeare
//

import SwiftUI

enum AdUnlock: String, Identifiable {
    case extraHints
    case letterHints
    case extraPurges
    case extraTimeAttackHints
    case extraTime
    case classicRevive

    var id: String { rawValue }

    var title: String {
        switch self {
        case .extraHints: "3 more hints"
        case .letterHints: "Letter hints"
        case .extraPurges: "3 more purges"
        case .extraTimeAttackHints: "Another hint"
        case .extraTime: "+\(Int(TierRules.timeAttackAdBonusSeconds)) seconds"
        case .classicRevive: "Continue"
        }
    }

    var message: String {
        switch self {
        case .extraHints:
            "Watch an ad to unlock the remaining 3 clues for this run."
        case .letterHints:
            "Watch an ad to reveal remaining letters, one per tap."
        case .extraPurges:
            "Watch an ad to unlock 3 more purges for this run."
        case .extraTimeAttackHints:
            "Watch an ad to unlock another Time Attack hint. Two hints are free each run."
        case .extraTime:
            "Watch an ad to add \(Int(TierRules.timeAttackAdBonusSeconds)) seconds. You can do this \(TierRules.timeAttackAdBonusesPerRun) times per run."
        case .classicRevive:
            "Watch an ad to resume Classic from where you fell."
        }
    }
}

struct AdUnlockSheet: View {
    let unlock: AdUnlock
    var onWatched: () -> Void
    var onGoPro: () -> Void

    @State private var ads = RewardedAdManager.shared
    @State private var showAdError = false
    @Environment(AppAppearance.self) private var appearance

    var body: some View {
        ZStack {
            Color.canvasBlack.ignoresSafeArea()
            VStack(spacing: 18) {
                Text(unlock.title)
                    .font(.custom("HelveticaNeue-Bold", size: 20))
                    .foregroundStyle(.white.opacity(0.92))
                Text(unlock.message)
                    .font(.custom("HelveticaNeue-Medium", size: 15))
                    .foregroundStyle(.white.opacity(0.7))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                Text(statusMessage)
                    .font(.custom("HelveticaNeue-Medium", size: 12))
                    .foregroundStyle(.white.opacity(0.35))
                Button(watchButtonTitle, action: watchAd)
                    .font(.custom("HelveticaNeue-Bold", size: 17))
                    .foregroundStyle(.white.opacity(watchButtonEnabled ? 0.9 : 0.45))
                    .padding(.horizontal, 28)
                    .padding(.vertical, 12)
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(.white.opacity(watchButtonEnabled ? 0.45 : 0.2), lineWidth: 1)
                    )
                    .buttonStyle(.menuClick)
                    .disabled(!watchButtonEnabled)
                Button("Go Pro", action: onGoPro)
                    .font(.custom("HelveticaNeue-Medium", size: 15))
                    .foregroundStyle(.white.opacity(0.45))
                    .buttonStyle(.menuClick)
            }
        }
        .preferredColorScheme(.dark)
        .invertedPalette(appearance.invertColors)
        .presentationDetents([.medium])
        .onAppear {
            ads.loadIfNeeded()
        }
        .alert("Ad unavailable", isPresented: $showAdError) {
            Button("Retry") { ads.loadIfNeeded() }
            Button("OK", role: .cancel) {}
        } message: {
            Text("Couldn't load a rewarded ad. Check your connection and try again.")
        }
    }

    private var statusMessage: String {
        switch ads.state {
        case .idle, .loading: "Loading ad…"
        case .ready: "Ad ready"
        case .failed: "Couldn't load ad — tap Watch ad to retry"
        }
    }

    private var watchButtonTitle: String {
        ads.state == .loading ? "Loading…" : "Watch ad"
    }

    private var watchButtonEnabled: Bool {
        ads.state == .ready || ads.state == .failed
    }

    private func watchAd() {
        if ads.state == .failed {
            ads.loadIfNeeded()
            return
        }
        guard ads.showRewardedAd(onReward: onWatched) else {
            showAdError = true
            ads.loadIfNeeded()
            return
        }
    }
}
