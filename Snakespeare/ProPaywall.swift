//
//  ProPaywall.swift
//  Snakespeare
//

import RevenueCat
import RevenueCatUI
import SwiftUI

extension View {
    /// RevenueCat paywall for new subscribers, or Customer Center so Pro users can manage/cancel.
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
                ProAccessSheet(isPresented: $isPresented)
                    .preferredColorScheme(.dark)
                    .invertedPalette(appearance.invertColors)
            }
    }
}

/// Freezes paywall vs manage on first appear so a just-finished purchase does not swap the sheet.
private struct ProAccessSheet: View {
    @Binding var isPresented: Bool
    @Environment(ProStore.self) private var proStore
    @State private var manageExisting: Bool?

    var body: some View {
        let manage = manageExisting ?? proStore.showsProManagement
        Group {
            if manage {
                CustomerCenterView()
                    .onCustomerCenterRestoreCompleted { customerInfo in
                        proStore.apply(customerInfo)
                    }
                    .onCustomerCenterManagementOptionSelected { action in
                        if action is CustomerCenterManagementOption.Cancel {
                            Task { await proStore.refresh() }
                        }
                    }
            } else {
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
            }
        }
        .onAppear {
            if manageExisting == nil {
                manageExisting = proStore.showsProManagement
            }
        }
        .onChange(of: proStore.showsProManagement) { _, managing in
            guard manageExisting == true, !managing else { return }
            manageExisting = false
            isPresented = false
        }
    }
}
