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
    @State private var isPaused = false
    @State private var showSettings = false
    /// When the live clue should drop. Frozen into `hintRemaining` while paused.
    @State private var hintDeadline: Date?
    @State private var hintRemaining: TimeInterval?
    @State private var pendingAd: AdUnlock?
    @State private var showPaywall = false
    @State private var brakeMusicTask: Task<Void, Never>?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(ProStore.self) private var proStore
    @Environment(DailyProgress.self) private var daily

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
    @State private var timeAttackComboLine: String?
    private let letterPopTimes = LetterPopTimes()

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

    private static let tutorialGuideCoach = "Use thy finger to guide thy snake"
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
        if let visibleHint { return visibleHint }
        if isTimeAttackTutorial, tutorialPhase == .playing {
            return timeAttackComboLine
        }
        return nil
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
        isTutorial && tutorialPhase != .playing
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

    /// Score label is 20% smaller than the previous HUD size (0.8 × 0.8 of the body font).
    private var scoreFontSize: CGFloat {
        engine.font.pointSize * 0.64
    }

    /// Generous graph-paper spacing so motion reads even on empty stretches of the map.
    private let gridSpacing: CGFloat = 52
    private let gridDotRadius: CGFloat = 1.15
    /// Wall-clock seconds a clue stays up. Text clues also slow the world and music.
    private let hintHold: TimeInterval = 4
    /// Simulation rate while a text clue is showing — about a fifth of cruise.
    private let hintWorldRate: CGFloat = 0.2
    /// AVAudioPlayer’s floor; pitch drops with it so the track kneels with the snake.
    private let hintMusicRate: Float = 0.5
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
                            drawGrid(in: dots, camera: engine.cameraOrigin, viewport: size)
                        }
                        drawWorldBounds(in: world, arena: arena)
                        drawFloaters(
                            in: world,
                            camera: engine.cameraOrigin,
                            viewport: size,
                            now: timeline.date.timeIntervalSinceReferenceDate
                        )
                    }
                    if tutorialShowsSnake {
                        draw(engine.glyphs, in: world, camera: engine.cameraOrigin, viewport: size)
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
                if engine.mode == .timeAttack {
                    Text(timeAttackClock)
                        .font(.system(size: 22, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(engine.timeRemainingSeconds <= 10 ? 0.95 : 0.85))
                        .monospacedDigit()
                        .frame(height: cornerHitSize)
                        .allowsHitTesting(false)
                        .accessibilityLabel("Time remaining \(timeAttackClock)")
                } else if engine.mode == .classic {
                    Text("\(engine.classicLettersRemaining)")
                        .font(.system(size: 22, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.85))
                        .monospacedDigit()
                        .frame(height: cornerHitSize)
                        .allowsHitTesting(false)
                        .accessibilityLabel("\(engine.classicLettersRemaining) letters remaining")
                } else if tutorialShowsSlots {
                    progressBoard
                        .frame(height: cornerHitSize)
                        .allowsHitTesting(false)
                        .opacity(tutorialShowsSlots ? 1 : 0)
                }
                if let tutorialBannerText {
                    Text(tutorialBannerText)
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.9))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(.black.opacity(0.62))
                        )
                        .padding(.horizontal, 20)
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
                    pauseButton
                    Spacer(minLength: 0)
                    hintButton
                }
                Spacer()
                    .allowsHitTesting(false)
                ZStack {
                    if engine.mode == .timeAttack {
                        timeAttackProgress
                            .allowsHitTesting(false)
                    } else if engine.mode != .classic, !isTutorial {
                        scoreLabel
                            .allowsHitTesting(false)
                    }
                    HStack(spacing: 0) {
                        purgeButton
                        Spacer(minLength: 0)
                        boostButton
                    }
                }
            }
            .padding(.horizontal, cornerInset)
            .padding(.top, cornerTop)
            .padding(.bottom, cornerBottom)
            .opacity(tutorialShowsHUD ? 1 : 0)
            .scaleEffect(tutorialShowsHUD ? 1 : 0.86)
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
                PauseMenuOverlay(
                    onResume: { setPaused(false) },
                    onHome: { goHome() },
                    onSettings: { showSettings = true },
                    onExit: { exitToBackground() }
                )
                .zIndex(10)
            }

            if !isPlaying {
                GameOverOverlay(
                    epitaph: engine.epitaph,
                    didWin: engine.hasWon,
                    winTitle: engine.mode == .classic ? "Cleared" : "Solved",
                    onPlayAgain: { requestNextRun() },
                    onHome: { goHome() },
                    onSettings: { showSettings = true }
                )
                .zIndex(10)
            }
        }
        .background(Color.canvasBlack)
        .animation(.easeOut(duration: 0.2), value: engine.isDead)
        .animation(.easeOut(duration: 0.2), value: engine.hasWon)
        .animation(.easeOut(duration: 0.2), value: engine.isTimeUp)
        .ignoresSafeArea()
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .onAppear { music.play() }
        .onDisappear {
            endHint()
            brakeMusicTask?.cancel()
            tutorialEatCoachTask?.cancel()
            purgeStrobeTask?.cancel()
            music.stop()
        }
        .onChange(of: isPlaying) { _, playing in
            if playing {
                music.play()
            } else {
                endHint()
                brakeMusicTask?.cancel()
                music.pause()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard !PreviewHost.isActive else { return }
            if phase == .active {
                if isPlaying, !isPaused {
                    music.resume()
                }
            } else {
                music.pause()
                if isPlaying, !tutorialIntroActive {
                    setPaused(true)
                }
            }
        }
        .animation(.easeOut(duration: 0.2), value: isPaused)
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
        .alert("Settings", isPresented: $showSettings) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Settings will be available in a future update.")
        }
        .onAppear { wireScoreTracking() }
        .task {
            await runTutorialCinematic()
        }
        .onChange(of: engine.hasWon) { _, won in
            if won { finishRunIfNeeded(didWin: true) }
        }
        .onChange(of: engine.isDead) { _, dead in
            if dead { finishRunIfNeeded(didWin: false) }
        }
        .onChange(of: engine.isTimeUp) { _, up in
            if up { finishRunIfNeeded(didWin: false) }
        }
        .onChange(of: engine.displayedLetters) { _, _ in
            if isTimeAttackTutorial, tutorialPhase == .playing {
                refreshTimeAttackCombo()
            }
        }
        .onChange(of: engine.wordsScored) { _, _ in
            if isTimeAttackTutorial, tutorialPhase == .playing {
                refreshTimeAttackCombo()
            }
        }
    }

    /// Wordle-style slots: a collected letter lights up the block it belongs to, wherever that is.
    private var progressBoard: some View {
        HStack(spacing: 5) {
            ForEach(Array(engine.displayedLetters.enumerated()), id: \.offset) { index, character in
                let isFound = engine.mode == .timeAttack || engine.revealedSlots.contains(index)
                Text(isFound ? String(character) : " ")
                    .font(.system(size: 15, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white.opacity(isFound ? 0.95 : 0.3))
                    .frame(width: 20, height: 26)
                    .background(
                        RoundedRectangle(cornerRadius: 5)
                            .stroke(.white.opacity(isFound ? 0.5 : 0.16), lineWidth: 1)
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
        Button(action: requestPurge) {
            cornerIcon("puke")
        }
        .buttonStyle(.plain)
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
        Button(action: showHint) {
            cornerIcon(hintIconOn ? "hint on" : "hint off")
                .animation(nil, value: hintIconOn)
        }
        .buttonStyle(.plain)
        .disabled(!hintButtonEnabled)
        .opacity(hintButtonLit ? 1 : 0.28)
        .accessibilityLabel("Hint")
    }

    private var hintButtonLit: Bool {
        if isTimeAttackTutorial { return false }
        return tutorialHUDLit || hintButtonEnabled || visibleHint != nil
    }

    private var hintIconOn: Bool {
        if isTimeAttackTutorial { return false }
        return visibleHint != nil || tutorialHUDLit
    }

    private var scoreLabel: some View {
        Text("\(displayedScore)")
            .font(Font(engine.font.withSize(scoreFontSize)))
            .foregroundStyle(.white)
            .monospacedDigit()
            .contentTransition(.numericText())
            .animation(.easeOut(duration: 0.2), value: displayedScore)
            .accessibilityLabel("Score \(displayedScore)")
    }

    private var timeAttackProgress: some View {
        Text("\(engine.wordsScored.count)/\(engine.wordGoal)")
            .font(Font(engine.font.withSize(scoreFontSize)))
            .foregroundStyle(.white)
            .monospacedDigit()
            .contentTransition(.numericText())
            .animation(.easeOut(duration: 0.2), value: engine.wordsScored.count)
            .accessibilityLabel("\(engine.wordsScored.count) of \(engine.wordGoal) words")
    }

    private var displayedScore: Int {
        if engine.mode == .timeAttack {
            return engine.hasWon ? engine.mode.winPoints : 0
        }
        return scoreTracker.score(didWin: engine.hasWon)
    }

    private var pauseButton: some View {
        Button(action: togglePause) {
            cornerIcon(isPaused ? "play" : "pause")
        }
        .buttonStyle(.plain)
        .disabled((!isPlaying && !isPaused) || tutorialIntroActive)
        .opacity(tutorialHUDLit || isPlaying || isPaused ? 1 : 0.28)
        .accessibilityLabel(isPaused ? "Resume" : "Pause")
    }

    private var boostButton: some View {
        Button(action: requestBoost) {
            cornerIcon("boost", rotation: 90)
        }
        .buttonStyle(.plain)
        .disabled(!boostButtonEnabled)
        .opacity(tutorialHUDLit || boostButtonEnabled ? 1 : 0.28)
        .accessibilityLabel("Boost")
    }

    private func cornerIcon(_ name: String, rotation: Double = 0) -> some View {
        Image(name)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .foregroundStyle(.white)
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
        if isTimeAttackTutorial { return false }
        if isTutorial {
            guard engine.mode == .dailyWord else { return false }
            return visibleHint == nil || hintIsCoach
        }
        guard engine.mode == .dailyWord else { return false }
        guard visibleHint == nil else { return false }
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
        brakeMusicTask?.cancel()
        brakeMusicTask = nil
        syncMusicRate()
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
        visibleHint != nil && !hintIsCoach && hintsUsedThisRun <= TierRules.textHintsPerGame
    }

    private func syncMusicRate() {
        guard isPlaying, !isPaused else { return }
        if isShowingTextHint || engine.isBraking {
            music.setPlaybackRate(hintMusicRate)
        } else {
            music.setPlaybackRate(1)
        }
    }

    private func requestPurge() {
        guard isPlaying, !tutorialIntroActive, engine.canPurge else { return }
        if !isTutorial, engine.mode != .timeAttack, purgesUsedThisRun >= purgeCap {
            if !proStore.isPro, !extraPurgesUnlocked {
                presentAdUnlock(.extraPurges)
            }
            return
        }
        if engine.tryPurge() {
            if isTimeAttackTutorial {
                refreshTimeAttackCombo()
            } else if isTutorial {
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
        endHint()
        isPaused = false
        if !isTutorial {
            daily.rollIfNeeded()
        }
        beginNextRun()
    }

    private func goHome() {
        endHint()
        brakeMusicTask?.cancel()
        brakeMusicTask = nil
        tutorialEatCoachTask?.cancel()
        music.stop()
        onHome()
    }

    private func exitToBackground() {
        UIApplication.shared.perform(#selector(NSXPCConnection.suspend))
    }

    private func beginNextRun() {
        endHint()
        brakeMusicTask?.cancel()
        brakeMusicTask = nil
        isPaused = false
        hintsUsedThisRun = 0
        purgesUsedThisRun = 0
        extraHintsUnlocked = false
        letterHintsUnlocked = false
        extraPurgesUnlocked = false
        runScoreSaved = false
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
            timeAttackComboLine = nil
            if engine.mode == .timeAttack {
                refreshTimeAttackCombo()
            }
        } else if engine.mode == .timeAttack {
            engine.reset(to: nil, mode: .timeAttack)
            scoreTracker.reset(wordLength: 0)
        } else if engine.mode == .classic {
            engine.reset(to: nil, mode: .classic)
            scoreTracker.reset(wordLength: 0)
        } else {
            engine.reset(to: proStore.isPro ? nil : daily.todaysWord)
            scoreTracker.reset(wordLength: engine.word.count)
        }
        wireScoreTracking()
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
            scoreTracker.recordLetter(isCorrect: isCorrect)
        }
        engine.onWordScored = { _ in
            if isTutorial, engine.mode == .timeAttack {
                Task { @MainActor in
                    refreshTimeAttackCombo()
                }
            }
        }
    }

    @MainActor
    private func handleTutorialLetter(isCorrect: Bool) {
        if isClassicTutorial { return }
        if isTimeAttackTutorial {
            if !isCorrect {
                strobePurgeButton()
            }
            if tutorialPhase == .playing {
                refreshTimeAttackCombo()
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
        guard !runScoreSaved else { return }
        runScoreSaved = true
        if isTutorial || engine.mode == .classic {
            return
        }
        let finalScore: Int
        if engine.mode == .timeAttack {
            finalScore = didWin ? engine.mode.winPoints : 0
            if didWin {
                ScoreStore.addCareerPoints(engine.mode.winPoints)
            }
        } else {
            finalScore = scoreTracker.score(didWin: didWin)
            ScoreStore.addCareerPoints(finalScore)
        }
        let label = engine.mode == .timeAttack
            ? (engine.wordsScored.isEmpty ? "time-attack" : engine.wordsScored.joined(separator: ","))
            : String(engine.word)
        ScoreStore.save(word: label, score: finalScore, didWin: didWin)
    }

    private func togglePause() {
        guard !tutorialIntroActive else { return }
        setPaused(!isPaused)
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
        }
    }

    private func showHint() {
        guard isPlaying, !tutorialIntroActive else { return }
        if !isTutorial {
            guard visibleHint == nil else { return }
        }

        if isTutorial {
            if engine.mode == .timeAttack { return }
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
            engine.timeScale = hintWorldRate
            music.setPlaybackRate(hintMusicRate)
        }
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

    private func endHint() {
        hintTask?.cancel()
        hintTask = nil
        hintDeadline = nil
        hintRemaining = nil
        visibleHint = nil
        hintIsCoach = false
        engine.timeScale = 1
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
        hintTask?.cancel()
        hintTask = nil
        hintIsCoach = false
        visibleHint = "Name of the Game"
        engine.timeScale = hintWorldRate
        music.setPlaybackRate(hintMusicRate)
        hintRemaining = hintHold
        hintDeadline = Date().addingTimeInterval(hintHold)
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

    private func refreshTimeAttackCombo() {
        guard isTimeAttackTutorial else { return }
        let line = engine.timeAttackTutorialNeedsPurge
            ? Self.tutorialTimeAttackPurgeCoach
            : engine.timeAttackTutorialHintLine
        withAnimation(.easeInOut(duration: 0.35)) {
            timeAttackComboLine = line
        }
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
                refreshTimeAttackCombo()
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

    private func drawGrid(in context: GraphicsContext, camera: CGPoint, viewport: CGSize) {
        let cx = engine.worldCenter.x
        let cy = engine.worldCenter.y
        let maxR = engine.worldRadius
        let visible = CGRect(origin: camera, size: viewport).insetBy(dx: -gridSpacing, dy: -gridSpacing)
        let bounds = CGRect(
            x: cx - maxR,
            y: cy - maxR,
            width: maxR * 2,
            height: maxR * 2
        ).intersection(visible)
        guard !bounds.isNull, !bounds.isEmpty else { return }

        let startX = (bounds.minX / gridSpacing).rounded(.down) * gridSpacing
        let startY = (bounds.minY / gridSpacing).rounded(.down) * gridSpacing

        var path = Path()
        var y = startY
        var row = Int((startY / gridSpacing).rounded(.down))
        while y <= bounds.maxY {
            let rowOffset = row.isMultiple(of: 2) ? 0 : gridSpacing / 2
            var x = startX + rowOffset
            while x <= bounds.maxX {
                if hypot(x - cx, y - cy) <= maxR {
                    path.addEllipse(
                        in: CGRect(
                            x: x - gridDotRadius,
                            y: y - gridDotRadius,
                            width: gridDotRadius * 2,
                            height: gridDotRadius * 2
                        )
                    )
                }
                x += gridSpacing
            }
            y += gridSpacing
            row += 1
        }

        context.fill(path, with: .color(Color(white: 0.32)))
    }

    private func drawWorldBounds(in context: GraphicsContext, arena: CGRect) {
        let rim = Path(ellipseIn: arena)

        var bloom = context
        bloom.addFilter(.blur(radius: 18))
        bloom.stroke(rim, with: .color(.white.opacity(0.22)), lineWidth: 22)

        var glow = context
        glow.addFilter(.blur(radius: 7))
        glow.stroke(rim, with: .color(.white.opacity(0.4)), lineWidth: 8)

        context.stroke(rim, with: .color(.white.opacity(0.18)), lineWidth: 5)
        context.stroke(rim, with: .color(.white.opacity(0.85)), lineWidth: 1.5)
    }

    private func drawFloaters(
        in context: GraphicsContext,
        camera: CGPoint,
        viewport: CGSize,
        now: TimeInterval
    ) {
        let visible = CGRect(origin: camera, size: viewport).insetBy(dx: -80, dy: -80)
        var resolved: [Int: GraphicsContext.ResolvedText] = [:]
        let fontName = engine.font.fontName

        for (index, floater) in engine.floaters.enumerated() {
            guard !floater.isCollected else { continue }
            guard visible.contains(floater.position) else { continue }
            if isTutorial, !tutorialRevealAllFloaters {
                let allowed = tutorialOnscreenFloaterOrder.prefix(tutorialRevealedFloaterCount)
                guard allowed.contains(index) else { continue }
            }
            let sizeKey = Int(floater.fontSize.rounded())
            let cacheKey = sizeKey &* 64 &+ Int(floater.character.asciiValue ?? 0)
            let text: GraphicsContext.ResolvedText
            if let cached = resolved[cacheKey] {
                text = cached
            } else {
                let uiFont = UIFont(name: fontName, size: CGFloat(sizeKey)) ?? .boldSystemFont(ofSize: CGFloat(sizeKey))
                text = context.resolve(
                    Text(String(floater.character))
                        .font(Font(uiFont))
                        .foregroundStyle(.white)
                )
                resolved[cacheKey] = text
            }

            let pop = letterPopTimes.scale(for: index, now: now)
            var layer = context
            layer.opacity = Double(floater.opacity) * Double(min(1, pop * 1.4))
            layer.translateBy(x: floater.position.x, y: floater.position.y)
            layer.rotate(by: .radians(Double(floater.angle)))
            if pop != 1 {
                layer.scaleBy(x: pop, y: pop)
            }
            layer.draw(text, at: .zero, anchor: .center)
        }
    }

    private func draw(
        _ glyphs: [WordSnakeEngine.Glyph],
        in context: GraphicsContext,
        camera: CGPoint,
        viewport: CGSize
    ) {
        let font = Font(engine.font)
        var resolved: [Character: GraphicsContext.ResolvedText] = [:]
        let visible = CGRect(origin: camera, size: viewport).insetBy(dx: -80, dy: -80)

        for (index, glyph) in glyphs.enumerated() where !glyph.character.isWhitespace {
            guard visible.contains(glyph.position) else { continue }
            let text: GraphicsContext.ResolvedText
            if let cached = resolved[glyph.character] {
                text = cached
            } else {
                text = context.resolve(
                    Text(String(glyph.character)).font(font).foregroundStyle(.white)
                )
                resolved[glyph.character] = text
            }

            let introGlow = index == 0 ? tutorialHeadGlow : 0
            let glow = max(glyph.glow, introGlow)
            let fade = index == 0 ? tutorialHeadOpacity : 1

            var layer = context
            layer.opacity = Double(glyph.opacity) * Double(fade)
            layer.translateBy(x: glyph.position.x, y: glyph.position.y)
            layer.rotate(by: .radians(Double(glyph.angle)))
            layer.scaleBy(x: glyph.scale, y: glyph.scale)
            if glow > 0.02 {
                var bloom = layer
                bloom.addFilter(.blur(radius: 12))
                bloom.opacity = Double(glow) * 0.9
                bloom.draw(text, at: .zero, anchor: .center)
                var halo = layer
                halo.addFilter(.blur(radius: 5))
                halo.opacity = Double(glow)
                halo.draw(text, at: .zero, anchor: .center)
            }
            layer.draw(text, at: .zero, anchor: .center)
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
}
