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
                await resolveDisplayNameIfNeeded()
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
            await resolveDisplayNameIfNeeded()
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

        if let formatted = CareerCloud.formattedPersonName(credential.fullName) {
            applyDisplayName(formatted)
        } else if let stored = UserDefaults.standard.string(forKey: Self.nameKey), !Self.isPlaceholder(stored) {
            displayName = stored
        } else {
            displayName = Self.fallbackName
        }
    }

    private func resolveDisplayNameIfNeeded() async {
        guard isConnected, Self.isPlaceholder(displayName) else { return }
        if let icloud = await CareerCloud.fetchICloudDisplayName() {
            applyDisplayName(icloud)
        }
    }

    private func applyDisplayName(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !Self.isPlaceholder(trimmed) else { return }
        displayName = trimmed
        UserDefaults.standard.set(trimmed, forKey: Self.nameKey)
    }

    private static func isPlaceholder(_ name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return true }
        let compact = trimmed.filter { !$0.isWhitespace }
        return compact.compare("AppleID", options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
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
            await publishLeaderboard(score: saved, appleUserID: userID)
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
            await publishLeaderboard(score: saved, appleUserID: appleUserID)
        } catch {
            #if DEBUG
            print("Snakespeare: career CloudKit push failed: \(error)")
            #endif
        }
    }

    /// Pushes the signed-in player's total so the public board stays current.
    func publishLeaderboardIfNeeded() async {
        guard let userID else { return }
        await publishLeaderboard(score: careerScore, appleUserID: userID)
    }

    private func publishLeaderboard(score: Int, appleUserID: String) async {
        do {
            try await CareerCloud.publishLeaderboard(
                score: score,
                appleUserID: appleUserID,
                displayName: displayName
            )
        } catch {
            #if DEBUG
            print("Snakespeare: leaderboard CloudKit push failed: \(error)")
            #endif
        }
    }

}

@MainActor
private final class AppleSignInCoordinator: NSObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    private var continuation: CheckedContinuation<ASAuthorizationAppleIDCredential, Error>?
    private var controller: ASAuthorizationController?

    func perform() async throws -> ASAuthorizationAppleIDCredential {
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = [.fullName, .email]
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
    @State private var rows: [CareerCloud.Rank] = []

    private let minRowHeight: CGFloat = 52

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("leaderboard")
                .font(.custom("HelveticaNeue", size: 34))
                .foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)

            table
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            if account.isConnected {
                menuItem("log off", action: account.signOut)
            } else {
                menuItem("connect") {
                    Task { await account.connect() }
                }
                .disabled(account.isConnecting)
                .opacity(account.isConnecting ? 0.45 : 1)
            }

            menuItem("back", action: onBack)
        }
        .padding(.horizontal, 24)
        .padding(.top, 54)
        .padding(.bottom, 40 + PauseMenuOverlay.windowBottomSafeArea)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            ZStack {
                Color.canvasBlack
                    .ignoresSafeArea()
                StartScreenGrid()
                    .ignoresSafeArea()
            }
        }
        .task {
            await load()
        }
        .onChange(of: account.isConnected) { _, _ in
            Task { await load() }
        }
        .onChange(of: account.careerScore) { _, _ in
            rows = mergeLocalPlayer(into: rows)
        }
    }

    private var table: some View {
        GeometryReader { geo in
            let fitted = max(Int(geo.size.height / minRowHeight), 1)
            let slotHeight = geo.size.height / CGFloat(fitted)
            let slotCount = max(fitted, rows.count)
            let contentHeight = slotHeight * CGFloat(slotCount)

            ScrollView(showsIndicators: false) {
                ZStack(alignment: .top) {
                    VStack(spacing: 0) {
                        ForEach(0..<slotCount, id: \.self) { index in
                            slot(index: index)
                                .frame(height: slotHeight)
                        }
                    }

                    Rectangle()
                        .fill(Color.white)
                        .frame(width: 1, height: contentHeight)
                        .frame(maxWidth: .infinity)
                        .allowsHitTesting(false)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Leaderboard")
    }

    @ViewBuilder
    private func slot(index: Int) -> some View {
        VStack(spacing: 0) {
            Group {
                if index < rows.count {
                    let row = rows[index]
                    HStack(spacing: 0) {
                        Text(row.displayName)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                            .padding(.horizontal, 12)
                            .lineLimit(1)
                            .minimumScaleFactor(0.55)
                        Text("\(row.score)")
                            .monospacedDigit()
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                            .padding(.horizontal, 12)
                    }
                    .font(.custom("HelveticaNeue", size: 26))
                    .foregroundStyle(.white)
                    .accessibilityLabel("\(row.displayName), \(row.score)")
                } else {
                    Color.clear
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Rectangle()
                .fill(Color.white)
                .frame(height: 1)
        }
    }

    private func menuItem(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.custom("HelveticaNeue", size: 34))
            .foregroundStyle(.white)
            .buttonStyle(.menuClick)
            .accessibilityLabel(title)
    }

    private func load() async {
        rows = mergeLocalPlayer(into: [])
        await account.publishLeaderboardIfNeeded()
        let fetched: [CareerCloud.Rank]
        do {
            let status = try await CareerCloud.accountStatus()
            if status == .available {
                fetched = try await CareerCloud.fetchLeaderboard()
            } else {
                fetched = []
            }
        } catch {
            fetched = []
        }
        rows = mergeLocalPlayer(into: fetched)
    }

    private func mergeLocalPlayer(into fetched: [CareerCloud.Rank]) -> [CareerCloud.Rank] {
        let localID = account.userID ?? Self.localPlayerID
        let localName = account.isConnected ? account.displayName : "you"
        var others = fetched.filter { $0.id != localID && $0.id != Self.localPlayerID }
        others.sort {
            if $0.score != $1.score { return $0.score > $1.score }
            return $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
        }
        let mine = CareerCloud.Rank(
            id: localID,
            displayName: localName,
            score: account.careerScore
        )
        return [mine] + others
    }

    private static let localPlayerID = "local"
}
