//
//  ProPaywall.swift
//  Snakespeare
//

import RevenueCat
import RevenueCatUI
import SwiftUI

extension View {
    /// RevenueCat paywall; dismisses as soon as a purchase or restore finishes so Pro UI can update.
    func proPaywall(isPresented: Binding<Bool>) -> some View {
        modifier(ProPaywallModifier(isPresented: isPresented))
    }
}

private struct ProPaywallModifier: ViewModifier {
    @Binding var isPresented: Bool
    @Environment(ProStore.self) private var proStore
    @Environment(AppAppearance.self) private var appearance

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $isPresented, onDismiss: {
                Task { await proStore.refresh() }
            }) {
                PaywallView(displayCloseButton: true)
                    .onPurchaseCompleted { customerInfo in
                        proStore.apply(customerInfo)
                        isPresented = false
                    }
                    .onRestoreCompleted { customerInfo in
                        proStore.apply(customerInfo)
                        isPresented = false
                    }
                    .onRequestedDismissal {
                        isPresented = false
                    }
                    .preferredColorScheme(.dark)
                    .invertedPalette(appearance.invertColors)
            }
    }
}
