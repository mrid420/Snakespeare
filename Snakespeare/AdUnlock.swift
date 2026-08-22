//
//  AdUnlock.swift
//  Snakespeare
//

import SwiftUI

enum AdUnlock: String, Identifiable {
    case extraHints
    case letterHints
    case extraPurges

    var id: String { rawValue }

    var title: String {
        switch self {
        case .extraHints: "3 more hints"
        case .letterHints: "Letter hints"
        case .extraPurges: "3 more purges"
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
        }
    }
}

struct AdUnlockSheet: View {
    let unlock: AdUnlock
    var onWatched: () -> Void
    var onGoPro: () -> Void

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 18) {
                Text(unlock.title)
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.92))
                Text(unlock.message)
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.7))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                Text("Ad placeholder")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.35))
                Button("Watch ad", action: onWatched)
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(.horizontal, 28)
                    .padding(.vertical, 12)
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(.white.opacity(0.45), lineWidth: 1)
                    )
                    .buttonStyle(.plain)
                Button("Go Pro", action: onGoPro)
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.45))
                    .buttonStyle(.plain)
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.medium])
    }
}
