//
//  AdsConsent.swift
//  Snakespeare
//

import GoogleMobileAds
import UserMessagingPlatform

/// Google UMP: GDPR form first, then AdMob. No form outside the published targeting.
@Observable
@MainActor
final class AdsConsent {
    static let shared = AdsConsent()

    private(set) var isPrivacyOptionsRequired = false
    private var didGather = false

    var canRequestAds: Bool {
        ConsentInformation.shared.canRequestAds
    }

    func gatherThenStartAds() async {
        guard !PreviewHost.isActive, !didGather else { return }
        didGather = true

        let parameters = RequestParameters()
        #if DEBUG
        let debug = DebugSettings()
        // Simulator is a test device. Forces the GDPR form so you can check it locally.
        debug.geography = .EEA
        parameters.debugSettings = debug
        #endif

        do {
            try await ConsentInformation.shared.requestConsentInfoUpdate(with: parameters)
        } catch {
            #if DEBUG
            print("Snakespeare: consent info update failed: \(error)")
            #endif
        }

        refreshPrivacyOptions()
        AdMobConfig.startIfAllowed()

        do {
            try await ConsentForm.loadAndPresentIfRequired(from: nil)
        } catch {
            #if DEBUG
            print("Snakespeare: consent form failed: \(error)")
            #endif
        }

        refreshPrivacyOptions()
        AdMobConfig.startIfAllowed()
    }

    func presentPrivacyOptions() async {
        do {
            try await ConsentForm.presentPrivacyOptionsForm(from: nil)
        } catch {
            #if DEBUG
            print("Snakespeare: privacy options failed: \(error)")
            #endif
        }
        refreshPrivacyOptions()
        AdMobConfig.startIfAllowed()
    }

    private func refreshPrivacyOptions() {
        isPrivacyOptionsRequired = ConsentInformation.shared.privacyOptionsRequirementStatus == .required
    }
}
