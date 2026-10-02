//
//  GameCenter.swift
//  Snakespeare
//
//  Career leaderboard via GameKit. Create `snakespeare.career` in App Store Connect.
//

import GameKit
import SwiftUI
import UIKit

@Observable
@MainActor
final class GameCenter {
    struct Rank: Identifiable, Sendable, Codable, Equatable {
        let id: String
        let displayName: String
        let score: Int
    }

    /// Classic, higher-is-better leaderboard in App Store Connect.
    static let careerLeaderboardID = "snakespeare.career"
    private static let cacheKey = "snakespeare.leaderboard.cache"

    private(set) var isAuthenticated = false
    private(set) var isConnecting = false
    private(set) var careerScore: Int
    private(set) var cachedRanks: [Rank]
    var notice: String?

    private var authWaiters: [CheckedContinuation<Void, Never>] = []
    private var authWasCancelled = false
    private var cachedBoard: GKLeaderboard?

    var isConnected: Bool { isAuthenticated }

    init() {
        ScoreStore.ensureCareerSeeded()
        careerScore = ScoreStore.careerScore
        cachedRanks = Self.loadCachedRanks()
    }

    func restoreSession() async {
        ScoreStore.ensureCareerSeeded()
        careerScore = ScoreStore.careerScore
        guard !PreviewHost.isActive else { return }
        await authenticate()
        async let submit: Void = submitCareerScore()
        async let refresh: Void = refreshLeaderboard()
        _ = await (submit, refresh)
    }

    func connect() async {
        guard !isConnecting else { return }
        isConnecting = true
        defer { isConnecting = false }
        await authenticate()
        if isAuthenticated {
            async let submit: Void = submitCareerScore()
            async let refresh: Void = refreshLeaderboard()
            _ = await (submit, refresh)
        } else if !authWasCancelled, notice == nil {
            notice = "Turn on Game Center in Settings to join the leaderboard."
        }
    }

    func addCareerPoints(_ points: Int) {
        ScoreStore.addCareerPoints(points)
        careerScore = ScoreStore.careerScore
        guard points > 0 else { return }
        Task { await submitCareerScore() }
    }

    func submitCareerScore() async {
        careerScore = ScoreStore.careerScore
        guard isAuthenticated else { return }
        do {
            try await GKLeaderboard.submitScore(
                careerScore,
                context: 0,
                player: GKLocalPlayer.local,
                leaderboardIDs: [Self.careerLeaderboardID]
            )
        } catch {
            #if DEBUG
            print("Snakespeare: Game Center score submit failed: \(error)")
            #endif
        }
    }

    func refreshLeaderboard() async {
        guard isAuthenticated else { return }
        let fetched = await fetchLeaderboard()
        guard !fetched.isEmpty else { return }
        cachedRanks = fetched
        Self.persistCachedRanks(fetched)
    }

    func fetchLeaderboard() async -> [Rank] {
        guard isAuthenticated else { return cachedRanks }
        do {
            if cachedBoard == nil {
                cachedBoard = try await GKLeaderboard.loadLeaderboards(IDs: [Self.careerLeaderboardID]).first
            }
            guard let board = cachedBoard else { return cachedRanks }
            let (_, entries, _) = try await board.loadEntries(
                for: .global,
                timeScope: .allTime,
                range: NSRange(location: 1, length: 100)
            )
            return entries.map { entry in
                Rank(
                    id: Self.playerID(entry.player),
                    displayName: Self.publicName(entry.player.displayName),
                    score: Int(entry.score)
                )
            }
        } catch {
            #if DEBUG
            print("Snakespeare: Game Center leaderboard fetch failed: \(error)")
            #endif
            return cachedRanks
        }
    }

    private static func loadCachedRanks() -> [Rank] {
        guard let data = UserDefaults.standard.data(forKey: cacheKey),
              let ranks = try? JSONDecoder().decode([Rank].self, from: data) else {
            return []
        }
        return ranks
    }

    private static func persistCachedRanks(_ ranks: [Rank]) {
        guard let data = try? JSONEncoder().encode(ranks) else { return }
        UserDefaults.standard.set(data, forKey: cacheKey)
    }

    func localPlayerID() -> String {
        Self.playerID(GKLocalPlayer.local)
    }

    private func authenticate() async {
        guard !PreviewHost.isActive else { return }
        if GKLocalPlayer.local.isAuthenticated {
            isAuthenticated = true
            return
        }
        await withCheckedContinuation { continuation in
            authWaiters.append(continuation)
            GKLocalPlayer.local.authenticateHandler = { [weak self] viewController, error in
                Task { @MainActor in
                    guard let self else { return }
                    if let viewController {
                        Self.present(viewController)
                        return
                    }
                    self.isAuthenticated = GKLocalPlayer.local.isAuthenticated
                    self.authWasCancelled = false
                    if let error, !self.isAuthenticated {
                        if Self.isCancel(error) {
                            self.authWasCancelled = true
                        } else {
                            self.notice = "Couldn’t connect to Game Center."
                        }
                    }
                    self.resumeAuthWaiters()
                }
            }
        }
    }

    private func resumeAuthWaiters() {
        let waiters = authWaiters
        authWaiters = []
        waiters.forEach { $0.resume() }
    }

    private static func isCancel(_ error: Error) -> Bool {
        let ns = error as NSError
        return ns.domain == GKErrorDomain && ns.code == GKError.Code.cancelled.rawValue
    }

    private static func playerID(_ player: GKPlayer) -> String {
        let team = player.teamPlayerID
        if !team.isEmpty, team != "unknownPlayerID" { return team }
        let game = player.gamePlayerID
        if !game.isEmpty, game != "unknownPlayerID" { return game }
        return player.displayName
    }

    private static func publicName(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "player" }
        return String(trimmed.prefix(24))
    }

    private static func present(_ controller: UIViewController) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.first { $0.activationState == .foregroundActive }?.windows.first { $0.isKeyWindow }
            ?? scenes.flatMap(\.windows).first { $0.isKeyWindow }
            ?? scenes.flatMap(\.windows).first
        var presenter = window?.rootViewController
        while let shown = presenter?.presentedViewController {
            presenter = shown
        }
        presenter?.present(controller, animated: true)
    }
}

struct ScoreMenuColumn: View {
    var onBack: () -> Void

    @Environment(GameCenter.self) private var gameCenter
    @Environment(AppAppearance.self) private var appearance
    @State private var rows: [GameCenter.Rank] = []

    private let minRowHeight: CGFloat = 52

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("leaderboard")
                .font(.custom("HelveticaNeue", size: 34))
                .foregroundStyle(appearance.ink)
                .accessibilityAddTraits(.isHeader)

            table
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            menuItem("back", action: onBack)
        }
        .padding(.horizontal, 24)
        .padding(.top, 54)
        .padding(.bottom, 40 + PauseMenuOverlay.windowBottomSafeArea)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            ZStack {
                appearance.canvas
                    .ignoresSafeArea()
                StartScreenGrid()
                    .ignoresSafeArea()
            }
        }
        .onAppear {
            rows = mergeLocalPlayer(into: gameCenter.cachedRanks)
        }
        .task {
            if !gameCenter.isConnected {
                await gameCenter.connect()
            } else {
                await load()
            }
        }
        .onChange(of: gameCenter.isConnected) { _, _ in
            Task { await load() }
        }
        .onChange(of: gameCenter.cachedRanks) { _, cached in
            rows = mergeLocalPlayer(into: cached)
        }
        .onChange(of: gameCenter.careerScore) { _, _ in
            rows = mergeLocalPlayer(into: rows.isEmpty ? gameCenter.cachedRanks : rows)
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
                        .fill(appearance.ink)
                        .frame(width: 0.5, height: contentHeight)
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
                    .foregroundStyle(appearance.ink)
                    .accessibilityLabel("\(row.displayName), \(row.score)")
                } else {
                    Color.clear
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Rectangle()
                .fill(appearance.ink)
                .frame(height: 1)
        }
    }

    private func menuItem(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.custom("HelveticaNeue", size: 34))
            .foregroundStyle(appearance.ink)
            .buttonStyle(.menuClick)
            .accessibilityLabel(title)
    }

    private func load() async {
        rows = mergeLocalPlayer(into: gameCenter.cachedRanks)
        async let submit: Void = gameCenter.submitCareerScore()
        async let refresh: Void = gameCenter.refreshLeaderboard()
        _ = await (submit, refresh)
        rows = mergeLocalPlayer(into: gameCenter.cachedRanks)
    }

    private func mergeLocalPlayer(into fetched: [GameCenter.Rank]) -> [GameCenter.Rank] {
        let localID = gameCenter.isConnected ? gameCenter.localPlayerID() : Self.localPlayerID
        var others = fetched.filter { $0.id != localID && $0.id != Self.localPlayerID }
        others.sort {
            if $0.score != $1.score { return $0.score > $1.score }
            return $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
        }
        let mine = GameCenter.Rank(
            id: localID,
            displayName: "you",
            score: gameCenter.careerScore
        )
        return [mine] + others
    }

    private static let localPlayerID = "local"
}
