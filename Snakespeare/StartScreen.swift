//
//  StartScreen.swift
//  Snakespeare
//

import SwiftUI

/// Launch screen shown on every app start, before a run begins.
struct StartScreen: View {
    var onPlay: (GameMode) -> Void
    var onTutorial: (GameMode) -> Void

    @Environment(ProStore.self) private var proStore
    @Environment(AppleAccount.self) private var appleAccount
    @State private var showPaywall = false
    @State private var showRestoreAlert = false
    @State private var showSettings = false
    @State private var showScore = false
    @State private var showModes = false
    @State private var tutorialMenu: TutorialMenu = .closed
    @State private var lobby = GameMusicPlayer()
    @Environment(\.scenePhase) private var scenePhase

    /// Lower ribbon. `nil` is 31% of width, clamped 72…140.
    private let marquee1FontSize: CGFloat? = nil
    /// One track above marquee 1.
    private let marquee2FontSize: CGFloat? = 150
    /// One track above marquee 2.
    private let marquee3FontSize: CGFloat? = 160
    /// One track above marquee 3.
    private let marquee4FontSize: CGFloat? = 170
    /// One track above marquee 4.
    private let marquee5FontSize: CGFloat? = 180
    /// Extra space after the ink extents. Keep small — this is what opens the visual gap.
    private let ribbonClearance: CGFloat = 0

    private var marqueePaused: Bool {
        showPaywall
            || showRestoreAlert
            || showScore
            || appleAccount.notice != nil
            || scenePhase != .active
    }

    var body: some View {
        let session = StartScreenSession(
            isPro: proStore.isPro,
            showModes: $showModes,
            showSettings: $showSettings,
            showScore: $showScore,
            tutorialMenu: $tutorialMenu,
            marqueePaused: marqueePaused,
            onPlay: onPlay,
            onTutorial: onTutorial,
            onGoPro: presentPaywall
        )

        GeometryReader { geo in
            let marquee1Size = marquee1FontSize ?? Self.defaultMarqueeFontSize(in: geo.size)
            let marquee2Size = marquee2FontSize ?? marquee1Size
            let marquee3Size = marquee3FontSize ?? marquee1Size
            let marquee4Size = marquee4FontSize ?? marquee1Size
            let marquee5Size = marquee5FontSize ?? marquee1Size

            let marquee2Offset = -Self.ribbonOffset(
                lowerSize: marquee1Size,
                upperSize: marquee2Size,
                clearance: ribbonClearance
            )
            let marquee3Offset = marquee2Offset - Self.ribbonOffset(
                lowerSize: marquee2Size,
                upperSize: marquee3Size,
                clearance: ribbonClearance
            )
            let marquee4Offset = marquee3Offset - Self.ribbonOffset(
                lowerSize: marquee3Size,
                upperSize: marquee4Size,
                clearance: ribbonClearance
            )
            let marquee5Offset = marquee4Offset - Self.ribbonOffset(
                lowerSize: marquee4Size,
                upperSize: marquee5Size,
                clearance: ribbonClearance
            )

            ZStack {
                Color.canvasBlack
                    .ignoresSafeArea()

                if session.showScore.wrappedValue {
                    ScoreMenuColumn(onBack: { session.showScore.wrappedValue = false })
                } else {
                    StartScreenGrid()
                        .ignoresSafeArea()

                    if !session.hidesStartArt {
                        CurvedTitleMarquee(
                            layers: [
                                MarqueeLayer(verticalOffset: marquee5Offset, fontSize: marquee5FontSize),
                                MarqueeLayer(verticalOffset: marquee4Offset, fontSize: marquee4FontSize),
                                MarqueeLayer(verticalOffset: marquee3Offset, fontSize: marquee3FontSize),
                                MarqueeLayer(verticalOffset: marquee2Offset, fontSize: marquee2FontSize),
                                MarqueeLayer(verticalOffset: 0, fontSize: marquee1FontSize),
                            ],
                            isPaused: session.marqueePaused
                        )
                        .ignoresSafeArea()
                    }

                    VStack {
                        Spacer()
                        StartScreenMenu(session: session)
                    }
                }
            }
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .onAppear {
            lobby.playLobby()
        }
        .onDisappear {
            lobby.stopLobby()
        }
        .onChange(of: scenePhase) { _, phase in
            // Preview canvas is rarely `.active`, so pausing here would mute the lobby immediately.
            guard !PreviewHost.isActive else { return }
            if phase == .active {
                lobby.playLobby()
            } else {
                lobby.pauseLobby()
            }
        }
        .task {
            ScoreStore.ensureCareerSeeded()
            if PreviewHost.isActive {
                GameMusicPlayer.prewarm()
                lobby.playLobby()
                return
            }
            WordLexicon.prewarm()
            GameMusicPlayer.prewarm()
            lobby.playLobby()
            await proStore.refresh()
        }
        .proPaywall(isPresented: $showPaywall)
        .alert("Purchases", isPresented: $showRestoreAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(proStore.restoreMessage ?? "")
        }
        .alert("Account", isPresented: accountNoticePresented) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(appleAccount.notice ?? "")
        }
    }

    private var accountNoticePresented: Binding<Bool> {
        Binding(
            get: { appleAccount.notice != nil },
            set: { if !$0 { appleAccount.notice = nil } }
        )
    }

    private func presentPaywall() {
        guard proStore.isConfigured else {
            proStore.presentNotice("Add your RevenueCat API key in RevenueCatConfig.swift.")
            showRestoreAlert = true
            return
        }
        showPaywall = true
    }

    private static func defaultMarqueeFontSize(in size: CGSize) -> CGFloat {
        max(min(size.width * 0.31, 140), 72)
    }

    private static func ribbonOffset(lowerSize: CGFloat, upperSize: CGFloat, clearance: CGFloat) -> CGFloat {
        0.40 * lowerSize + 0.42 * upperSize + clearance
    }
}

#Preview("Start") {
    StartScreen(onPlay: { _ in }, onTutorial: { _ in })
        .environment(ProStore())
        .environment(DailyProgress())
        .environment(SnakeSpeedSettings())
        .environment(AppAppearance())
        .environment(AppleAccount())
        .preferredColorScheme(.dark)
}
