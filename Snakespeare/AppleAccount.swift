//
//  AppleAccount.swift
//  Snakespeare
//

import AuthenticationServices
import CloudKit
import Foundation
import SwiftUI
import UIKit

/// Sign in with Apple session plus CloudKit career sync.
@Observable
@MainActor
final class AppleAccount {
    private(set) var userID: String?
    private(set) var displayName: String
    private(set) var careerScore: Int
    private(set) var isConnecting = false
    var notice: String?

    var isConnected: Bool { userID != nil }

    private let signIn = AppleSignInCoordinator()
    private var revokeTask: Task<Void, Never>?
    private static let userIDKey = "snakespeare.apple.userID"
    private static let nameKey = "snakespeare.apple.displayName"
    private static let fallbackName = "Apple ID"

    init() {
        let storedID = UserDefaults.standard.string(forKey: Self.userIDKey)
        userID = storedID
        displayName = UserDefaults.standard.string(forKey: Self.nameKey) ?? Self.fallbackName
        ScoreStore.ensureCareerSeeded()
        careerScore = ScoreStore.careerScore
        listenForRevocation()
    }

    func restoreSession() async {
        ScoreStore.ensureCareerSeeded()
        careerScore = ScoreStore.careerScore
        guard let id = UserDefaults.standard.string(forKey: Self.userIDKey) else {
            userID = nil
            return
        }
        do {
            let state = try await ASAuthorizationAppleIDProvider().credentialState(forUserID: id)
            switch state {
            case .authorized:
                userID = id
                displayName = UserDefaults.standard.string(forKey: Self.nameKey) ?? Self.fallbackName
                await mergeCareerFromCloud()
            case .revoked, .notFound:
                clearAppleSession()
            default:
                userID = id
            }
        } catch {
            userID = id
        }
    }

    func connect() async {
        guard !isConnecting else { return }
        isConnecting = true
        defer { isConnecting = false }
        do {
            let credential = try await signIn.perform()
            persist(credential)
            await mergeCareerFromCloud()
        } catch let error as ASAuthorizationError where error.code == .canceled || error.code == .unknown {
            return
        } catch {
            notice = "Couldn’t connect to Apple."
        }
    }

    func signOut() {
        clearAppleSession()
    }

    func addCareerPoints(_ points: Int) {
        ScoreStore.addCareerPoints(points)
        careerScore = ScoreStore.careerScore
        guard isConnected, points > 0, let userID else { return }
        Task { await pushAddedPoints(points, appleUserID: userID) }
    }

    private func persist(_ credential: ASAuthorizationAppleIDCredential) {
        let id = credential.user
        userID = id
        UserDefaults.standard.set(id, forKey: Self.userIDKey)

        if let formatted = Self.formattedName(credential.fullName), !formatted.isEmpty {
            displayName = formatted
            UserDefaults.standard.set(formatted, forKey: Self.nameKey)
        } else if UserDefaults.standard.string(forKey: Self.nameKey) == nil {
            displayName = Self.fallbackName
        }
    }

    private func listenForRevocation() {
        guard revokeTask == nil else { return }
        revokeTask = Task { [weak self] in
            let revoked = ASAuthorizationAppleIDProvider.credentialRevokedNotification
            for await _ in NotificationCenter.default.notifications(named: revoked) {
                self?.clearAppleSession()
            }
        }
    }

    private func clearAppleSession() {
        userID = nil
        displayName = Self.fallbackName
        UserDefaults.standard.removeObject(forKey: Self.userIDKey)
        UserDefaults.standard.removeObject(forKey: Self.nameKey)
    }

    private func mergeCareerFromCloud() async {
        guard let userID else { return }
        do {
            let status = try await CareerCloud.accountStatus()
            guard status == .available else {
                notice = "Sign into iCloud on this device to keep score across devices."
                return
            }
            let cloud = try await CareerCloud.fetchScore(appleUserID: userID) ?? 0
            let local = ScoreStore.careerScore
            let unsynced = max(0, local - ScoreStore.lastPushedCareerScore)
            let merged = cloud + unsynced
            ScoreStore.replaceCareerScore(merged)
            careerScore = merged
            let saved = try await CareerCloud.replaceScore(merged, appleUserID: userID)
            ScoreStore.setLastPushedCareerScore(saved)
            careerScore = saved
        } catch {
            notice = "Couldn’t sync score with iCloud."
        }
    }

    private func pushAddedPoints(_ points: Int, appleUserID: String) async {
        do {
            let saved = try await CareerCloud.addPoints(points, appleUserID: appleUserID)
            ScoreStore.replaceCareerScore(max(ScoreStore.careerScore, saved))
            ScoreStore.setLastPushedCareerScore(saved)
            careerScore = ScoreStore.careerScore
        } catch {
            #if DEBUG
            print("Snakespeare: career CloudKit push failed: \(error)")
            #endif
        }
    }

    private static func formattedName(_ components: PersonNameComponents?) -> String? {
        guard let components else { return nil }
        let given = components.givenName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let family = components.familyName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !given.isEmpty || !family.isEmpty else { return nil }
        let formatted = PersonNameComponentsFormatter.localizedString(from: components, style: .default)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return formatted.isEmpty ? nil : formatted
    }
}

@MainActor
private final class AppleSignInCoordinator: NSObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    private var continuation: CheckedContinuation<ASAuthorizationAppleIDCredential, Error>?
    private var controller: ASAuthorizationController?

    func perform() async throws -> ASAuthorizationAppleIDCredential {
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = [.fullName]
        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate = self
        controller.presentationContextProvider = self
        self.controller = controller
        return try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            controller.performRequests()
        }
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        let continuation = self.continuation
        self.continuation = nil
        self.controller = nil
        if let credential = authorization.credential as? ASAuthorizationAppleIDCredential {
            continuation?.resume(returning: credential)
        } else {
            continuation?.resume(throwing: ASAuthorizationError(.failed))
        }
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        let continuation = self.continuation
        self.continuation = nil
        self.controller = nil
        continuation?.resume(throwing: error)
    }

    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.first { $0.activationState == .foregroundActive }?.windows.first { $0.isKeyWindow }
            ?? scenes.flatMap(\.windows).first { $0.isKeyWindow }
            ?? scenes.flatMap(\.windows).first
        return window ?? ASPresentationAnchor()
    }
}

struct ScoreMenuColumn: View {
    var onBack: () -> Void

    @Environment(AppleAccount.self) private var account

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if account.isConnected {
                Text(account.displayName)
                    .font(.custom("HelveticaNeue", size: 34))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                    .accessibilityLabel("Connected as \(account.displayName)")
            } else {
                menuItem("connect") {
                    Task { await account.connect() }
                }
                .disabled(account.isConnecting)
                .opacity(account.isConnecting ? 0.45 : 1)
            }

            Text("\(account.careerScore)")
                .font(.custom("HelveticaNeue", size: 34))
                .foregroundStyle(.white)
                .accessibilityLabel("Score \(account.careerScore)")

            if account.isConnected {
                menuItem("sign out", action: account.signOut)
            }

            menuItem("back", action: onBack)
                .padding(.top, 8)
        }
    }

    private func menuItem(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.custom("HelveticaNeue", size: 34))
            .foregroundStyle(.white)
            .buttonStyle(.menuClick)
            .accessibilityLabel(title)
    }
}
