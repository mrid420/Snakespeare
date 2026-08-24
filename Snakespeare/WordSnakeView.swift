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

    init(mode: GameMode = .dailyWord, startingWord: [Character], onHome: @escaping () -> Void = {}) {
        _engine = State(initialValue: WordSnakeEngine(mode: mode, word: mode == .dailyWord ? startingWord : nil))
        _scoreTracker = State(initialValue: RunScoreTracker(wordLength: mode == .dailyWord ? startingWord.count : 0))
        self.onHome = onHome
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
                        if !isPaused {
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
                    var dots = world
                    dots.clip(to: Path(ellipseIn: arena))
                    drawGrid(in: dots, camera: engine.cameraOrigin, viewport: size)
                    drawWorldBounds(in: world, arena: arena)
                    drawFloaters(in: world, camera: engine.cameraOrigin, viewport: size)
                    draw(engine.glyphs, in: world)
                    }
                    .onAppear { engine.configure(size: geo.size) }
                    .onChange(of: geo.size) { _, size in
                        engine.configure(size: size)
                    }
                }
            }

            // UIKit joystick on top — reliable light-touch steering on real devices.
            TouchControlOverlay(
                isGameOver: engine.isDead || engine.hasWon || engine.isTimeUp,
                isPaused: isPaused,
                onSteer: { engine.desiredHeading = $0 },
                onBrake: { requestBrake() },
                onPlayTouch: {
                    if visibleHint != nil { endHint() }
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
                } else {
                    progressBoard
                        .frame(height: cornerHitSize)
                        .allowsHitTesting(false)
                }
                if let visibleHint {
                    Text(visibleHint)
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
                }
                Spacer()
                    .allowsHitTesting(false)
            }
            .padding(.top, cornerTop)
            .animation(.easeOut(duration: 0.2), value: visibleHint)

            VStack {
                HStack(spacing: 0) {
                    hintButton
                    Spacer(minLength: 0)
                    pauseButton
                }
                Spacer()
                    .allowsHitTesting(false)
                ZStack {
                    if engine.mode == .timeAttack {
                        timeAttackProgress
                            .allowsHitTesting(false)
                    } else if engine.mode != .classic {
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

            if isPaused, isPlaying {
                PauseMenuOverlay(
                    onResume: { setPaused(false) },
                    onHome: { goHome() },
                    onSettings: { showSettings = true }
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
        .background(.black)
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
            if phase == .active {
                if isPlaying, !isPaused {
                    music.resume()
                }
            } else {
                music.pause()
                if isPlaying {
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
        .task { await proStore.refresh() }
        .proPaywall(isPresented: $showPaywall)
        .alert("Settings", isPresented: $showSettings) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Settings will be available in a future update.")
        }
        .onAppear { wireScoreTracking() }
        .onChange(of: engine.hasWon) { _, won in
            if won { finishRunIfNeeded(didWin: true) }
        }
        .onChange(of: engine.isDead) { _, dead in
            if dead { finishRunIfNeeded(didWin: false) }
        }
        .onChange(of: engine.isTimeUp) { _, up in
            if up { finishRunIfNeeded(didWin: false) }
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
        .opacity(purgeButtonEnabled ? 1 : 0.28)
        .accessibilityLabel("Purge")
    }

    private var hintButton: some View {
        Button(action: showHint) {
            cornerIcon(visibleHint == nil ? "hint off" : "hint on")
        }
        .buttonStyle(.plain)
        .disabled(!hintButtonEnabled)
        .opacity(hintButtonEnabled || visibleHint != nil ? 1 : 0.28)
        .accessibilityLabel("Hint")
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
        .disabled(!isPlaying && !isPaused)
        .opacity(isPlaying || isPaused ? 1 : 0.28)
        .accessibilityLabel(isPaused ? "Resume" : "Pause")
    }

    private var boostButton: some View {
        Button(action: requestBoost) {
            cornerIcon("boost", rotation: 90)
        }
        .buttonStyle(.plain)
        .disabled(!boostButtonEnabled)
        .opacity(boostButtonEnabled ? 1 : 0.28)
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
        guard isPlaying, !isPaused, engine.canPurge else { return false }
        if engine.mode == .classic { return false }
        if engine.mode == .timeAttack { return true }
        if purgesUsedThisRun < purgeCap { return true }
        return !proStore.isPro && !extraPurgesUnlocked && purgesUsedThisRun < TierRules.purgesPerGame
    }

    private var hintButtonEnabled: Bool {
        guard engine.mode == .dailyWord else { return false }
        guard isPlaying, !isPaused, visibleHint == nil else { return false }
        if hintsUsedThisRun < TierRules.textHintsPerGame { return true }
        if letterHintsAllowed {
            return engine.revealedSlots.count < engine.word.count
        }
        return !letterHintsUnlocked
    }

    private var boostButtonEnabled: Bool {
        isPlaying && !isPaused && engine.canBoost
    }

    private func requestBoost() {
        guard isPlaying, !isPaused else { return }
        guard engine.tryBoost() else { return }
        brakeMusicTask?.cancel()
        brakeMusicTask = nil
        syncMusicRate()
    }

    private func requestBrake() {
        guard isPlaying, !isPaused else { return }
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
        visibleHint != nil && hintsUsedThisRun <= TierRules.textHintsPerGame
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
        guard isPlaying, engine.canPurge else { return }
        if engine.mode != .timeAttack, purgesUsedThisRun >= purgeCap {
            if !proStore.isPro, !extraPurgesUnlocked {
                presentAdUnlock(.extraPurges)
            }
            return
        }
        if engine.tryPurge() {
            if engine.mode != .timeAttack {
                purgesUsedThisRun += 1
                scoreTracker.recordPurge()
            }
        }
    }

    private func requestNextRun() {
        endHint()
        isPaused = false
        daily.rollIfNeeded()
        beginNextRun()
    }

    private func goHome() {
        endHint()
        brakeMusicTask?.cancel()
        brakeMusicTask = nil
        music.stop()
        onHome()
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
        if engine.mode == .timeAttack {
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
            guard engine.mode == .dailyWord else { return }
            scoreTracker.recordLetter(isCorrect: isCorrect)
        }
        engine.onWordScored = { _ in }
    }

    private func finishRunIfNeeded(didWin: Bool) {
        guard !runScoreSaved else { return }
        runScoreSaved = true
        if engine.mode == .classic {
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
        guard visibleHint != nil else { return }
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
        guard visibleHint != nil else { return }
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
        guard isPlaying, visibleHint == nil else { return }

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
        engine.timeScale = 1
        if isPlaying, !isPaused {
            syncMusicRate()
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

    private func drawFloaters(in context: GraphicsContext, camera: CGPoint, viewport: CGSize) {
        let visible = CGRect(origin: camera, size: viewport).insetBy(dx: -80, dy: -80)
        var resolved: [Int: GraphicsContext.ResolvedText] = [:]
        let fontName = engine.font.fontName

        for floater in engine.floaters {
            guard !floater.isCollected else { continue }
            guard visible.contains(floater.position) else { continue }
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

            var layer = context
            layer.opacity = Double(floater.opacity)
            layer.translateBy(x: floater.position.x, y: floater.position.y)
            layer.rotate(by: .radians(Double(floater.angle)))
            layer.draw(text, at: .zero, anchor: .center)
        }
    }

    private func draw(_ glyphs: [WordSnakeEngine.Glyph], in context: GraphicsContext) {
        let font = Font(engine.font)
        var resolved: [Character: GraphicsContext.ResolvedText] = [:]

        for glyph in glyphs where !glyph.character.isWhitespace {
            let text: GraphicsContext.ResolvedText
            if let cached = resolved[glyph.character] {
                text = cached
            } else {
                text = context.resolve(
                    Text(String(glyph.character)).font(font).foregroundStyle(.white)
                )
                resolved[glyph.character] = text
            }

            var layer = context
            layer.opacity = Double(glyph.opacity)
            layer.translateBy(x: glyph.position.x, y: glyph.position.y)
            layer.rotate(by: .radians(Double(glyph.angle)))
            layer.scaleBy(x: glyph.scale, y: glyph.scale)
            if glyph.glow > 0.02 {
                var bloom = layer
                bloom.addFilter(.blur(radius: 12))
                bloom.opacity = Double(glyph.glow) * 0.9
                bloom.draw(text, at: .zero, anchor: .center)
                var halo = layer
                halo.addFilter(.blur(radius: 5))
                halo.opacity = Double(glyph.glow)
                halo.draw(text, at: .zero, anchor: .center)
            }
            layer.draw(text, at: .zero, anchor: .center)
        }
    }
}

#Preview {
    WordSnakeView(startingWord: Array("lantern"))
        .environment(ProStore())
        .environment(DailyProgress())
}
