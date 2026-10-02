//
//  WordSnakeView.swift
//  Snakespeare
//

import SwiftUI
import UIKit

struct WordSnakeView: View {
    @State private var engine: WordSnakeEngine
    @State private var scoreTracker: RunScoreTracker
    @State private var runScoreSaved = false
    @State private var music = GameMusicPlayer()
    @State private var visibleHint: String?
    @State private var hintTask: Task<Void, Never>?
    /// Text clues used this run. Past `TierRules.textHintsPerGame`, further taps reveal letters.
    @State private var hintsUsedThisRun = 0
    @State private var purgesUsedThisRun = 0
    @State private var extraHintsUnlocked = false
    @State private var letterHintsUnlocked = false
    @State private var extraPurgesUnlocked = false
    @State private var extraTimeAttackHintsUnlocked = false
    @State private var timeAttackContinuesUsed = 0
    @State private var isPaused = false
    @State private var showScoreboard = false
    /// When the live clue should drop. Frozen into `hintRemaining` while paused.
    @State private var hintDeadline: Date?
    @State private var hintRemaining: TimeInterval?
    @State private var pendingAd: AdUnlock?
    @State private var showPaywall = false
    @State private var brakeMusicTask: Task<Void, Never>?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(ProStore.self) private var proStore
    @Environment(GameCenter.self) private var gameCenter
    @Environment(DailyProgress.self) private var daily
    @Environment(SnakeSpeedSettings.self) private var speedSettings
    @Environment(AppAppearance.self) private var appearance

    var onHome: () -> Void
    let isTutorial: Bool

    @State private var tutorialPhase: TutorialPhase
    @State private var tutorialCalloutButtons: [TutorialHUDButton] = []
    @State private var hintIsCoach = false
    @State private var tutorialViewport: CGSize = .zero
    @State private var tutorialOnscreenFloaterOrder: [Int] = []
    @State private var tutorialRevealedFloaterCount = 0
    @State private var tutorialRevealAllFloaters = false
    @State private var tutorialGridVisible = false
    @State private var tutorialHeadGlow: CGFloat = 0
    @State private var tutorialHeadOpacity: CGFloat = 1
    @State private var purgeStrobePulse: CGFloat = 1
    @State private var isPurgeStrobing = false
    @State private var purgeStrobeTask: Task<Void, Never>?
    @State private var tutorialEatCoachTask: Task<Void, Never>?
    /// 0 at rest (half opacity), 1 while a correct Daily pickup is lighting the score.
    @State private var scorePulse: CGFloat = 0
    @State private var scorePulseTask: Task<Void, Never>?
    @State private var winFlashOpacity: CGFloat = 0
    @State private var winFlashPlayed = false
    @State private var winFlashTask: Task<Void, Never>?
    /// Daily loss: the top word stays starred until this field is tapped.
    @State private var revealedDailySpoiler = false
    private let letterPopTimes = LetterPopTimes()
    /// White hit, then the rest of the second peels off to the win screen.
    private static let winFlashHit: TimeInterval = 0.12
    private static let winFlashReveal: TimeInterval = 0.88

    private enum TutorialPhase: Equatable {
        case welcome
        case riddle
        case hud
        case callouts
        case brakeHint
        case field
        case head
        case arrows
        case playing
    }

    private static let tutorialGuideCoach = "Slide thy finger to guide thy snake"
    private static let tutorialEatCoach = "Eat the correct letters"
    private static let tutorialPurgeCoach = "Eat a correct to purge the incorrect"
    private static let tutorialTimeAttackPurgeCoach = "purge incorrect letters"
    private static let tutorialClassicSelfCoach = "Don't touch yourself"
    private static let tutorialClassicEdgeCoach = "Don't touch the boundaries"
    private static let tutorialClassicCoachCycleCount = 3
    private static let tutorialClassicCoachHold: TimeInterval = 4

    private var tutorialRiddle: String {
        switch engine.mode {
        case .timeAttack:
            "Time waits for none. Three words, sixty seconds, go."
        case .classic:
            "No words to spell here.\nTouch not thyself, nor the edge of this world."
        case .dailyWord:
            "Each day brings a fresh riddle. Solve it well"
        }
    }

    private var isTimeAttackTutorial: Bool {
        isTutorial && engine.mode == .timeAttack
    }

    private var isClassicTutorial: Bool {
        isTutorial && engine.mode == .classic
    }

    private var tutorialBannerText: String? {
        visibleHint
    }

    init(
        mode: GameMode = .dailyWord,
        startingWord: [Character],
        isTutorial: Bool = false,
        onHome: @escaping () -> Void = {}
    ) {
        _engine = State(initialValue: WordSnakeEngine(mode: mode, word: mode == .dailyWord ? startingWord : nil, isTutorial: isTutorial))
        _scoreTracker = State(initialValue: RunScoreTracker(wordLength: mode == .dailyWord ? startingWord.count : 0))
        self.isTutorial = isTutorial
        _tutorialPhase = State(initialValue: isTutorial ? .welcome : .playing)
        _tutorialRevealAllFloaters = State(initialValue: !isTutorial)
        _tutorialGridVisible = State(initialValue: !isTutorial)
        _tutorialHeadOpacity = State(initialValue: isTutorial ? 0 : 1)
        self.onHome = onHome
    }

    private var tutorialIntroActive: Bool {
        isTutorial && tutorialPhase != .playing
    }

    private var tutorialHoldsWorld: Bool {
        guard isTutorial else { return false }
        if engine.mode == .dailyWord {
            switch tutorialPhase {
            case .head, .arrows, .playing: return false
            default: return true
            }
        }
        if engine.mode == .classic {
            switch tutorialPhase {
            case .field, .head, .arrows, .playing: return false
            default: return true
            }
        }
        return tutorialPhase != .playing
    }

    private var tutorialShowsHUD: Bool {
        guard isTutorial else { return true }
        switch tutorialPhase {
        case .welcome, .riddle: return false
        default: return true
        }
    }

    private var tutorialShowsSlots: Bool {
        guard isTutorial else { return true }
        switch tutorialPhase {
        case .field, .head, .arrows, .playing: return true
        default: return false
        }
    }

    private var tutorialShowsPlayfield: Bool {
        guard isTutorial else { return true }
        switch tutorialPhase {
        case .field, .head, .arrows, .playing: return true
        default: return false
        }
    }

    private var tutorialShowsGrid: Bool {
        !isTutorial || tutorialGridVisible
    }

    private var tutorialShowsSnake: Bool {
        guard isTutorial else { return true }
        switch tutorialPhase {
        case .head, .arrows, .playing: return true
        default: return false
        }
    }

    private var tutorialSteeringLocked: Bool {
        isPaused || (isTutorial && tutorialPhase != .arrows && tutorialPhase != .playing)
    }

    private var tutorialHUDLit: Bool {
        isTutorial && tutorialShowsHUD
    }

    /// Slow bloom on the starting letter while the steer coach is up (Daily S, Time Attack C, Classic head).
    private func tutorialGuideHeadGlow(at date: Date) -> CGFloat {
        guard tutorialPhase == .arrows else { return tutorialHeadGlow }
        let period: TimeInterval = 2.2
        let wave = (sin(date.timeIntervalSinceReferenceDate * 2 * .pi / period) + 1) * 0.5
        return 0.28 + CGFloat(wave) * 0.72
    }

    /// Score label is 20% smaller than the previous HUD size (0.8 × 0.8 of the body font).
    private var scoreFontSize: CGFloat {
        engine.font.pointSize * 0.64
    }

    /// Wall-clock seconds a clue stays up. Text clues also slow the world and music.
    private let hintHold: TimeInterval = 4
    /// Simulation rate while a text clue is showing — about a fifth of cruise.
    private let hintWorldRate: CGFloat = 0.2
    /// AVAudioPlayer’s floor; pitch drops with it so the track kneels with the snake.
    private let hintMusicRate: Float = 0.5
    /// AVAudioPlayer’s ceiling; pitch rises with a boost the same way a hint drags it down.
    private let boostMusicRate: Float = 2
    /// Shared inset so top corners line up with bottom corners.
    private let cornerInset: CGFloat = 10
    private let cornerTop: CGFloat = 54
    private let cornerBottom: CGFloat = 28
    /// Glyph size inside every corner control — keep them visually matched.
    private let cornerIconSize: CGFloat = 22
    private let cornerHitSize: CGFloat = 44

    private var isPlaying: Bool {
        !engine.isDead && !engine.hasWon && !engine.isTimeUp
    }

    var body: some View {
        runStack
            .background(appearance.canvas)
            .animation(.easeOut(duration: 0.2), value: engine.isDead)
            .animation(.easeOut(duration: 0.2), value: engine.isTimeUp)
            .ignoresSafeArea()
            .statusBarHidden()
            .persistentSystemOverlays(.hidden)
            .onAppear {
                music.playEffect(.gameStart)
                music.play()
            }
            .onDisappear {
                endHint()
                brakeMusicTask?.cancel()
                tutorialEatCoachTask?.cancel()
                purgeStrobeTask?.cancel()
                scorePulseTask?.cancel()
                winFlashTask?.cancel()
                music.stop()
            }
            .onChange(of: isPlaying) { _, playing in
                if playing {
                    music.play()
                } else if engine.isDead {
                    enterDeathSlowdown()
                } else if engine.hasWon {
                    enterWinSpeedup()
                } else {
                    endHint()
                    brakeMusicTask?.cancel()
                    music.pause()
                }
            }
            .onChange(of: scenePhase) { _, phase in
                guard !PreviewHost.isActive else { return }
                if phase == .active {
                    Task { await proStore.refresh() }
                    if engine.isDead {
                        music.resume()
                        music.setPlaybackRate(hintMusicRate)
                    } else if engine.hasWon {
                        music.resume()
                        music.setPlaybackRate(boostMusicRate)
                    } else if isPlaying, !isPaused {
                        music.resume()
                    }
                } else {
                    music.pause()
                    persistDailyScore(didWin: engine.hasWon)
                    if isPlaying, !tutorialIntroActive {
                        setPaused(true)
                    }
                }
            }
            .sheet(item: $pendingAd) { unlock in
                AdUnlockSheet(
                    unlock: unlock,
                    onWatched: { grant(unlock) },
                    onGoPro: {
                        pendingAd = nil
                        Task { @MainActor in
                            showPaywall = true
                        }
                    }
                )
            }
            .task {
                guard !PreviewHost.isActive else { return }
                await proStore.refresh()
            }
            .proPaywall(isPresented: $showPaywall)
            .onAppear {
                applyPlayCruiseSpeed()
                wireScoreTracking()
            }
            .onChange(of: speedSettings.daily) { _, _ in applyPlayCruiseSpeed() }
            .onChange(of: speedSettings.classic) { _, _ in applyPlayCruiseSpeed() }
            .onChange(of: speedSettings.timeAttack) { _, _ in applyPlayCruiseSpeed() }
            .task {
                await runTutorialCinematic()
            }
            .onChange(of: engine.hasWon) { _, won in
                if won {
                    playWinReveal()
                    finishRunIfNeeded(didWin: true)
                }
            }
            .onChange(of: engine.isDead) { _, dead in
                if dead {
                    if !OverlayDebug.pinLossMenu {
                        music.playEffect(.die)
                    }
                    if continueOfferTitle == nil { finishRunIfNeeded(didWin: false) }
                }
            }
            .onChange(of: engine.isTimeUp) { _, up in
                if up, continueOfferTitle == nil { finishRunIfNeeded(didWin: false) }
            }
    }

    private var runStack: some View {
        ZStack {
            TimelineView(.animation(paused: isPaused)) { timeline in
                GeometryReader { geo in
                    Canvas { context, size in
                        if !isPaused, !tutorialHoldsWorld {
                            engine.advance(to: timeline.date.timeIntervalSinceReferenceDate)
                        }

                    var world = context
                    world.translateBy(x: -engine.cameraOrigin.x, y: -engine.cameraOrigin.y)
                    let arena = CGRect(
                        x: engine.worldCenter.x - engine.worldRadius,
                        y: engine.worldCenter.y - engine.worldRadius,
                        width: engine.worldRadius * 2,
                        height: engine.worldRadius * 2
                    )
                    if tutorialShowsPlayfield {
                        if tutorialShowsGrid {
                            var dots = world
                            dots.clip(to: Path(ellipseIn: arena))
                            PlayfieldRenderer.drawGrid(
                                in: dots,
                                camera: engine.cameraOrigin,
                                viewport: size,
                                worldCenter: engine.worldCenter,
                                worldRadius: engine.worldRadius,
                                ink: appearance.ink
                            )
                        }
                        PlayfieldRenderer.drawWorldBounds(in: world, arena: arena, ink: appearance.ink)
                        PlayfieldRenderer.drawFloaters(
                            in: world,
                            camera: engine.cameraOrigin,
                            viewport: size,
                            floaters: engine.floaters,
                            fontName: engine.font.fontName,
                            ink: appearance.ink,
                            scaleForIndex: { letterPopTimes.scale(for: $0, now: timeline.date.timeIntervalSinceReferenceDate) },
                            isVisible: { index in
                                guard isTutorial, !tutorialRevealAllFloaters else { return true }
                                return tutorialOnscreenFloaterOrder.prefix(tutorialRevealedFloaterCount).contains(index)
                            }
                        )
                    }
                    if engine.hasWon {
                        PlayfieldRenderer.drawFireworks(
                            engine.fireworkCubes,
                            in: world,
                            camera: engine.cameraOrigin,
                            viewport: size,
                            ink: appearance.ink
                        )
                    }
                    if tutorialShowsSnake {
                        PlayfieldRenderer.drawGlyphs(
                            engine.glyphs,
                            in: world,
                            camera: engine.cameraOrigin,
                            viewport: size,
                            font: engine.font,
                            ink: appearance.ink,
                            headGlow: tutorialGuideHeadGlow(at: timeline.date),
                            headOpacity: tutorialHeadOpacity
                        )
                    }
                    }
                    .onAppear {
                        tutorialViewport = geo.size
                        engine.configure(size: geo.size)
                    }
                    .onChange(of: geo.size) { _, size in
                        tutorialViewport = size
                        engine.configure(size: size)
                    }
                }
            }

            // UIKit joystick on top — reliable light-touch steering on real devices.
            TouchControlOverlay(
                isGameOver: engine.isDead || engine.hasWon || engine.isTimeUp,
                isPaused: tutorialSteeringLocked,
                onSteer: { engine.desiredHeading = $0 },
                onBrake: { requestBrake() },
                onPlayTouch: {
                    if visibleHint != nil, !hintIsCoach { endHint() }
                },
                onDragBegan: {
                    if tutorialPhase == .arrows {
                        beginTutorialPlay()
                    }
                }
            )
            .allowsHitTesting(true)

            VStack {
                if !engine.hasWon {
                    if engine.mode == .classic, !isTutorial || tutorialShowsSlots {
                        classicProgressBar
                            .frame(height: cornerHitSize)
                            .allowsHitTesting(false)
                            .opacity(tutorialShowsSlots ? 1 : 0)
                    } else if engine.mode != .timeAttack, tutorialShowsSlots, !showsDailyLossSpoiler {
                        progressBoard
                            .frame(height: cornerHitSize)
                            .allowsHitTesting(false)
                            .opacity(tutorialShowsSlots ? 1 : 0)
                    }
                }
                if let tutorialBannerText {
                    Text(tutorialBannerText)
                        .font(.custom("HelveticaNeue-Medium", size: 13))
                        .foregroundStyle(appearance.ink.opacity(0.9))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(appearance.canvas)
                        )
                        .padding(.horizontal, 20)
                        .padding(.top, engine.mode == .timeAttack ? cornerHitSize : 0)
                        .allowsHitTesting(false)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                        .zIndex(8)
                }
                Spacer()
                    .allowsHitTesting(false)
            }
            .padding(.top, cornerTop)
            .animation(.easeOut(duration: 0.9), value: tutorialBannerText)
            .animation(.easeOut(duration: 0.45), value: tutorialShowsSlots)

            VStack {
                HStack(spacing: 0) {
                    boostButton
                    Spacer(minLength: 0)
                    if engine.mode == .timeAttack, !engine.hasWon {
                        TimelineView(.animation(paused: isPaused || tutorialHoldsWorld)) { _ in
                            timeAttackTimeBar
                        }
                        .frame(height: cornerHitSize)
                        .allowsHitTesting(false)
                    }
                    Spacer(minLength: 0)
                    hintButton
                }
                Spacer()
                    .allowsHitTesting(false)
                ZStack {
                    if engine.mode == .timeAttack {
                        timeAttackWordBar
                            .allowsHitTesting(false)
                    } else if engine.mode != .classic {
                        scoreLabel
                            .opacity(engine.isDead ? 0 : 1)
                            .animation(.easeOut(duration: 0.35), value: engine.isDead)
                    }
                    HStack(spacing: 0) {
                        pauseButton
                        Spacer(minLength: 0)
                        purgeButton
                    }
                }
            }
            .padding(.horizontal, cornerInset)
            .padding(.top, cornerTop)
            .padding(.bottom, cornerBottom)
            .opacity(tutorialShowsHUD && !engine.hasWon ? 1 : 0)
            .scaleEffect(tutorialShowsHUD && !engine.hasWon ? 1 : 0.86)
            .animation(.easeOut(duration: 0.5), value: tutorialShowsHUD)
            .allowsHitTesting(tutorialShowsHUD)

            if isTutorial, tutorialPhase == .welcome || tutorialPhase == .riddle {
                TutorialTitleCard(
                    showWelcome: true,
                    showRiddle: tutorialPhase == .riddle,
                    riddle: tutorialRiddle
                )
                .transition(.opacity)
                .zIndex(6)
            }

            if isTutorial, (tutorialPhase == .callouts || tutorialPhase == .brakeHint), !tutorialCalloutButtons.isEmpty {
                TutorialButtonCalloutOverlay(
                    buttons: tutorialCalloutButtons,
                    cornerInset: cornerInset,
                    cornerTop: cornerTop,
                    cornerBottom: cornerBottom,
                    cornerHitSize: cornerHitSize
                )
                .zIndex(5)
            }

            if isTutorial, tutorialPhase == .brakeHint {
                TutorialCenterPrompt(text: "Double tap to brake")
                    .zIndex(5)
            }

            if isPaused, isPlaying {
                pauseOverlay
            }

            if !isPlaying {
                gameOverOverlay
                    .transaction { $0.animation = nil }
                    .allowsHitTesting(displayedWinFlash < 0.2)
            }

            if showsDailyLossSpoiler {
                VStack(spacing: 8) {
                    dailyLossWordField
                    Spacer()
                        .allowsHitTesting(false)
                }
                .padding(.top, cornerTop)
                .zIndex(21)
            }

            if displayedWinFlash > 0 {
                appearance.ink
                    .ignoresSafeArea()
                    .opacity(displayedWinFlash)
                    .allowsHitTesting(false)
                    .zIndex(20)
            }
        }
    }

    private var showsDailyLossSpoiler: Bool {
        engine.mode == .dailyWord && engine.isDead && !engine.hasWon
    }

    /// Daily loss: asterisks with no boxes, tap once to show the word.
    private var dailyLossWordField: some View {
        let letters = engine.word
        return Button {
            guard !revealedDailySpoiler else { return }
            revealedDailySpoiler = true
        } label: {
            VStack(spacing: 8) {
                Text(revealedDailySpoiler ? String(letters) : String(repeating: "*", count: letters.count))
                    .font(.custom("HelveticaNeue-Medium", size: 19))
                    .foregroundStyle(appearance.ink)
                    .kerning(revealedDailySpoiler ? 1 : 8)
                if !revealedDailySpoiler {
                    Text("Tap to reveal the word")
                        .font(.custom("HelveticaNeue-Medium", size: 13))
                        .foregroundStyle(appearance.ink)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(appearance.canvas)
                        )
                        .padding(.horizontal, 20)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(!revealedDailySpoiler)
        .accessibilityLabel(revealedDailySpoiler ? String(letters) : "Hidden word")
        .accessibilityHint(revealedDailySpoiler ? "" : "Reveals the daily word")
    }

    /// Wordle-style slots: a collected letter lights up the block it belongs to, wherever that is.
    private var progressBoard: some View {
        HStack(spacing: 5) {
            ForEach(Array(engine.displayedLetters.enumerated()), id: \.offset) { index, character in
                let isFound = engine.mode == .timeAttack || engine.revealedSlots.contains(index)
                Text(isFound ? String(character) : " ")
                    .font(.custom("HelveticaNeue-Bold", size: 15))
                    .foregroundStyle(appearance.ink.opacity(isFound ? 0.95 : 0.3))
                    .frame(width: 20, height: 26)
                    .background(
                        RoundedRectangle(cornerRadius: 5)
                            .stroke(appearance.ink.opacity(isFound ? 0.5 : 0.16), lineWidth: 1)
                    )
            }
        }
        .animation(.easeOut(duration: 0.18), value: engine.revealedSlots)
        .animation(.easeOut(duration: 0.18), value: engine.displayedLetters)
    }

    private var timeAttackClock: String {
        let total = max(engine.timeRemainingSeconds, 0)
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private var purgeButton: some View {
        Button(action: {
            music.playEffect(.purge)
            requestPurge()
        }) {
            cornerIcon("puke")
        }
        .buttonStyle(.menuClick)
        .disabled(!purgeButtonEnabled)
        .opacity(purgeButtonOpacity)
        .animation(.easeInOut(duration: 0.35), value: purgeStrobePulse)
        .accessibilityLabel("Purge")
    }

    private var purgeButtonOpacity: CGFloat {
        if isPurgeStrobing { return purgeStrobePulse }
        if tutorialHUDLit { return 1 }
        return purgeButtonEnabled ? 1 : 0.28
    }

    private var hintButton: some View {
        Button(action: {
            showHint()
        }) {
            cornerIcon(hintIconOn ? "hint on" : "hint off")
                .animation(nil, value: hintIconOn)
        }
        .buttonStyle(.menuClick)
        .disabled(!hintButtonEnabled)
        .opacity(hintButtonLit ? 1 : 0.28)
        .accessibilityLabel("Hint")
    }

    private var hintButtonLit: Bool {
        if engine.mode == .classic { return false }
        return hintButtonEnabled || (visibleHint != nil && !hintIsCoach)
    }

    private var hintIconOn: Bool {
        if engine.mode == .classic { return false }
        return visibleHint != nil && !hintIsCoach
    }

    private var scoreLabel: some View {
        let type = Text("\(displayedScore)")
            .font(.custom("HelveticaNeue-Bold", size: scoreFontSize))
            .monospacedDigit()
            .contentTransition(.numericText())
        return Button(action: openScoreboard) {
            ZStack {
                type
                    .foregroundStyle(appearance.ink)
                    .blur(radius: 12)
                    .opacity(scorePulse * 0.55)
                type
                    .foregroundStyle(appearance.ink)
                    .blur(radius: 5)
                    .opacity(scorePulse * 0.85)
                type
                    .foregroundStyle(appearance.ink)
                    .opacity(0.5 + 0.5 * scorePulse)
            }
        }
        .buttonStyle(.plain)
        .disabled(isTutorial || engine.isDead || engine.hasWon)
        .animation(.easeOut(duration: 0.2), value: displayedScore)
        .accessibilityLabel("Score \(displayedScore)")
        .accessibilityHint("Opens leaderboard")
    }

    private var timeAttackTimeBar: some View {
        hudBar(fill: min(max(engine.timeRemainingProgress, 0), 1))
            .accessibilityLabel("Time remaining \(timeAttackClock)")
    }

    private var timeAttackWordBar: some View {
        let filled = min(engine.wordsScored.count, engine.wordGoal)
        let slots = max(engine.wordGoal, 1)
        let gap: CGFloat = 2
        let slotWidth = (Self.hudBarWidth - gap * CGFloat(slots - 1)) / CGFloat(slots)
        return HStack(spacing: gap) {
            ForEach(0..<slots, id: \.self) { index in
                ZStack {
                    Rectangle()
                        .fill(appearance.ink.opacity(0.16))
                    Rectangle()
                        .fill(appearance.ink.opacity(0.86))
                        .opacity(index < filled ? 1 : 0)
                }
                .frame(width: slotWidth, height: Self.hudBarHeight)
            }
        }
        .frame(width: Self.hudBarWidth, height: Self.hudBarHeight)
        .animation(.easeOut(duration: 0.22), value: filled)
        .accessibilityLabel("\(filled) of \(slots) words")
    }

    private var classicProgressBar: some View {
        hudBar(fill: min(max(engine.classicCollectionProgress, 0), 1))
            .animation(.easeOut(duration: 0.22), value: engine.classicCollectionProgress)
            .accessibilityLabel("Classic progress")
            .accessibilityValue("\(Int((min(max(engine.classicCollectionProgress, 0), 1) * 100).rounded())) percent")
    }

    private static let hudBarWidth: CGFloat = 168
    private static let hudBarHeight: CGFloat = 8

    private func hudBar(fill: CGFloat) -> some View {
        ZStack(alignment: .leading) {
            Rectangle()
                .fill(appearance.ink.opacity(0.16))
            Rectangle()
                .fill(appearance.ink.opacity(0.86))
                .frame(width: Self.hudBarWidth * fill)
        }
        .frame(width: Self.hudBarWidth, height: Self.hudBarHeight)
    }

    private func applyPlayCruiseSpeed() {
        engine.applyPlayCruiseSpeed(speedSettings.speed(for: engine.mode))
    }

    private var displayedScore: Int {
        if isTutorial { return 0 }
        let run = scoreTracker.score(didWin: engine.hasWon, mode: engine.mode)
        if engine.mode == .dailyWord {
            return daily.displayedScore(runScore: run)
        }
        return run
    }

    private var continueOfferTitle: String? {
        guard !isTutorial, !engine.hasWon else { return nil }
        if engine.mode == .timeAttack, engine.isTimeUp {
            guard timeAttackContinuesUsed < TierRules.timeAttackAdBonusesPerRun else { return nil }
            return "+\(Int(TierRules.timeAttackAdBonusSeconds)) seconds"
        }
        if engine.mode == .classic, engine.isDead {
            return "continue"
        }
        return nil
    }

    private var continueAction: (() -> Void)? {
        guard continueOfferTitle != nil else { return nil }
        return { requestContinue() }
    }

    private var pauseOverlay: some View {
        PauseMenuOverlay(
            showsSettings: appearance.settingsMenuPresented,
            showsScore: showScoreboard,
            playMode: engine.mode,
            isTutorial: isTutorial,
            onResume: {
                appearance.settingsMenuPresented = false
                showScoreboard = false
                setPaused(false)
            },
            onHome: goHome,
            onScore: { showScoreboard = true },
            onScoreBack: { showScoreboard = false },
            onSettings: { appearance.settingsMenuPresented = true },
            onSettingsBack: { appearance.settingsMenuPresented = false }
        )
        .transition(.identity)
        .zIndex(10)
    }

    private var gameOverOverlay: some View {
        GameOverOverlay(
            epitaph: engine.epitaph,
            didWin: engine.hasWon,
            winTitle: engine.mode == .classic ? "Cleared" : "Solved",
            score: displayedScore,
            continueTitle: continueOfferTitle,
            onContinue: continueAction,
            onPlayAgain: requestNextRun,
            onHome: goHome,
            onSettings: { appearance.settingsMenuPresented = true },
            showsSettings: appearance.settingsMenuPresented,
            playMode: engine.mode,
            isTutorial: isTutorial,
            onSettingsBack: { appearance.settingsMenuPresented = false },
            onShare: shareGameOverCard
        )
        .zIndex(10)
    }

    /// Covers the win screen on the same frame `hasWon` flips, before `onChange` runs.
    private var displayedWinFlash: CGFloat {
        guard !OverlayDebug.pinWinMenu else { return 0 }
        if engine.hasWon, !winFlashPlayed { return 1 }
        return winFlashOpacity
    }

    private func playWinReveal() {
        guard !OverlayDebug.pinWinMenu else { return }
        music.playEffect(.win)
        winFlashTask?.cancel()
        var hit = Transaction()
        hit.disablesAnimations = true
        withTransaction(hit) {
            winFlashOpacity = 1
            winFlashPlayed = true
        }
        winFlashTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(Self.winFlashHit * 1_000_000_000))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: Self.winFlashReveal)) {
                winFlashOpacity = 0
            }
        }
    }

    private var pauseButton: some View {
        Button(action: {
            if !isPaused {
                music.playEffect(.pause)
            }
            togglePause()
        }) {
            cornerIcon(isPaused ? "play" : "pause")
        }
        .buttonStyle(.menuClick)
        .disabled((!isPlaying && !isPaused) || tutorialIntroActive)
        .opacity(tutorialHUDLit || isPlaying || isPaused ? 1 : 0.28)
        .accessibilityLabel(isPaused ? "Resume" : "Pause")
    }

    private var boostButton: some View {
        Button(action: requestBoost) {
            cornerIcon("boost", rotation: 90)
        }
        .buttonStyle(.menuClick)
        .disabled(!boostButtonEnabled)
        .opacity(tutorialHUDLit || boostButtonEnabled ? 1 : 0.28)
        .accessibilityLabel("Boost")
    }

    private func cornerIcon(_ name: String, rotation: Double = 0) -> some View {
        Image(name)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .foregroundStyle(appearance.ink)
            .frame(width: cornerIconSize, height: cornerIconSize)
            // Pause’s artwork sits smaller in its viewBox; pull play/boost down to that ink size.
            .scaleEffect(cornerIconOpticalScale(for: name))
            .rotationEffect(.degrees(rotation))
            .frame(width: cornerHitSize, height: cornerHitSize)
            .contentShape(Rectangle())
            .background(Color.white.opacity(0.001))
    }

    /// Play and boost SVGs fill more of their 24×24 box than pause; scale them to the same ink size.
    private func cornerIconOpticalScale(for name: String) -> CGFloat {
        switch name {
        case "play": return 0.62
        case "boost": return 0.58
        default: return 1
        }
    }

    private var textHintCap: Int {
        proStore.isPro || extraHintsUnlocked ? TierRules.textHintsPerGame : TierRules.freeTextHints
    }

    private var letterHintsAllowed: Bool {
        proStore.isPro || letterHintsUnlocked
    }

    private var purgeCap: Int {
        proStore.isPro || extraPurgesUnlocked ? TierRules.purgesPerGame : TierRules.freePurges
    }

    private var purgeButtonEnabled: Bool {
        guard isPlaying, !isPaused, !tutorialIntroActive, engine.canPurge else { return false }
        if engine.mode == .classic { return false }
        if isTutorial || engine.mode == .timeAttack { return true }
        if purgesUsedThisRun < purgeCap { return true }
        return !proStore.isPro && !extraPurgesUnlocked && purgesUsedThisRun < TierRules.purgesPerGame
    }

    private var hintButtonEnabled: Bool {
        guard isPlaying, !isPaused, !tutorialIntroActive else { return false }
        if engine.mode == .classic { return false }
        if isTutorial {
            return visibleHint == nil || hintIsCoach
        }
        guard visibleHint == nil else { return false }
        if engine.mode == .timeAttack { return true }
        if hintsUsedThisRun < TierRules.textHintsPerGame { return true }
        if letterHintsAllowed {
            return engine.revealedSlots.count < engine.word.count
        }
        return !letterHintsUnlocked
    }

    private var boostButtonEnabled: Bool {
        isPlaying && !isPaused && !tutorialIntroActive && engine.canBoost
    }

    private func requestBoost() {
        guard isPlaying, !isPaused, !tutorialIntroActive else { return }
        guard engine.tryBoost() else { return }
        music.setPlaybackRate(boostMusicRate)
        brakeMusicTask?.cancel()
        brakeMusicTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            brakeMusicTask = nil
            syncMusicRate()
        }
    }

    private func requestBrake() {
        guard isPlaying, !isPaused, !tutorialIntroActive else { return }
        guard engine.tryBrake() else { return }
        music.setPlaybackRate(hintMusicRate)
        brakeMusicTask?.cancel()
        brakeMusicTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            brakeMusicTask = nil
            syncMusicRate()
        }
    }

    private var isShowingTextHint: Bool {
        visibleHint != nil && !hintIsCoach && (
            engine.mode == .timeAttack || hintsUsedThisRun <= TierRules.textHintsPerGame
        )
    }

    private func syncMusicRate() {
        guard isPlaying, !isPaused else { return }
        if isShowingTextHint || engine.isBraking {
            music.setPlaybackRate(hintMusicRate)
        } else if engine.isBoosting {
            music.setPlaybackRate(boostMusicRate)
        } else {
            music.setPlaybackRate(1)
        }
    }

    private func requestPurge() {
        guard engine.mode != .classic else { return }
        guard isPlaying, !tutorialIntroActive, engine.canPurge else { return }
        if !isTutorial, engine.mode != .timeAttack, purgesUsedThisRun >= purgeCap {
            if !proStore.isPro, !extraPurgesUnlocked {
                presentAdUnlock(.extraPurges)
            }
            return
        }
        if engine.tryPurge() {
            if isTutorial, engine.mode != .timeAttack {
                tutorialEatCoachTask?.cancel()
                withAnimation(.easeOut(duration: 0.6)) {
                    visibleHint = nil
                    hintIsCoach = false
                }
            }
            if !isTutorial, engine.mode != .timeAttack {
                purgesUsedThisRun += 1
                scoreTracker.recordPurge()
            }
        }
    }

    private func requestNextRun() {
        finishRunIfNeeded(didWin: engine.hasWon)
        endHint()
        isPaused = false
        showScoreboard = false
        if !isTutorial {
            daily.rollIfNeeded()
        }
        beginNextRun()
    }

    private func goHome() {
        appearance.settingsMenuPresented = false
        showScoreboard = false
        finishRunIfNeeded(didWin: engine.hasWon)
        endHint()
        brakeMusicTask?.cancel()
        brakeMusicTask = nil
        tutorialEatCoachTask?.cancel()
        music.stop()
        onHome()
    }

    private func beginNextRun() {
        endHint()
        brakeMusicTask?.cancel()
        brakeMusicTask = nil
        isPaused = false
        appearance.settingsMenuPresented = false
        showScoreboard = false
        hintsUsedThisRun = 0
        purgesUsedThisRun = 0
        extraHintsUnlocked = false
        letterHintsUnlocked = false
        extraPurgesUnlocked = false
        extraTimeAttackHintsUnlocked = false
        timeAttackContinuesUsed = 0
        runScoreSaved = false
        scorePulseTask?.cancel()
        scorePulseTask = nil
        scorePulse = 0
        winFlashTask?.cancel()
        winFlashTask = nil
        winFlashOpacity = 0
        winFlashPlayed = false
        revealedDailySpoiler = false
        letterPopTimes.reset()
        if isTutorial {
            switch engine.mode {
            case .timeAttack:
                engine.reset(to: nil, mode: .timeAttack)
            case .classic:
                engine.reset(to: nil, mode: .classic)
            case .dailyWord:
                engine.reset(to: Array("snakespeare"), mode: .dailyWord)
            }
            scoreTracker.reset(wordLength: engine.word.count)
            tutorialPhase = .playing
            tutorialRevealAllFloaters = true
            tutorialRevealedFloaterCount = 0
            tutorialGridVisible = true
            tutorialHeadGlow = 0
            tutorialHeadOpacity = 1
            tutorialCalloutButtons = []
            purgeStrobePulse = 1
            tutorialEatCoachTask?.cancel()
        } else if engine.mode == .timeAttack {
            engine.reset(to: nil, mode: .timeAttack)
            scoreTracker.reset(wordLength: 0)
        } else if engine.mode == .classic {
            engine.reset(to: nil, mode: .classic)
            scoreTracker.reset(wordLength: 0)
        } else {
            engine.reset(to: daily.todaysWord)
            scoreTracker.reset(wordLength: engine.word.count)
        }
        if OverlayDebug.pinWinMenu {
            engine.reset(to: Array("snakespeare"), mode: .dailyWord)
            engine.pinVictoryParadeForPreview()
            scoreTracker.reset(wordLength: engine.word.count)
        }
        if OverlayDebug.pinLossMenu {
            engine.reset(to: Array("snakespeare"), mode: .dailyWord)
            engine.pinDefeatForPreview()
            scoreTracker.reset(wordLength: engine.word.count)
        }
        wireScoreTracking()
        music.resetEatCycle()
        music.playEffect(.gameStart)
        music.play()
    }

    private func wireScoreTracking() {
        engine.onLetterSwallowed = { isCorrect in
            // Swallow runs inside Canvas/`advance`. Hop off the render pass or @State
            // (the coach banner) is dropped and the player sees nothing.
            if isTutorial {
                Task { @MainActor in
                    handleTutorialLetter(isCorrect: isCorrect)
                }
                return
            }
            guard engine.mode == .dailyWord else { return }
            let before = displayedScore
            scoreTracker.recordLetter(isCorrect: isCorrect)
            if isCorrect, displayedScore > before {
                Task { @MainActor in
                    pulseScoreHighlight()
                }
            }
        }
        engine.onWordScored = { word in
            if isTutorial { return }
            if engine.mode == .timeAttack {
                scoreTracker.recordWord(word)
            }
        }
        engine.onLetterEaten = { [music] in
            music.playEat(classic: engine.mode == .classic)
        }
        engine.onFireworkBurst = { [music] in
            if OverlayDebug.pinWinMenu { return }
            music.playEffect(.winFireworks)
        }
    }

    @MainActor
    private func handleTutorialLetter(isCorrect: Bool) {
        if isClassicTutorial { return }
        if isTimeAttackTutorial {
            if !isCorrect {
                strobePurgeButton()
            }
            return
        }
        if isCorrect {
            if visibleHint == Self.tutorialPurgeCoach {
                tutorialEatCoachTask?.cancel()
                withAnimation(.easeOut(duration: 0.6)) {
                    visibleHint = nil
                    hintIsCoach = false
                }
            }
            return
        }
        tutorialEatCoachTask?.cancel()
        showTutorialCoach(Self.tutorialPurgeCoach)
        strobePurgeButton()
    }

    private func finishRunIfNeeded(didWin: Bool) {
        guard !OverlayDebug.pinWinMenu, !OverlayDebug.pinLossMenu else { return }
        if isTutorial { return }
        if engine.mode == .dailyWord {
            persistDailyScore(didWin: didWin)
            return
        }
        guard !runScoreSaved else { return }
        runScoreSaved = true
        let finalScore = scoreTracker.score(didWin: didWin, mode: engine.mode)
        gameCenter.addCareerPoints(finalScore)
        let label: String
        switch engine.mode {
        case .timeAttack:
            label = engine.wordsScored.isEmpty ? "time-attack" : engine.wordsScored.joined(separator: ",")
        case .classic:
            label = "classic"
        case .dailyWord:
            label = String(engine.word)
        }
        ScoreStore.save(word: label, score: finalScore, didWin: didWin)
    }

    /// Best-so-far for the personal day. Safe to call repeatedly; career only gains the increase.
    private func persistDailyScore(didWin: Bool) {
        guard !OverlayDebug.pinWinMenu, !OverlayDebug.pinLossMenu else { return }
        guard !isTutorial, engine.mode == .dailyWord else { return }
        let run = scoreTracker.score(didWin: didWin, mode: .dailyWord)
        let wasLocked = daily.isScoreLocked
        let delta = daily.applyAttempt(score: run, didWin: didWin)
        if delta > 0 {
            gameCenter.addCareerPoints(delta)
        }
        if !wasLocked, delta > 0 || didWin {
            ScoreStore.save(word: String(engine.word), score: daily.todaysScore, didWin: didWin)
        }
    }

    /// Always the complete epitaph, even if the on-screen line is still typing.
    private func shareGameOverCard() {
        let epitaph = engine.epitaph
            ?? (engine.hasWon
                ? (engine.mode == .classic ? "Cleared" : "Solved")
                : "Game Over")
        let image = GameOverShareCard.image(
            engine: engine,
            score: displayedScore,
            epitaph: epitaph,
            appearance: appearance
        )
        ShareSheet.presentRun(score: displayedScore, image: image)
    }

    private func togglePause() {
        guard !tutorialIntroActive else { return }
        setPaused(!isPaused)
    }

    private func openScoreboard() {
        guard !isTutorial, !engine.isDead, !engine.hasWon else { return }
        showScoreboard = true
        setPaused(true)
    }

    private func setPaused(_ paused: Bool) {
        guard paused != isPaused else { return }
        guard isPlaying || isPaused else { return }

        let now = Date().timeIntervalSinceReferenceDate
        if paused {
            freezeHintClock()
            engine.desiredHeading = nil
            engine.absorbIdle(until: now)
            music.pause()
            isPaused = true
        } else {
            engine.absorbIdle(until: now)
            isPaused = false
            appearance.settingsMenuPresented = false
            showScoreboard = false
            if isPlaying {
                music.resume()
                syncMusicRate()
            }
            resumeHintClock()
        }
    }

    private func freezeHintClock() {
        guard visibleHint != nil, !hintIsCoach else { return }
        hintTask?.cancel()
        hintTask = nil
        if let hintDeadline {
            hintRemaining = max(hintDeadline.timeIntervalSinceNow, 0)
        } else if hintRemaining == nil {
            hintRemaining = hintHold
        }
        hintDeadline = nil
    }

    private func resumeHintClock() {
        guard visibleHint != nil, !hintIsCoach else { return }
        let remaining = max(hintRemaining ?? hintHold, 0)
        hintRemaining = remaining
        hintDeadline = Date().addingTimeInterval(remaining)
        hintTask?.cancel()
        hintTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(remaining))
            guard !Task.isCancelled else { return }
            endHint()
        }
    }

    private func presentAdUnlock(_ unlock: AdUnlock) {
        guard !isTutorial else { return }
        setPaused(true)
        pendingAd = unlock
    }

    private func grant(_ unlock: AdUnlock) {
        pendingAd = nil
        switch unlock {
        case .extraHints:
            extraHintsUnlocked = true
            showHint()
        case .letterHints:
            letterHintsUnlocked = true
            showHint()
        case .extraPurges:
            extraPurgesUnlocked = true
            requestPurge()
        case .extraTimeAttackHints:
            extraTimeAttackHintsUnlocked = true
            setPaused(false)
            showHint()
        case .extraTime:
            timeAttackContinuesUsed += 1
            resumeAfterContinue(extraTime: TierRules.timeAttackAdBonusSeconds)
        case .classicRevive:
            resumeAfterContinue()
        }
    }

    private func requestContinue() {
        guard continueOfferTitle != nil else { return }
        let unlock: AdUnlock = engine.mode == .timeAttack ? .extraTime : .classicRevive
        if proStore.isPro {
            grant(unlock)
        } else {
            presentAdUnlock(unlock)
        }
    }

    private func resumeAfterContinue(extraTime: TimeInterval = 0) {
        engine.continueRun(extraTime: extraTime)
        isPaused = false
        showScoreboard = false
        runScoreSaved = false
        music.play()
        syncMusicRate()
    }

    private func showHint() {
        guard isPlaying, !tutorialIntroActive else { return }
        if engine.mode == .timeAttack {
            showTimeAttackHint()
            return
        }
        if !isTutorial {
            guard visibleHint == nil else { return }
        }

        if isTutorial {
            guard engine.mode == .dailyWord else { return }
            showTutorialHint()
            return
        }

        guard visibleHint == nil else { return }

        let isTextHint: Bool
        if hintsUsedThisRun < TierRules.textHintsPerGame {
            if hintsUsedThisRun >= textHintCap {
                presentAdUnlock(.extraHints)
                return
            }
            visibleHint = WordHints.shared.clue(for: engine.word, at: hintsUsedThisRun)
            isTextHint = true
        } else if letterHintsAllowed {
            guard let letter = engine.revealNextLetterFromHint() else { return }
            visibleHint = String(letter)
            isTextHint = false
        } else {
            presentAdUnlock(.letterHints)
            return
        }
        hintsUsedThisRun += 1
        scoreTracker.recordHint()

        if isTextHint {
            beginTimedHint()
        } else {
            hintRemaining = hintHold
            hintDeadline = Date().addingTimeInterval(hintHold)
            hintTask?.cancel()
            if isPaused {
                freezeHintClock()
            } else {
                hintTask = Task { @MainActor in
                    try? await Task.sleep(for: .seconds(hintHold))
                    guard !Task.isCancelled else { return }
                    endHint()
                }
            }
        }
    }

    private func showTimeAttackHint() {
        if isTutorial {
            guard visibleHint == nil || hintIsCoach else { return }
        } else {
            guard visibleHint == nil else { return }
            let freeHintsLeft = proStore.isPro
                || extraTimeAttackHintsUnlocked
                || hintsUsedThisRun < TierRules.freeTimeAttackHints
            if !freeHintsLeft {
                presentAdUnlock(.extraTimeAttackHints)
                return
            }
        }
        let line: String
        if engine.timeAttackTutorialNeedsPurge {
            line = Self.tutorialTimeAttackPurgeCoach
        } else if let hint = engine.timeAttackTutorialHintLine {
            line = hint
        } else {
            return
        }
        if !isTutorial {
            hintsUsedThisRun += 1
            scoreTracker.recordHint()
        }
        visibleHint = line
        hintIsCoach = false
        beginTimedHint()
    }

    /// Slow-mo + banner hold, same clock Daily uses for text clues.
    private func beginTimedHint() {
        engine.timeScale = hintWorldRate
        music.setPlaybackRate(hintMusicRate)
        hintRemaining = hintHold
        hintDeadline = Date().addingTimeInterval(hintHold)
        hintTask?.cancel()
        if isPaused {
            freezeHintClock()
        } else {
            hintTask = Task { @MainActor in
                try? await Task.sleep(for: .seconds(hintHold))
                guard !Task.isCancelled else { return }
                endHint()
            }
        }
    }

    private func enterDeathSlowdown() {
        hintTask?.cancel()
        hintTask = nil
        hintDeadline = nil
        hintRemaining = nil
        visibleHint = nil
        hintIsCoach = false
        brakeMusicTask?.cancel()
        brakeMusicTask = nil
        engine.timeScale = hintWorldRate
        music.setPlaybackRate(hintMusicRate)
        music.resume()
    }

    /// Same rate bump as a boost (AVAudioPlayer’s 2× ceiling); bed keeps playing under the win sting.
    private func enterWinSpeedup() {
        hintTask?.cancel()
        hintTask = nil
        hintDeadline = nil
        hintRemaining = nil
        visibleHint = nil
        hintIsCoach = false
        brakeMusicTask?.cancel()
        brakeMusicTask = nil
        engine.timeScale = 1
        music.setPlaybackRate(boostMusicRate)
        music.resume()
    }

    private func endHint() {
        hintTask?.cancel()
        hintTask = nil
        hintDeadline = nil
        hintRemaining = nil
        visibleHint = nil
        hintIsCoach = false
        if !engine.isDead {
            engine.timeScale = 1
        }
        if isPlaying, !isPaused {
            syncMusicRate()
        }
        if isTutorial, isPlaying, tutorialPhase == .arrows {
            hintIsCoach = true
            visibleHint = Self.tutorialGuideCoach
        }
    }

    private func showTutorialHint() {
        tutorialEatCoachTask?.cancel()
        hintIsCoach = false
        visibleHint = "Name of the Game"
        beginTimedHint()
    }

    private func showTutorialCoach(_ message: String) {
        tutorialEatCoachTask?.cancel()
        hintTask?.cancel()
        hintTask = nil
        hintDeadline = nil
        hintRemaining = nil
        engine.timeScale = 1
        if isPlaying, !isPaused {
            syncMusicRate()
        }
        hintIsCoach = true
        withAnimation(.easeInOut(duration: 0.35)) {
            visibleHint = message
        }
    }

    @MainActor
    private func runTutorialCinematic() async {
        guard isTutorial, tutorialPhase == .welcome else { return }
        for _ in 0..<40 {
            if !engine.floaters.isEmpty, tutorialViewport.width > 0 { break }
            try? await Task.sleep(for: .milliseconds(50))
            if Task.isCancelled { return }
        }

        let titleHold: TimeInterval = (engine.mode == .classic || engine.mode == .timeAttack) ? 3 : 2
        try? await Task.sleep(for: .seconds(titleHold))
        if Task.isCancelled { return }
        tutorialPhase = .riddle

        try? await Task.sleep(for: .seconds(titleHold))
        if Task.isCancelled { return }
        tutorialPhase = .hud

        try? await Task.sleep(for: .seconds(0.7))
        if Task.isCancelled { return }
        tutorialPhase = .callouts
        tutorialCalloutButtons = []
        for button in TutorialHUDButton.allCases {
            tutorialCalloutButtons.append(button)
            try? await Task.sleep(for: .seconds(1.2))
            if Task.isCancelled { return }
        }

        tutorialPhase = .brakeHint
        try? await Task.sleep(for: .seconds(2))
        if Task.isCancelled { return }

        tutorialPhase = .field
        if engine.mode == .classic {
            tutorialRevealAllFloaters = true
            tutorialGridVisible = true
        } else {
            tutorialOnscreenFloaterOrder = onscreenFloaterOrder()
            tutorialRevealedFloaterCount = 0
            tutorialRevealAllFloaters = false
            tutorialGridVisible = false
            letterPopTimes.reset()
            let popCount = tutorialOnscreenFloaterOrder.count
            for index in 0..<popCount {
                tutorialRevealedFloaterCount = index + 1
                try? await Task.sleep(for: .milliseconds(55))
                if Task.isCancelled { return }
            }
            tutorialRevealAllFloaters = true
            tutorialGridVisible = true
        }

        tutorialPhase = .head
        tutorialHeadGlow = 0
        tutorialHeadOpacity = 0
        withAnimation(.easeInOut(duration: 0.4)) {
            tutorialHeadGlow = 1
            tutorialHeadOpacity = 1
        }
        try? await Task.sleep(for: .seconds(0.4))
        if Task.isCancelled { return }
        withAnimation(.easeInOut(duration: 0.45)) {
            tutorialHeadGlow = 0
        }
        try? await Task.sleep(for: .seconds(0.5))
        if Task.isCancelled { return }

        tutorialPhase = .arrows
        showTutorialCoach(Self.tutorialGuideCoach)
    }

    private func onscreenFloaterOrder() -> [Int] {
        let viewport = tutorialViewport
        guard viewport.width > 0, viewport.height > 0 else { return [] }
        let visible = CGRect(origin: engine.cameraOrigin, size: viewport).insetBy(dx: -40, dy: -40)
        let center = CGPoint(
            x: engine.cameraOrigin.x + viewport.width / 2,
            y: engine.cameraOrigin.y + viewport.height / 2
        )
        return engine.floaters.indices.filter { index in
            let floater = engine.floaters[index]
            return !floater.isCollected && visible.contains(floater.position)
        }
        .sorted { left, right in
            let a = engine.floaters[left].position
            let b = engine.floaters[right].position
            let da = hypot(a.x - center.x, a.y - center.y)
            let db = hypot(b.x - center.x, b.y - center.y)
            return da < db
        }
    }

    private func pulseScoreHighlight() {
        scorePulseTask?.cancel()
        withAnimation(.easeOut(duration: 0.12)) {
            scorePulse = 1
        }
        scorePulseTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(420))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.55)) {
                scorePulse = 0
            }
        }
    }

    private func strobePurgeButton() {
        purgeStrobeTask?.cancel()
        isPurgeStrobing = true
        purgeStrobePulse = 1
        purgeStrobeTask = Task { @MainActor in
            let deadline = Date().addingTimeInterval(2)
            while Date() < deadline {
                withAnimation(.easeInOut(duration: 0.5)) {
                    purgeStrobePulse = 0.32
                }
                try? await Task.sleep(for: .milliseconds(500))
                if Task.isCancelled { break }
                withAnimation(.easeInOut(duration: 0.5)) {
                    purgeStrobePulse = 1
                }
                try? await Task.sleep(for: .milliseconds(500))
                if Task.isCancelled { break }
            }
            isPurgeStrobing = false
            purgeStrobePulse = 1
        }
    }

    private func beginTutorialPlay() {
        guard tutorialPhase == .arrows else { return }
        let now = Date().timeIntervalSinceReferenceDate
        engine.absorbIdle(until: now)
        tutorialRevealAllFloaters = true
        tutorialGridVisible = true
        tutorialPhase = .playing
        presentEatCoachAfterGuide()
    }

    private func presentEatCoachAfterGuide() {
        tutorialEatCoachTask?.cancel()
        withAnimation(.easeOut(duration: 1.0)) {
            visibleHint = nil
            hintIsCoach = false
        }
        tutorialEatCoachTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.0))
            guard !Task.isCancelled, isPlaying else { return }
            if isTimeAttackTutorial {
                return
            }
            if isClassicTutorial {
                await presentClassicBoundaryCoach()
                return
            }
            withAnimation(.easeInOut(duration: 0.45)) {
                hintIsCoach = true
                visibleHint = Self.tutorialEatCoach
            }
            try? await Task.sleep(for: .seconds(4.5))
            guard !Task.isCancelled else { return }
            guard hintIsCoach, visibleHint == Self.tutorialEatCoach else { return }
            withAnimation(.easeOut(duration: 0.9)) {
                visibleHint = nil
                hintIsCoach = false
            }
        }
    }

    @MainActor
    private func presentClassicBoundaryCoach() async {
        let lines = [Self.tutorialClassicSelfCoach, Self.tutorialClassicEdgeCoach]
        for _ in 0..<Self.tutorialClassicCoachCycleCount {
            for line in lines {
                guard !Task.isCancelled, isTutorial, tutorialPhase == .playing, isPlaying else { return }
                withAnimation(.easeInOut(duration: 0.45)) {
                    hintIsCoach = true
                    visibleHint = line
                }
                try? await Task.sleep(for: .seconds(Self.tutorialClassicCoachHold))
            }
        }
        guard !Task.isCancelled else { return }
        guard hintIsCoach, lines.contains(visibleHint ?? "") else { return }
        withAnimation(.easeOut(duration: 0.9)) {
            visibleHint = nil
            hintIsCoach = false
        }
    }
}

/// Scale-in for field letters. Stored outside `@State` so Canvas can start a pop without a view update.
private final class LetterPopTimes {
    private var startedAt: [Int: TimeInterval] = [:]

    func reset() {
        startedAt.removeAll(keepingCapacity: true)
    }

    func scale(for index: Int, now: TimeInterval) -> CGFloat {
        let start: TimeInterval
        if let existing = startedAt[index] {
            start = existing
        } else {
            startedAt[index] = now
            start = now
        }
        return Self.popScale(now - start)
    }

    private static func popScale(_ elapsed: TimeInterval) -> CGFloat {
        let duration = 0.32
        if elapsed <= 0 { return 0.02 }
        if elapsed >= duration { return 1 }
        let u = CGFloat(elapsed / duration)
        let overshoot: CGFloat = 1.85
        let p = u - 1
        return max(0.02, 1 + (overshoot + 1) * p * p * p + overshoot * p * p)
    }
}

extension Color {
    /// Playfield and menu canvas (`#010101`).
    static let canvasBlack = Color(red: 1 / 255, green: 1 / 255, blue: 1 / 255)
}

#Preview {
    WordSnakeView(startingWord: Array("lantern"))
        .environment(ProStore())
        .environment(DailyProgress())
        .environment(SnakeSpeedSettings())
        .environment(AppAppearance())
        .environment(AppAudioSettings.shared)
        .environment(GameCenter())
}
