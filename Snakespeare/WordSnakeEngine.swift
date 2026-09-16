//
//  WordSnakeEngine.swift
//  Snakespeare
//

import CoreGraphics
import Foundation
import UIKit

/// Simulates a snake made of letters.
///
/// The head always cruises forward at a steady speed. A virtual-joystick drag
/// sets the desired heading (slither.io-style); speed never boosts toward a point.
/// Corners stay rounded because the turn rate is capped by `turnRadius`.
@Observable
final class WordSnakeEngine {

    struct Glyph {
        let character: Character
        let position: CGPoint
        let angle: CGFloat
        let opacity: CGFloat
        /// Swells while a swallowed letter squeezes past, and while this letter is itself emerging.
        let scale: CGFloat
        /// 0 at rest. Peaks while a Time Attack word is celebrated, then returns to 0.
        let glow: CGFloat
    }

    /// Win-screen burst glyphs. Each path is one letter from the snake's word.
    struct FireworkCube {
        var character: Character
        var position: CGPoint
        var velocity: CGPoint
        var angle: CGFloat
        var spin: CGFloat
        var size: CGFloat
        var age: CGFloat
        var life: CGFloat
    }

    /// Where a letter stands relative to the word. Re-read every frame, since the chain keeps shuffling.
    enum LetterMatch {
        /// Sitting in its true slot, with every letter ahead of it collected.
        case placed
        /// Belongs to the word, but is still working its way back to its slot.
        case adrift
        /// The word has no room for it. It rides at the back until a letter that belongs shoves it out.
        case foreign

        var opacity: CGFloat {
            switch self {
            case .placed: 1
            case .adrift: 0.7
            case .foreign: 0.3
            }
        }
    }

    private struct BodyLetter {
        let character: Character
        /// Slot of `word` this letter claims, or nil when the word has no room for it.
        let slot: Int?
        /// Width of the glyph at rest, measured once when the letter joins the chain.
        let width: CGFloat
        /// Distance back along the trail this letter is drawn at, re-spaced every frame.
        var offset: CGFloat
        /// 0...1 sweep of the swallow swell. Rests at 1, where the swell is back to nothing.
        var bulge: CGFloat
        /// 0...1 growth of a freshly swallowed letter sliding out of the letter ahead of it.
        var emergence: CGFloat
        /// Drawn opacity, easing toward whatever `LetterMatch` the letter turns out to be.
        var opacity: CGFloat
        /// Time left at full strength before the fade to 70% or 30% is allowed to start.
        var opacityHold: CGFloat
        /// Nil while the letter is staying. Once a correct letter shoves it out, 0...1 as it slides
        /// clear of the tail on its way back to the field.
        var departure: CGFloat?
        /// The oldest incorrect letter, waiting for the swallow-swell to reach the tail.
        var isPurging: Bool = false
        /// Same swell as `bulge`, used by a purge wave. Rests at 1.
        var purgePulse: CGFloat = 1
        /// 0 at rest, 0...1 through a word-formed glow (peaks in the middle).
        var wordGlow: CGFloat = 0
    }

    /// A swallowed letter working its way down the inside of the chain. Nothing is drawn for it —
    /// the letters it squeezes past swell instead — until it reaches its place and joins the body.
    private struct Swallowed {
        let character: Character
        let slot: Int?
        /// Letters squeezed past so far, fractional between steps.
        var travel: CGFloat
        /// How many letters have already been told to swell, so none is nudged twice.
        var passed: Int
    }

    struct Floater {
        var character: Character
        var position: CGPoint
        var velocity: CGPoint
        var angle: CGFloat
        var spin: CGFloat
        var fontSize: CGFloat
        var radius: CGFloat
        /// Letters shed by the snake when it broke. Cleared on retry.
        var isDebris: Bool
        /// Sequential prefix length this letter was mixed for. Nil out in the far field.
        var mixedForPrefixLength: Int? = nil
        /// Time-attack mix generation this letter was stamped for. Nil out in the far field.
        var mixedGeneration: Int? = nil
        /// Seconds a freshly spat letter is ignored by the mouth, so a puke isn't swallowed again.
        var swallowGrace: CGFloat = 0
        /// Field letters sit at 1. A purged letter starts dimmer and recovers while the mouth ignores it.
        var opacity: CGFloat = 1
        /// Remaining life before an uneaten letter is recycled. Infinite in Daily Word.
        var life: CGFloat = .infinity
        /// Once this letter has been on camera, it must not vanish or change glyph.
        var seenByCamera: Bool = false
        /// Classic: eaten letters stay in the array so physics indexes never go stale.
        var isCollected: Bool = false
        /// Win beat: this letter is flying toward the nearest screen edge.
        var isEjecting: Bool = false
        /// 0 while drifting. 0...1 while being sucked into the mouth.
        var ingest: CGFloat = 0
        /// World position when the mouth caught this letter; the suck-in lerps from here.
        var ingestOrigin: CGPoint = .zero
        /// Drawn size while ingesting. Rests at 1.
        var visualScale: CGFloat = 1

        var isIngesting: Bool { ingest > 0 }
    }

    // MARK: Tuning

    /// Point radius of the tightest turn the snake can make.
    private let turnRadius: CGFloat = 46
    private let maxTurnRate: CGFloat = 7.5
    /// Play cruise comes from settings; tutorials always use `SnakeSpeed.tutorial`.
    private var cruiseSpeed: CGFloat
    private var boostSpeed: CGFloat { cruiseSpeed * 2 }
    private let boostDuration: TimeInterval = 2
    private let boostCooldown: TimeInterval = 4
    private let brakeDuration: TimeInterval = 2
    private let brakeCooldown: TimeInterval = 4
    /// Crawl while braking — same fraction a hint uses, without scaling turn rate.
    private let brakeSpeedFactor: CGFloat = 0.2
    private let acceleration: CGFloat = 1800
    /// Fixed spacing between *committed* trail samples. The live tip is updated every frame.
    /// 4pt keeps curves smooth while cutting trail walk cost roughly in half vs 2pt.
    private let trailSampleSpacing: CGFloat = 4
    private let edgeInset: CGFloat = 8
    /// Extra space after each glyph. Negative values pull letters closer together.
    private let tracking: CGFloat = -1
    /// Max extra gap between two letters sitting on a hard local turn (~90°).
    private let bendExtraTracking: CGFloat = 8
    /// Trail length used to measure the heading change around a letter gap.
    private let bendHeadingWindow: CGFloat = 24
    /// Step size for the per-frame heading lookup table used by bend spacing.
    private let headingCacheStep: CGFloat = 4
    /// World field size. Density is sparse on purpose; the opening view is filled separately.
    private let dailyFloaterCount = 2_400
    /// Sparse enough that letters sit apart; the opening camera uses a wider hex as well.
    private let timeAttackFloaterCount = 2_600
    /// Centre-to-centre spacing for letters pulled onto the opening camera.
    private let dailyOpeningViewSpacing: CGFloat = 179
    private let tutorialOpeningViewSpacing: CGFloat = 98
    private let timeAttackOpeningViewSpacing: CGFloat = 142.4
    /// Classic plants this many letters and never replaces them. The bar fills when they are gone.
    private let classicLetterGoal = 350
    /// Tutorial Classic uses the same letter behavior, with a shorter field.
    private let classicTutorialFloaterCount = 50
    /// Centre-to-centre gap so Classic letters sit a short travel apart, not in a tight cloud.
    private let classicOpeningViewSpacing: CGFloat = 260

    private var fieldLetterCount: Int {
        let full: Int
        switch mode {
        case .timeAttack: full = timeAttackFloaterCount
        case .dailyWord: full = dailyFloaterCount
        case .classic: full = classicLetterGoal
        }
        return PreviewHost.isActive ? min(full, 80) : full
    }

    private var classicLocalFieldCap: Int {
        PreviewHost.isActive ? min(classicRunLetterGoal, 80) : classicRunLetterGoal
    }

    private var classicRunLetterGoal: Int {
        isTutorial ? classicTutorialFloaterCount : classicLetterGoal
    }

    private var openingLetterSpacing: CGFloat {
        switch mode {
        case .timeAttack: return timeAttackOpeningViewSpacing
        case .dailyWord: return isTutorial ? tutorialOpeningViewSpacing : dailyOpeningViewSpacing
        case .classic: return classicOpeningViewSpacing
        }
    }
    /// Only this deep from the screen rim is filled at spawn; the middle stays open.
    private let openingEdgeBand: CGFloat = 96
    private var activeOpeningEdgeBand: CGFloat {
        isTutorial ? max(viewportSize.width, viewportSize.height) : openingEdgeBand
    }
    /// Extra empty halo around the snake and the heading it starts on, on top of letter radii.
    private let openingPathClearance: CGFloat = 56
    private let floaterAlphabet = Array("abcdefghijklmnopqrstuvwxyz")
    /// Nearby field mix: intended next letter, bait that continues a different word, and noise.
    private let baselineMixCorrectShare = 0.10
    /// Daily tutorial: leftover puzzle letters dominate the nearby field so the riddle can finish.
    private let tutorialMixCorrectShare = 0.62
    /// Time Attack tutorial: almost every nearby letter continues a playable word.
    private let timeAttackTutorialMixCorrectShare = 0.92
    /// Time Attack: most nearby letters are real next letters of the live prefix.
    private let timeAttackMixCorrectShare = 0.80
    private let baselineMixDecoyShare = 0.45
    private let tutorialMixDecoyShare = 0.12
    /// Sort-key gap so Time Attack / Classic junk ranks behind any live slot.
    /// Collection itself is uncapped in Time Attack.
    private let timeAttackSlotCeiling = 10_000
    /// How long a formed word stays on the chain while it glows, then fades.
    private let wordGlowDuration: CGFloat = 0.55
    private let lexicon = WordLexicon.bundled
    private let floaterMinSize: CGFloat = 30
    private let floaterMaxSize: CGFloat = 60
    /// Clear space held between neighbouring letters so they never touch.
    private var floaterGap: CGFloat {
        mode == .timeAttack ? 22 : 10
    }
    /// Extra reach on the head, so a letter is swallowed a frame before the neck could shoulder it away.
    private let mouthReach: CGFloat = 4
    /// Time for a caught field letter to snap into the mouth before the body-swallow swell starts.
    private let ingestDuration: CGFloat = 0.1
    /// How far a letter swells as the swallowed one squeezes past it.
    private let swallowBulge: CGFloat = 0.26
    private let swallowBulgeDuration: CGFloat = 0.19
    /// Next letter starts scaling up when the previous has finished this fraction of its shrink.
    /// 1 would wait until it is fully at rest; 0.75 starts with a quarter of the shrink still showing.
    private let swallowScaleDownHandoff: CGFloat = 0.75
    /// Scale-up and slide-out of a letter that has just landed in the chain.
    private let emergenceDuration: CGFloat = 0.06
    /// Swallow swell reused for a purge, sped up and started from mid-chain.
    private let purgeBulgeDuration: CGFloat = 0.09
    /// How hard a purged letter is thrown off the tail.
    private let purgeSpitSpeed: CGFloat = 160
    /// Time Daily Word ignores a just-purged letter before it can be eaten again.
    private let purgeSwallowGrace: CGFloat = 1
    /// Time Attack: long enough for a spat letter to clear the mouth before it can be eaten again.
    private let timeAttackPurgeGrace: CGFloat = 0.45
    /// Opacity of a purged letter outside Daily Word, matching an adrift body letter.
    private let purgeLetterOpacity: CGFloat = 0.7
    /// How long a landed letter stays at full strength after it has finished growing into place.
    private let opacityHoldDuration: CGFloat = 0.08
    /// Time a letter then takes to fade from 100% down to 70% (adrift) or 30% (foreign).
    private let opacityFadeDuration: CGFloat = 0.12
    /// How long a letter takes to be shoved clear of the tail, and how far back that carries it.
    private let departureDuration: CGFloat = 0.22
    private let departureSlide: CGFloat = 48
    /// Speed it keeps once it is clear and back in the field.
    private let spitSpeed: CGFloat = 90
    /// Speed the field settles back to once a collision or a break-up has died down.
    private let floaterDriftSpeed: CGFloat = 46
    /// Background letters rock slowly, staying between `floaterMinTilt` and `floaterMaxTilt`.
    private let floaterDriftSpin: CGFloat = 0.35
    private let floaterMinTilt: CGFloat = 25 * .pi / 180
    private let floaterMaxTilt: CGFloat = 40 * .pi / 180
    private let floaterDrag: CGFloat = 1.4
    private let floaterRestitution: CGFloat = 0.92
    /// Caps how far a pair can be pushed apart per frame so a pile-up unpacks smoothly.
    private let maxSeparationPerFrame: CGFloat = 6
    /// Letters this far outside the camera are left frozen — nothing on screen can touch them.
    private let floaterActiveMargin: CGFloat = 600
    /// Playable world in points — many screens across, like slither.io.
    private static let playfieldWorldSize = CGSize(width: 10_000, height: 10_000)
    /// Classic arena matches the usual playfield diameter.
    private static let classicWorldSize = CGSize(width: 10_000, height: 10_000)
    var worldSize: CGSize {
        mode == .classic ? Self.classicWorldSize : Self.playfieldWorldSize
    }
    var worldCenter: CGPoint {
        CGPoint(x: worldSize.width * 0.5, y: worldSize.height * 0.5)
    }
    var worldRadius: CGFloat {
        min(worldSize.width, worldSize.height) * 0.5
    }

    // MARK: Body

    let font: UIFont
    /// Daily Word: the puzzle to spell. Time Attack never holds a predetermined target here.
    private(set) var word: [Character]
    private(set) var mode: GameMode
    private let seedLength: Int
    private let isTutorial: Bool
    /// Words scored this Time Attack run.
    private(set) var wordsScored: [String] = []
    /// How many words Time Attack asks for this run.
    var wordGoal: Int { mode.wordGoal }
    /// Whole seconds left; ticks only when the displayed second changes.
    private(set) var timeRemainingSeconds: Int = 0
    /// 1 at the start of Time Attack, 0 when the clock is empty.
    var timeRemainingProgress: CGFloat {
        guard mode == .timeAttack, timeAttackDuration > 0 else { return 1 }
        return CGFloat(max(timeAttackDuration - timeAttackElapsed, 0) / timeAttackDuration)
    }
    private(set) var isTimeUp = false
    /// Live chain letters, head first, for the Time Attack progress strip.
    private(set) var chainLetters: [Character] = []
    var displayedLetters: [Character] {
        mode == .timeAttack ? chainLetters : word
    }
    /// Letters still needed to clear Classic. 0 in other modes.
    private(set) var classicLettersRemaining = 0
    /// How many letters this Classic run planted. The bar and the canvas share this quota.
    private var classicLetterQuota = 0
    var classicCollectionProgress: CGFloat {
        guard mode == .classic else { return 0 }
        if classicLettersRemaining <= 0 {
            return hasWon ? 1 : 0
        }
        let goal = max(classicLetterQuota, 1)
        return CGFloat(goal - classicLettersRemaining) / CGFloat(goal)
    }
    /// The chain, head first. Always in reading order, since a letter only joins where it belongs.
    private var body: [BodyLetter] = []
    /// Letters that have been eaten but are still travelling down the body to their place.
    private var swallowing: [Swallowed] = []
    private var bodyLength: CGFloat = 0

    // MARK: State

    /// Visible screen size. The snake lives in `worldSize`; this is just the camera window.
    private(set) var viewportSize: CGSize = .zero
    private var head: CGPoint = .zero
    private var heading: CGFloat = .pi
    private var speed: CGFloat = 0
    /// Polyline of the path the head has taken (oldest → newest). Tip is always the live head.
    private var trail: [CGPoint] = []
    /// Heading recorded at each trail sample — used for smooth letter rotation.
    private var trailHeadings: [CGFloat] = []
    private var lastTimestamp: TimeInterval?

    /// Target heading from the latest drag. Latches after a brief flick until the snake aligns.
    @ObservationIgnored
    var desiredHeading: CGFloat?

    private var boostUntil: TimeInterval = 0
    private var boostReadyAt: TimeInterval = 0
    private var brakeUntil: TimeInterval = 0
    private var brakeReadyAt: TimeInterval = 0
    /// Drives the boost button. Flips only when cooldown starts or ends.
    private(set) var canBoost = true
    /// Drives dimming of the brake; double-tap still goes through `tryBrake()`.
    private(set) var canBrake = true

    /// Drawn every TimelineView tick; ignored by Observation so per-frame updates don't thrash SwiftUI.
    @ObservationIgnored
    private(set) var glyphs: [Glyph] = []

    @ObservationIgnored
    private(set) var floaters: [Floater] = []

    /// Scratch list of the floaters near the camera, reused every frame.
    @ObservationIgnored
    private var activeFloaters: [Int] = []

    /// Headings sampled every `headingCacheStep` points back from the tip. Rebuilt once per frame.
    @ObservationIgnored
    private var headingCache: [CGFloat] = []

    /// Top-left of the camera in world space. Always centered on the head so the grid keeps scrolling.
    @ObservationIgnored
    private(set) var cameraOrigin: CGPoint = .zero

    private(set) var isDead = false
    /// Seconds of collision immunity after an ad continue.
    @ObservationIgnored
    private var continueGraceRemaining: TimeInterval = 0
    /// Banner after a win or a snap; cleared on a fresh run.
    private(set) var epitaph: String?

    /// Slots of `word` a collected letter has claimed, whether or not it has reached its place yet.
    private(set) var revealedSlots: Set<Int> = []
    private(set) var hasWon = false
    /// The chain keeps slithering on a looping S after the win overlay is up.
    @ObservationIgnored
    private var victoryParadeActive = false
    /// Drag heading for the win beat, before the S-weave is added.
    @ObservationIgnored
    private var victoryBaseHeading: CGFloat = 0
    @ObservationIgnored
    private var victoryTravel: CGFloat = 0
    @ObservationIgnored
    private(set) var fireworkCubes: [FireworkCube] = []
    @ObservationIgnored
    private var nextFireworkAt: TimeInterval = 0
    @ObservationIgnored
    private var fireworkLetterIndex = 0
    /// True while a settled incorrect letter can be spat. Drives the purge button.
    private(set) var canPurge = false
    /// Index of the swell currently travelling from mid-chain toward the tail.
    private var purgeWaveIndex: Int?
    /// Time Attack: spit on the next simulation tick so the purge button never mutates the
    /// chain during a SwiftUI view update (which was crashing when the button was mashed).
    @ObservationIgnored
    private var pendingTimeAttackPurge = false

    /// Simulation rate while a hint is showing, and during the win parade.
    @ObservationIgnored
    var timeScale: CGFloat = 1

    /// Called once per letter swallowed from the field or a hint. `true` when the letter belongs in the word.
    @ObservationIgnored
    var onLetterSwallowed: ((Bool) -> Void)?

    /// Called once per letter the mouth takes off the field.
    @ObservationIgnored
    var onLetterEaten: (() -> Void)?

    /// Called once per win-screen firework burst.
    @ObservationIgnored
    var onFireworkBurst: (() -> Void)?

    /// Time Attack: a dictionary word just left the chain.
    @ObservationIgnored
    var onWordScored: ((String) -> Void)?

    /// Last prefix length already flagged for an empty decoy set, so the warning fires once.
    private var loggedEmptyDecoyPrefix: Int?

    /// Bumped whenever Time Attack picks a new set of plausible branches, so nearby letters remint.
    private var mixGeneration = 0
    /// Every playable next letter of the live Time Attack prefix. Empty until the prefix is known.
    private var timeAttackIntendedLetters: [Character] = []
    /// Mix prefixes last stamped for Time Attack (chain seed and optional new-start).
    private var lastMixPrefixes: [[Character]] = []
    /// Per-frame clock; ignored so the HUD can read it without rebuilding the playfield.
    @ObservationIgnored
    private var timeAttackElapsed: TimeInterval = 0
    private var timeAttackDuration: TimeInterval = 60
    /// Letters from the head already locked into scored words. They stay on the chain.
    private var timeAttackCommittedCount = 0
    /// Word currently glowing; visual only — letters are already locked.
    private var pendingTimeAttackWordLength: Int?
    /// Classic clear burst, using the same glow as a Time Attack word.
    private var pendingClassicClearGlow = false

    init(
        mode: GameMode = .dailyWord,
        word: [Character]? = nil,
        seedLength: Int = 1,
        fontSize: CGFloat = 48,
        isTutorial: Bool = false
    ) {
        font = UIFont(name: "Helvetica-Bold", size: fontSize) ?? .boldSystemFont(ofSize: fontSize)
        self.mode = mode
        self.isTutorial = isTutorial
        cruiseSpeed = isTutorial ? SnakeSpeed.tutorial : SnakeSpeed.playCruise(for: mode)
        switch mode {
        case .dailyWord:
            let chosen = word ?? WordBank.shared.next()
            self.word = chosen
            self.seedLength = min(max(seedLength, 1), chosen.count)
        case .timeAttack:
            self.word = []
            self.seedLength = 1
            timeAttackDuration = mode.runDuration ?? 60
            timeRemainingSeconds = Int(timeAttackDuration)
        case .classic:
            self.word = []
            self.seedLength = 1
        }
        resetProgress()
    }

    // MARK: Word

    /// Head is the first letter of the word; every other letter has to be eaten.
    private func resetProgress() {
        swallowing = []
        purgeWaveIndex = nil
        pendingTimeAttackPurge = false
        letterHintsUsed = 0
        remainingWhenLetterHintsStarted = nil
        wordsScored = []
        isTimeUp = false
        mixGeneration = 0
        timeAttackIntendedLetters = []
        lastMixPrefixes = []
        timeAttackElapsed = 0
        pendingTimeAttackWordLength = nil
        pendingClassicClearGlow = false
        classicLettersRemaining = mode == .classic ? classicRunLetterGoal : 0
        classicLetterQuota = classicLettersRemaining
        timeAttackCommittedCount = 0
        if mode == .timeAttack {
            timeAttackDuration = mode.runDuration ?? 60
            timeRemainingSeconds = Int(timeAttackDuration)
            hasWon = false
            revealedSlots = []
            word = []
            plantTimeAttackHead(isTutorial ? "c" : timeAttackSeedLetter())
        } else if mode == .classic {
            hasWon = false
            revealedSlots = []
            word = []
            plantTimeAttackHead(floaterAlphabet.randomElement() ?? "a")
        } else {
            hasWon = seedLength >= word.count
            revealedSlots = Set(0 ..< seedLength)
            body = word.prefix(seedLength).enumerated().map { slot, character in
                BodyLetter(
                    character: character,
                    slot: slot,
                    width: Self.width(of: character, in: font),
                    offset: 0,
                    bulge: 1,
                    emergence: 1,
                    opacity: LetterMatch.placed.opacity,
                    opacityHold: 0,
                    departure: nil
                )
            }
        }
        rebuildBody()
        spaceLetters()
        refreshCanPurge()
        refreshDisplayedChain()
        if mode == .timeAttack, viewportSize != .zero {
            retargetTimeAttackBranches()
        }
    }

    /// A letter that can open at least one playable 3–12 letter word, not a random alphabet draw.
    private func timeAttackSeedLetter() -> Character {
        let sampled = lexicon.samplePlausibleWords(
            after: [],
            count: 3,
            minLength: mode.minimumWordLength,
            maxLength: mode.maximumWordLength
        )
        if let letter = sampled.randomElement()?.first {
            return letter
        }
        return floaterAlphabet.randomElement() ?? "a"
    }

    private func plantTimeAttackHead(_ character: Character) {
        body = [
            BodyLetter(
                character: character,
                slot: 0,
                width: Self.width(of: character, in: font),
                offset: 0,
                bulge: 1,
                emergence: 1,
                opacity: LetterMatch.placed.opacity,
                opacityHold: 0,
                departure: nil
            )
        ]
    }

    /// The earliest slot this letter could still fill, or nil once the word has no room left for it.
    /// A second `n` in "snakespeare" finds nothing, because the only `n` is already claimed.
    private func claimableSlot(for character: Character) -> Int? {
        word.indices.first { slot in
            word[slot] == character && !revealedSlots.contains(slot)
        }
    }

    /// True when every letter still missing at the first letter-hint was then given by hint.
    private var copiedEveryRemainingLetter: Bool {
        guard let remaining = remainingWhenLetterHintsStarted, remaining > 0 else { return false }
        return letterHintsUsed == remaining
    }

    /// Letters still committed to the chain. A letter already leaving — shoved or purged — is not.
    private var stayingCount: Int {
        body.count(where: { $0.departure == nil && !$0.isPurging })
    }

    /// Consecutive letters of the intended word collected from the start, ignoring junk on the tail.
    /// A snake that reads "heam" still has prefix "hea" if `m` never belonged.
    private var sequentialPrefixLength: Int {
        if mode == .timeAttack {
            return timeAttackPrefix.count
        }
        var length = 0
        while length < word.count, revealedSlots.contains(length) {
            length += 1
        }
        return length
    }

    private func timeAttackSequence() -> [Character] {
        body.compactMap { letter in
            (letter.departure == nil && !letter.isPurging) ? letter.character : nil
        }
    }

    private func timeAttackUnscoredSequence() -> [Character] {
        Array(timeAttackSequence().dropFirst(timeAttackCommittedCount))
    }

    /// Longest prefix of the unscored tail that can still become a playable 3–12 letter word.
    private var timeAttackPrefix: [Character] {
        timeAttackWalkPrefix(timeAttackUnscoredSequence())
    }

    /// One hyphenated 3–5 letter everyday completion longer than the live prefix, or nil when none exist.
    var timeAttackTutorialHintLine: String? {
        guard mode == .timeAttack else { return nil }
        guard !timeAttackTutorialNeedsPurge else { return nil }
        let prefix = timeAttackTutorialHintPrefix
        guard !prefix.isEmpty else { return nil }
        let minLength = max(mode.minimumWordLength, prefix.count + 1)
        let maxLength = 5
        guard minLength <= maxLength else { return nil }
        guard let word = lexicon.easiestPlayableCompletion(
            after: prefix,
            minLength: minLength,
            maxLength: maxLength
        ) else { return nil }
        return hyphenated(word)
    }

    /// Extra letters on the tail (or a dead-end prefix) so no 3–12 letter word can still be formed.
    var timeAttackTutorialNeedsPurge: Bool {
        guard mode == .timeAttack else { return false }
        let letters = timeAttackUnscoredSequence() + swallowing.map(\.character)
        guard letters.count > 1 else { return false }
        let chain = timeAttackWalkPrefix(letters)
        let minLen = mode.minimumWordLength
        let maxLen = mode.maximumWordLength
        if letters.count == chain.count {
            return !lexicon.canReachPlayableWord(chain, minLength: minLen, maxLength: maxLen)
        }
        if !wordsScored.isEmpty {
            let extra = Array(letters.dropFirst())
            let extraWalk = timeAttackWalkPrefix(extra)
            if extra.count == extraWalk.count,
               lexicon.canReachPlayableWord(extraWalk, minLength: minLen, maxLength: maxLen) {
                return false
            }
        }
        return true
    }

    /// Chain prefix while it still continues; after a leftover seed plus a new start (`cat` then `b`), the fresh word.
    private var timeAttackTutorialHintPrefix: [Character] {
        let letters = timeAttackUnscoredSequence()
        let chain = timeAttackWalkPrefix(letters)
        if letters.count > chain.count, let fresh = timeAttackFreshPrefix {
            return fresh
        }
        return chain
    }

    private func hyphenated(_ word: [Character]) -> String {
        word.map(String.init).joined(separator: "-")
    }

    /// After a word scores, letters behind the leftover seed can start a fresh word.
    private var timeAttackFreshPrefix: [Character]? {
        guard !wordsScored.isEmpty else { return nil }
        let letters = timeAttackUnscoredSequence()
        guard letters.count > 1 else { return nil }
        let fresh = timeAttackWalkPrefix(Array(letters.dropFirst()))
        return fresh.isEmpty ? nil : fresh
    }

    private var timeAttackMixPrefixes: [[Character]] {
        let letters = timeAttackUnscoredSequence()
        let chain = timeAttackWalkPrefix(letters)
        guard !wordsScored.isEmpty else { return [chain] }
        // After any scored word, a newly eaten letter can start a fresh word (`zoo` + `m`)
        // even when the leftover seed plus that letter is also a real prefix (`om`).
        if letters.count <= 1 {
            return [chain, []]
        }
        let fresh = timeAttackWalkPrefix(Array(letters.dropFirst()))
        var prefixes = [chain]
        if !fresh.isEmpty {
            prefixes.append(fresh)
        }
        return prefixes
    }

    private func timeAttackWalkPrefix(_ letters: [Character]) -> [Character] {
        var prefix: [Character] = []
        let minLen = mode.minimumWordLength
        let maxLen = mode.maximumWordLength
        for character in letters {
            let next = prefix + [character]
            guard lexicon.canReachPlayableWord(next, minLength: minLen, maxLength: maxLen) else { break }
            prefix = next
        }
        return prefix
    }

    /// 0 opening, 1 middle, 2 final third of the Time Attack clock.
    private var timeAttackPhase: Int {
        guard mode == .timeAttack else { return 0 }
        let remaining = max(timeAttackDuration - timeAttackElapsed, 0)
        if remaining > timeAttackDuration * 2 / 3 { return 0 }
        if remaining > timeAttackDuration / 3 { return 1 }
        return 2
    }

    private var mixCorrectShare: Double {
        if isTutorial {
            return mode == .timeAttack ? timeAttackTutorialMixCorrectShare : tutorialMixCorrectShare
        }
        return mode == .timeAttack ? timeAttackMixCorrectShare : baselineMixCorrectShare
    }

    private var mixDecoyShare: Double {
        // Time Attack has no single target word: every playable continuation is "correct".
        if mode == .timeAttack { return 0 }
        return isTutorial ? tutorialMixDecoyShare : baselineMixDecoyShare
    }

    private var floaterLife: CGFloat {
        guard mode == .timeAttack else { return .infinity }
        switch timeAttackPhase {
        case 2: return 3.5
        case 1: return 5.5
        default: return 8
        }
    }

    /// Takes a letter in. It travels down the inside of the chain out of sight, and only shows up
    /// once it reaches the place it belongs.
    private func swallow(_ character: Character) {
        guard !hasWon, !isDead, !isTimeUp else { return }

        if mode == .timeAttack {
            swallowTimeAttack(character)
            return
        }

        if mode == .classic {
            swallowClassic(character)
            return
        }

        let slot = claimableSlot(for: character)
        // A letter that cannot sit in the word, eaten when the chain is already at full length,
        // used to ride down the body before the snap. Collapse as soon as the head meets it.
        if slot == nil {
            let staying = stayingCount + swallowing.count + 1
            if staying >= word.count {
                onLetterSwallowed?(false)
                die()
                return
            }
        }

        onLetterSwallowed?(slot != nil)

        if let slot {
            revealedSlots.insert(slot)
        }

        swallowing.append(Swallowed(character: character, slot: slot, travel: 0, passed: 0))
        refreshCanPurge()

        if revealedSlots.count == word.count {
            hasWon = true
            desiredHeading = nil
            canBoost = false
            canBrake = false
            boostUntil = 0
            brakeUntil = 0
            setVictoryCopy(
                copiedEveryRemainingLetter
                    ? GameOverCopy.copiedWinLine()
                    : GameOverCopy.winLine()
            )
            if !isTutorial {
                WordBank.shared.recordWin(for: word)
            }
        }
    }

    private func swallowClassic(_ character: Character) {
        let slot = body.count + swallowing.count
        swallowing.append(Swallowed(character: character, slot: slot, travel: 0, passed: 0))
        classicLettersRemaining = max(classicLettersRemaining - 1, 0)
        refreshCanPurge()
        if classicLettersRemaining == 0 {
            winClassic()
        }
    }

    private func swallowTimeAttack(_ character: Character) {
        let minLen = mode.minimumWordLength
        let maxLen = mode.maximumWordLength
        var continued = lexicon.canReachPlayableWord(
            timeAttackPrefix + [character],
            minLength: minLen,
            maxLength: maxLen
        )
        if !continued, !wordsScored.isEmpty {
            let letters = timeAttackUnscoredSequence()
            if letters.count <= 1 {
                continued = lexicon.canReachPlayableWord(
                    [character],
                    minLength: minLen,
                    maxLength: maxLen
                )
            } else if let fresh = timeAttackFreshPrefix {
                continued = lexicon.canReachPlayableWord(
                    fresh + [character],
                    minLength: minLen,
                    maxLength: maxLen
                )
            }
        }
        onLetterSwallowed?(continued)
        swallowing.append(
            Swallowed(
                character: character,
                slot: timeAttackCommittedCount + timeAttackUnscoredSequence().count + swallowing.count,
                travel: 0,
                passed: 0
            )
        )
        refreshCanPurge()
    }

    /// Re-measures how much trail the chain needs once it has grown. This is the length at rest;
    /// the spacing actually drawn is redone every frame by `spaceLetters()`.
    private func rebuildBody() {
        bodyLength = body.reduce(0) { $0 + $1.width + tracking } * liveGlyphScale
    }

    /// How big a letter is being drawn: the swell of a swallow squeezing past, the growth of a
    /// letter that is still being pushed out of the one ahead of it, and a purge wave using the
    /// same swell.
    private func drawnScale(of letter: BodyLetter) -> CGFloat {
        let swallow = sin(.pi * letter.bulge)
        let purge = sin(.pi * letter.purgePulse)
        let celebrate = sin(.pi * letter.wordGlow)
        let swell = 1 + swallowBulge * max(swallow, purge, celebrate * 0.55)
        return swell * Self.easeOut(letter.emergence) * liveGlyphScale
    }

    /// Larger letters only while the win parade is running. Play size stays 48pt.
    private let victoryGlyphBoost: CGFloat = 1.55
    private var liveGlyphScale: CGFloat {
        victoryParadeActive ? victoryGlyphBoost : 1
    }

    /// Spaces the chain by how big each letter is being drawn this instant, so the clear run between
    /// neighbours stays even on a straight: a letter that swells pushes the ones behind it along
    /// instead of closing on them, and one growing into place opens its own gap. A pair sitting on
    /// a bend gets a little extra tracking that drops away once they leave the curve. The head stays
    /// pinned to the mouth, so the snake never loses ground by digesting.
    private func spaceLetters() {
        guard !body.isEmpty else { return }

        body[0].offset = body[0].width / 2
        var edge = body[0].offset + body[0].width * drawnScale(of: body[0]) / 2

        for index in 1 ..< body.count {
            let half = body[index].width * drawnScale(of: body[index]) / 2
            let place = edge + tracking + extraTrackingAtBend(around: edge) + half
            edge = place + half
            // A letter being shoved out drifts on past its place without dragging the chain back.
            let shove = body[index].departure.map { departureSlide * Self.easeOut($0) } ?? 0
            body[index].offset = place + shove
        }
    }

    /// Letters queue by the slot they claim; anything the word can't place sorts behind the lot.
    private func sortKey(_ letter: BodyLetter) -> Int {
        letter.slot ?? (mode == .timeAttack || mode == .classic ? timeAttackCommittedCount + timeAttackSlotCeiling : word.count)
    }

    /// Where a travelling letter belongs in the chain as it stands: behind everything that outranks
    /// it, ahead of everything it outranks. Equal rank means the newcomer stops in front, so the
    /// latest mistake rides ahead of the ones already stuck at the tail.
    private func restingPlace(of letter: Swallowed) -> Int {
        if mode == .timeAttack || mode == .classic {
            return max(body.count, 1)
        }
        let key = letter.slot ?? word.count
        let place = body.firstIndex { sortKey($0) >= key } ?? body.count
        // Never ahead of the head, which the snake is steering with.
        return max(place, 1)
    }

    private func matchOf(_ index: Int) -> LetterMatch {
        if mode == .timeAttack || mode == .classic { return .placed }
        guard let slot = body[index].slot else { return .foreign }
        let placesAhead = body.indices.count { sortKey(body[$0]) < slot }
        return slot == placesAhead ? .placed : .adrift
    }

    private func advanceChain(step: CGFloat) {
        guard !body.isEmpty else { return }
        performPendingTimeAttackPurge()

        for index in body.indices {
            body[index].bulge = min(1, body[index].bulge + step / swallowBulgeDuration)
            body[index].emergence = min(1, body[index].emergence + step / emergenceDuration)
            body[index].purgePulse = min(1, body[index].purgePulse + step / purgeBulgeDuration)
        }

        advanceSwallows(step: step)
        releaseDepartures(step: step)
        advancePurge()
        fadeLetters(step: step)
        advanceWordGlow(step: step)
        spaceLetters()
        refreshCanPurge()
        refreshDisplayedChain()
    }

    private func advanceWordGlow(step: CGFloat) {
        guard pendingTimeAttackWordLength != nil || pendingClassicClearGlow else { return }
        var stillGlowing = false
        for index in body.indices where body[index].wordGlow > 0 && body[index].wordGlow < 1 {
            body[index].wordGlow = min(1, body[index].wordGlow + step / wordGlowDuration)
            if body[index].wordGlow < 1 {
                stillGlowing = true
            }
        }
        if !stillGlowing {
            if pendingClassicClearGlow {
                pendingClassicClearGlow = false
                for index in body.indices where body[index].wordGlow >= 1 {
                    body[index].wordGlow = 0
                }
                return
            }
            if pendingTimeAttackWordLength != nil {
                pendingTimeAttackWordLength = nil
                for index in body.indices where body[index].wordGlow >= 1 {
                    body[index].wordGlow = 0
                }
                scanTimeAttackWords()
            }
        }
    }

    private func refreshDisplayedChain() {
        guard mode == .timeAttack else { return }
        let next = timeAttackSequence()
        if next != chainLetters {
            chainLetters = next
        }
    }

    /// Walks each swallowed letter down the chain a letter at a time. Every letter it squeezes past
    /// swells and settles again, so from outside all that shows is a lump travelling down the body
    /// — and then the letter itself, pushed out into the gap where it belongs.
    private func advanceSwallows(step: CGFloat) {
        guard !swallowing.isEmpty else { return }
        var didArrive = false
        let handoff = 0.5 + swallowScaleDownHandoff * 0.5

        var index = 0
        while index < swallowing.count {
            let place = restingPlace(of: swallowing[index])

            if swallowing[index].passed == 0, !body.isEmpty {
                body[0].bulge = 0
                swallowing[index].passed = 1
            }

            while swallowing[index].passed < place {
                let passed = swallowing[index].passed
                guard passed >= 1, passed < body.count else { break }
                let previous = passed - 1
                guard body[previous].bulge >= handoff else { break }
                body[passed].bulge = 0
                swallowing[index].passed += 1
            }

            swallowing[index].travel = CGFloat(swallowing[index].passed)

            let last = place - 1
            let previousReady = last < 0 || body[last].bulge >= handoff
            guard swallowing[index].passed >= place, previousReady else {
                index += 1
                continue
            }

            settle(swallowing.remove(at: index), at: place)
            didArrive = true
        }

        if didArrive {
            rebuildBody()
            if mode == .timeAttack, swallowing.isEmpty {
                scanTimeAttackWords()
            }
        }
    }

    /// Drops an arrived letter into the chain. It starts with no size at all, tucked against the
    /// letter ahead, so it grows out into a gap of its own making rather than appearing in one — and
    /// at full strength, so its standing reads as it fades in.
    private func settle(_ letter: Swallowed, at place: Int) {
        guard place >= 1, place <= body.count, body.indices.contains(place - 1) else { return }
        body.insert(
            BodyLetter(
                character: letter.character,
                slot: letter.slot,
                width: Self.width(of: letter.character, in: font),
                offset: body[place - 1].offset,
                bulge: 0,
                emergence: 0,
                opacity: 1,
                opacityHold: opacityHoldDuration,
                departure: nil
            ),
            at: place
        )

        // Anything behind now has one more letter ahead of it to squeeze past.
        for index in swallowing.indices where swallowing[index].passed >= place {
            swallowing[index].passed += 1
            swallowing[index].travel += 1
        }
        if let wave = purgeWaveIndex, place <= wave {
            purgeWaveIndex = wave + 1
        }

        if letter.slot != nil, mode == .dailyWord {
            shoveOutJunk()
        }
    }

    /// Every letter that earns a place in the word shoulders one that never belonged out the back.
    /// The one nearest the tail goes first, since a newer mistake rides ahead of the older ones.
    private func shoveOutJunk() {
        guard let index = body.lastIndex(where: { $0.slot == nil && $0.departure == nil && !$0.isPurging }) else { return }
        body[index].departure = 0
    }

    /// Slides the shoved letters clear, then hands each one back to the field where it came from.
    private func releaseDepartures(step: CGFloat) {
        var didLeave = false

        for index in body.indices.reversed() {
            guard let departure = body[index].departure else { continue }
            let moved = departure + step / departureDuration
            if moved < 1 {
                body[index].departure = moved
                continue
            }
            spit(body[index], from: index)
            body.remove(at: index)
            didLeave = true
        }

        guard didLeave else { return }
        // Letters still on their way down have one less to squeeze past.
        for index in swallowing.indices {
            swallowing[index].passed = min(swallowing[index].passed, body.count)
            swallowing[index].travel = CGFloat(swallowing[index].passed)
        }
        rebuildBody()
    }

    /// Puts a letter that has been pushed clear back into the field, still travelling the way it left.
    private func spit(_ letter: BodyLetter, from index: Int) {
        guard let exit = index < glyphs.count ? glyphs[index] : glyphs.last else { return }
        floaters.append(makePurgedFloater(character: letter.character, from: exit, speed: spitSpeed))
    }

    /// Oldest incorrect letter still on the chain — the first one the snake picked up,
    /// sitting at the tail behind every newer mistake.
    private var firstPurgeableIndex: Int? {
        if mode == .timeAttack {
            return timeAttackBodyPurgeIndex
        }
        return body.lastIndex { $0.slot == nil && $0.departure == nil && !$0.isPurging }
    }

    /// Tip letter past the live seed. Locked letters and the seed stay put; everything
    /// collected after the seed can be spat, including the very first pickup.
    private var timeAttackBodyPurgeIndex: Int? {
        let staying = body.indices.filter { body[$0].departure == nil && !body[$0].isPurging }
        // staying[0...committed] are locked letters + the live seed; anything after that can go.
        guard staying.count > timeAttackCommittedCount + 1 else { return nil }
        return staying.last
    }

    /// True when a mistake is on the chain or still travelling down it behind the seed.
    private var canPurgeTimeAttackMistake: Bool {
        if timeAttackBodyPurgeIndex != nil { return true }
        guard !swallowing.isEmpty else { return false }
        // Seed alone + one letter still in transit counts as purgeable.
        return timeAttackSequence().count + swallowing.count > timeAttackCommittedCount + 1
    }

    /// Letters given by hint after the six text clues; compared with `remainingWhenLetterHintsStarted` for the copied-win line.
    private var letterHintsUsed = 0
    /// Unclaimed slots at the first letter-hint tap. Nil until that tap.
    private var remainingWhenLetterHintsStarted: Int?

    /// After the six text clues are spent, a hint tap reveals the next unclaimed letter in order
    /// (left to right), swallowing it into the chain the same way a field letter would.
    @discardableResult
    func revealNextLetterFromHint() -> Character? {
        guard mode == .dailyWord else { return nil }
        guard !isDead, !hasWon else { return nil }
        guard let slot = word.indices.first(where: { !revealedSlots.contains($0) }) else { return nil }
        if remainingWhenLetterHintsStarted == nil {
            remainingWhenLetterHintsStarted = word.count - revealedSlots.count
        }
        letterHintsUsed += 1
        let character = word[slot]
        swallow(character)
        return character
    }

    /// Daily Word: starts a swallow-swell from mid-chain toward the tail, then drops that letter.
    /// Time Attack: queues an immediate spit for the next sim tick (no multi-frame wave), so a
    /// button mash cannot re-enter `@Observable` mid-update and crash on the first pickup.
    @discardableResult
    func tryPurge() -> Bool {
        guard mode != .classic else { return false }
        guard !isDead, !hasWon, !isTimeUp else { return false }
        guard purgeWaveIndex == nil else { return false }
        if mode == .timeAttack {
            guard !pendingTimeAttackPurge else { return false }
            guard canPurgeTimeAttackMistake else { return false }
            // Defer the spit to the next advance tick. Mutating `body` from the button
            // action re-entered TimelineView mid-update and crashed on repeated taps.
            pendingTimeAttackPurge = true
            refreshCanPurge()
            return true
        }
        guard let target = firstPurgeableIndex else { return false }
        startBodyPurge(at: target)
        return true
    }

    /// Runs a Time Attack purge queued by `tryPurge`, once we are safely inside the sim tick.
    private func performPendingTimeAttackPurge() {
        guard pendingTimeAttackPurge else { return }
        pendingTimeAttackPurge = false
        guard mode == .timeAttack, !isDead, !hasWon, !isTimeUp else {
            refreshCanPurge()
            return
        }
        if let target = timeAttackBodyPurgeIndex,
           body.indices.contains(target),
           target > timeAttackCommittedCount {
            finishPurge(at: target)
            return
        }
        if purgeSwallowingTail() {
            return
        }
        refreshCanPurge()
    }

    private func startBodyPurge(at target: Int) {
        guard body.indices.contains(target) else { return }
        body[target].isPurging = true
        let start = min(body.count / 2, target)
        body[start].purgePulse = 0
        purgeWaveIndex = start
        refreshCanPurge()
    }

    /// Spits a letter still travelling down the chain before it has joined the body.
    @discardableResult
    private func purgeSwallowingTail() -> Bool {
        guard canPurgeTimeAttackMistake, !swallowing.isEmpty else { return false }
        guard let removed = swallowing.popLast() else { return false }
        if !body.isEmpty {
            body[0].bulge = 1
        }
        rebuildBody()
        ejectSwallowed(removed)
        refreshCanPurge()
        retargetTimeAttackBranches()
        refreshNearbyFloaterLetters()
        refreshDisplayedChain()
        return true
    }

    private func ejectSwallowed(_ letter: Swallowed) {
        let exit = glyphs.last ?? glyphs.first
        guard let exit else { return }
        floaters.append(makePurgedFloater(character: letter.character, from: exit))
    }

    private func refreshCanPurge() {
        let purgeable: Bool
        switch mode {
        case .classic:
            purgeable = false
        case .timeAttack:
            purgeable = canPurgeTimeAttackMistake
        case .dailyWord:
            purgeable = firstPurgeableIndex != nil
        }
        let next = !isDead && !hasWon && !isTimeUp
            && purgeable
            && purgeWaveIndex == nil
            && !pendingTimeAttackPurge
        if canPurge != next {
            canPurge = next
        }
    }

    /// Same lump as a swallow, but it begins at the middle of the snake and runs to the tail, fast.
    private func advancePurge() {
        guard var wave = purgeWaveIndex else { return }
        guard let target = body.lastIndex(where: { $0.isPurging }), body.indices.contains(target) else {
            purgeWaveIndex = nil
            for index in body.indices where body[index].isPurging {
                body[index].isPurging = false
            }
            refreshCanPurge()
            return
        }
        wave = min(max(wave, 0), target)
        let handoff = 0.5 + swallowScaleDownHandoff * 0.5

        while wave < target {
            guard body.indices.contains(wave), body[wave].purgePulse >= handoff else { break }
            wave += 1
            guard body.indices.contains(wave) else {
                purgeWaveIndex = nil
                return
            }
            body[wave].purgePulse = 0
        }
        purgeWaveIndex = wave

        guard wave >= target, body[target].purgePulse >= 0.95 else { return }
        finishPurge(at: target)
    }

    private func finishPurge(at index: Int) {
        guard body.indices.contains(index) else {
            purgeWaveIndex = nil
            refreshCanPurge()
            return
        }
        ejectFromTail(body[index], at: index)
        body.remove(at: index)
        for swallowIndex in swallowing.indices {
            swallowing[swallowIndex].passed = min(swallowing[swallowIndex].passed, body.count)
            swallowing[swallowIndex].travel = CGFloat(swallowing[swallowIndex].passed)
        }
        rebuildBody()
        purgeWaveIndex = nil
        refreshCanPurge()
        if mode == .timeAttack {
            retargetTimeAttackBranches()
            refreshNearbyFloaterLetters()
            refreshDisplayedChain()
        }
    }

    /// Hands the tail letter back to the field, still travelling the way it was facing — out the back.
    private func ejectFromTail(_ letter: BodyLetter, at index: Int) {
        guard let exit = index < glyphs.count ? glyphs[index] : glyphs.last else { return }
        floaters.append(makePurgedFloater(character: letter.character, from: exit))
    }

    /// A purged letter stays a field letter. The mouth ignores it for a short grace, then it can be eaten again.
    private func makePurgedFloater(character: Character, from exit: Glyph, speed: CGFloat? = nil) -> Floater {
        let size = font.pointSize
        let startOpacity = mode == .dailyWord ? LetterMatch.foreign.opacity : purgeLetterOpacity
        let grace = mode == .timeAttack ? timeAttackPurgeGrace : purgeSwallowGrace
        let spit = speed ?? purgeSpitSpeed
        var castOff = Floater(
            character: character,
            position: exit.position,
            velocity: CGPoint(x: cos(exit.angle) * spit, y: sin(exit.angle) * spit),
            angle: randomFloaterTilt(),
            spin: CGFloat.random(in: -floaterDriftSpin...floaterDriftSpin),
            fontSize: size,
            radius: radius(for: size),
            isDebris: false,
            swallowGrace: grace,
            opacity: startOpacity
        )
        bounceOffRim(&castOff)
        return castOff
    }

    private func fadeLetters(step: CGFloat) {
        let mostPerFrame = step / opacityFadeDuration
        for index in body.indices {
            // Stay at full strength until the letter has grown into place and the hold has run out.
            if body[index].emergence < 1 {
                continue
            }
            if body[index].opacityHold > 0 {
                body[index].opacityHold = max(0, body[index].opacityHold - step)
                continue
            }
            // On the way out it comes back up to full, so it hands over to the field without a jump.
            let target = body[index].departure == nil ? matchOf(index).opacity : 1
            let difference = target - body[index].opacity
            body[index].opacity += min(max(difference, -mostPerFrame), mostPerFrame)
        }
    }

    // MARK: Lifecycle

    func configure(size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }

        let isFirstLayout = viewportSize == .zero
        if size != viewportSize {
            viewportSize = size
            if !victoryParadeActive {
                updateCamera()
            }
        }

        if isFirstLayout {
            reset(to: word)
        }
        if OverlayDebug.pinWinMenu {
            pinVictoryParadeForPreview()
        }
        if OverlayDebug.pinLossMenu {
            pinDefeatForPreview()
        }
    }

    /// Play modes follow the settings slider. Tutorials stay at `SnakeSpeed.tutorial`.
    func applyPlayCruiseSpeed(_ value: CGFloat) {
        guard !isTutorial else { return }
        let next = min(max(value.rounded(), SnakeSpeed.minimum), SnakeSpeed.maximum)
        cruiseSpeed = next
    }

    /// Debug: a Daily loss with the game-over overlay over the shattered field.
    func pinDefeatForPreview(word: [Character] = Array("snakespeare")) {
        guard viewportSize != .zero else { return }
        guard mode == .dailyWord else { return }
        if isDead, self.word == word { return }

        self.word = word
        swallowing = []
        let kept = Array(word.prefix(4))
        body = kept.enumerated().map { slot, character in
            BodyLetter(
                character: character,
                slot: slot,
                width: Self.width(of: character, in: font),
                offset: 0,
                bulge: 1,
                emergence: 1,
                opacity: LetterMatch.placed.opacity,
                opacityHold: 0,
                departure: nil
            )
        }
        revealedSlots = Set(kept.indices)
        hasWon = false
        desiredHeading = nil
        fillTrailBehindHead()
        layoutGlyphs()
        updateCamera()
        die(
            epitaph: GameOverCopy.line(
                collectedBeyondSeed: max(0, kept.count - seedLength),
                snakeLetters: kept.count,
                remaining: word.count - kept.count
            )
        )
    }

    /// Debug: full word on the chain, win overlay up, S-slither under it.
    func pinVictoryParadeForPreview(word: [Character] = Array("snakespeare")) {
        guard viewportSize != .zero else { return }
        guard mode == .dailyWord else { return }
        if victoryParadeActive, self.word == word { return }

        self.word = word
        swallowing = []
        body = word.enumerated().map { slot, character in
            BodyLetter(
                character: character,
                slot: slot,
                width: Self.width(of: character, in: font),
                offset: 0,
                bulge: 1,
                emergence: 1,
                opacity: LetterMatch.placed.opacity,
                opacityHold: 0,
                departure: nil
            )
        }
        revealedSlots = Set(word.indices)
        hasWon = true
        canBoost = false
        canBrake = false
        desiredHeading = nil
        setVictoryCopy(GameOverCopy.winLine())
        fillTrailBehindHead()
        layoutGlyphs()
        updateCamera()
    }

    /// Pass a word to replay it (free daily). Omit to deal a new one (Pro).
    func reset(to word: [Character]? = nil, mode: GameMode? = nil) {
        guard viewportSize != .zero else { return }
        isDead = false
        isTimeUp = false
        continueGraceRemaining = 0
        epitaph = nil
        victoryParadeActive = false
        victoryBaseHeading = 0
        victoryTravel = 0
        fireworkCubes = []
        nextFireworkAt = 0
        fireworkLetterIndex = 0
        desiredHeading = nil
        lastTimestamp = nil
        boostUntil = 0
        boostReadyAt = 0
        brakeUntil = 0
        brakeReadyAt = 0
        canBoost = true
        canBrake = true
        timeScale = 1
        speed = cruiseSpeed
        heading = .pi
        if let mode {
            self.mode = mode
        }
        if self.mode == .timeAttack || self.mode == .classic {
            self.word = []
        } else if let word {
            self.word = word
        } else {
            self.word = WordBank.shared.next(avoiding: self.word)
        }
        loggedEmptyDecoyPrefix = nil
        resetProgress()
        // Spawn at the center of the world so the body has room in every direction.
        head = worldCenter
        fillTrailBehindHead()
        updateCamera()
        layoutGlyphs()
        // Relayout the field each run. Time Attack plants the opening view only so the tap
        // is instant; the rest of the world fills in over the following frames.
        switch self.mode {
        case .timeAttack:
            spawnTimeAttackOpeningField()
        case .classic:
            spawnClassicField()
        case .dailyWord:
            spawnFloaters()
            populateOpeningView()
        }
        // First view of this run: stamp the mix on (and just around) the camera before anything draws.
        if self.mode != .classic, !PreviewHost.isActive {
            refreshNearbyFloaterLetters(includingOnScreen: true)
        }
    }

    /// Typical world spacing of the 2,400-letter field.
    private var packedFloaterSpacing: CGFloat {
        let limit = worldRadius - 80
        let area = CGFloat.pi * limit * limit
        return sqrt((2 * area) / (CGFloat(fieldLetterCount) * sqrt(3)))
    }

    /// Radius of the empty corridor around the snake at spawn, including the largest letter.
    private var openingKeepoutRadius: CGFloat {
        radius(for: font.pointSize) + radius(for: floaterMaxSize) + floaterGap + openingPathClearance
    }

    /// Body of the snake, then a line from the mouth out through the opening view along its heading.
    /// Letters on that strip are swallowed on contact, so spawn has to leave it empty.
    private func openingKeepoutSegments() -> [(CGPoint, CGPoint)] {
        var points: [CGPoint] = glyphs.map(\.position)
        if points.isEmpty {
            points = [head]
        }
        var segments = Array(zip(points, points.dropFirst()))
        let reach = hypot(viewportSize.width, viewportSize.height)
        segments.append(
            (
                head,
                CGPoint(
                    x: head.x + cos(heading) * reach,
                    y: head.y + sin(heading) * reach
                )
            )
        )
        return segments
    }

    private func isInOpeningKeepout(_ point: CGPoint, extra: CGFloat = 0) -> Bool {
        let limit = openingKeepoutRadius + extra
        return openingKeepoutSegments().contains { a, b in
            distance(from: point, toSegment: a, b) < limit
        }
    }

    /// Keeps the snake and the heading it starts on empty, then borrows far-away
    /// letters so only the screen rim has something to swim toward.
    private func populateOpeningView() {
        guard viewportSize.width > 0, viewportSize.height > 0, !floaters.isEmpty else { return }

        let view = CGRect(origin: cameraOrigin, size: viewportSize)
        let visible = view.insetBy(dx: -floaterMaxSize, dy: -floaterMaxSize)
        let spacing = openingLetterSpacing
        let jitter = spacing * 0.16
        let sites = hexSites(
            in: view.insetBy(dx: 28, dy: 28),
            spacing: spacing,
            jitter: jitter
        ).filter { site in
            guard !isInOpeningKeepout(site) else { return false }
            let toEdge = min(
                site.x - view.minX,
                view.maxX - site.x,
                site.y - view.minY,
                view.maxY - site.y
            )
            return toEdge <= activeOpeningEdgeBand
        }

        var used = Set<Int>()
        var empty: [CGPoint] = []
        let occupy = spacing * 0.42

        for site in sites {
            var nearest: Int?
            var nearestSquared = occupy * occupy
            for index in floaters.indices where !used.contains(index) {
                guard !floaters[index].isDebris else { continue }
                guard !isInOpeningKeepout(floaters[index].position, extra: floaters[index].radius) else {
                    continue
                }
                let dx = floaters[index].position.x - site.x
                let dy = floaters[index].position.y - site.y
                let squared = dx * dx + dy * dy
                if squared < nearestSquared {
                    nearestSquared = squared
                    nearest = index
                }
            }
            if let nearest {
                used.insert(nearest)
            } else {
                empty.append(site)
            }
        }

        var donors = floaters.indices.filter { !used.contains($0) && !floaters[$0].isDebris }
        donors.sort { a, b in
            let aBlocking = visible.contains(floaters[a].position)
                || isInOpeningKeepout(floaters[a].position, extra: floaters[a].radius)
            let bBlocking = visible.contains(floaters[b].position)
                || isInOpeningKeepout(floaters[b].position, extra: floaters[b].radius)
            if aBlocking != bBlocking { return aBlocking && !bBlocking }
            let aFar = hypot(floaters[a].position.x - head.x, floaters[a].position.y - head.y)
            let bFar = hypot(floaters[b].position.x - head.x, floaters[b].position.y - head.y)
            return aFar > bFar
        }

        for (site, index) in zip(empty, donors) {
            floaters[index].position = site
            floaters[index].mixedForPrefixLength = nil
            floaters[index].mixedGeneration = nil
            used.insert(index)
        }

        for index in floaters.indices where !used.contains(index) {
            guard !floaters[index].isDebris else { continue }
            let onScreen = visible.contains(floaters[index].position)
            let blocking = isInOpeningKeepout(floaters[index].position, extra: floaters[index].radius)
            if onScreen || blocking {
                recycle(index)
            }
        }
    }

    /// Hex lattice points inside `bounds`, each nudged by up to `jitter`.
    private func hexSites(in bounds: CGRect, spacing: CGFloat, jitter: CGFloat) -> [CGPoint] {
        guard bounds.width > 0, bounds.height > 0, spacing > 0 else { return [] }

        let rowHeight = spacing * sqrt(3) / 2
        let rows = Int((bounds.height / rowHeight).rounded(.up)) + 1
        let cols = Int((bounds.width / spacing).rounded(.up)) + 1
        var sites: [CGPoint] = []
        sites.reserveCapacity((rows + 1) * (cols + 1))

        for row in 0...rows {
            let y = bounds.minY + CGFloat(row) * rowHeight
            let xShift: CGFloat = row.isMultiple(of: 2) ? 0 : spacing / 2
            for col in 0...cols {
                let x = bounds.minX + CGFloat(col) * spacing + xShift
                let site = CGPoint(
                    x: x + CGFloat.random(in: -jitter...jitter),
                    y: y + CGFloat.random(in: -jitter...jitter)
                )
                guard bounds.contains(site) else { continue }
                let dx = site.x - worldCenter.x
                let dy = site.y - worldCenter.y
                let limit = worldRadius - 80
                guard dx * dx + dy * dy <= limit * limit else { continue }
                sites.append(site)
            }
        }
        return sites
    }

    /// Shift wall-clock boost/brake timers so a pause overlay does not burn duration or cooldown.
    func absorbIdle(until timestamp: TimeInterval) {
        guard let last = lastTimestamp else {
            lastTimestamp = timestamp
            return
        }
        let skipped = max(timestamp - last, 0)
        lastTimestamp = timestamp
        guard skipped > 0 else { return }
        if boostUntil > last { boostUntil += skipped }
        if boostReadyAt > last { boostReadyAt += skipped }
        if brakeUntil > last { brakeUntil += skipped }
        if brakeReadyAt > last { brakeReadyAt += skipped }
        refreshSpeedButtons(at: timestamp)
    }

    func advance(to timestamp: TimeInterval) {
        guard viewportSize != .zero else { return }
        guard let last = lastTimestamp else {
            lastTimestamp = timestamp
            return
        }
        lastTimestamp = timestamp

        // Cap the step so a stall (or a backgrounded app) can't teleport the head.
        // `timeScale` is applied after the cap so a hint can slow the world without stretching hitch recovery.
        let step = CGFloat(min(max(timestamp - last, 0), 1.0 / 30.0)) * max(timeScale, 0)
        guard step > 0 else { return }

        updateFloaters(step: step)
        if !hasWon {
            fillTimeAttackFieldIfNeeded()
        }
        guard !isDead else { return }

        if mode == .timeAttack, !hasWon, !isDead {
            // Brake crawls the snake in speed, not timeScale — scale the clock to match.
            let clockStep = timestamp < brakeUntil
                ? TimeInterval(step) * TimeInterval(brakeSpeedFactor)
                : TimeInterval(step)
            tickTimeAttack(step: clockStep)
        }

        // Daily, Time Attack, and Classic then pick up a looping S-slither under the win overlay.
        if victoryParadeActive {
            advanceVictoryParade(step: step)
        } else if !hasWon, !isTimeUp {
            // Always cruise at a steady speed. Drag direction only steers — never chases a point.
            // Turn rate stays capped by turnRadius; a latched flick keeps steering until aligned.
            if let desiredHeading {
                let turnLimit = min(maxTurnRate, max(speed, cruiseSpeed) / turnRadius) * step
                let difference = Self.normalizedAngle(desiredHeading - heading)
                heading += min(max(difference, -turnLimit), turnLimit)
                if abs(Self.normalizedAngle(desiredHeading - heading)) < 0.02 {
                    self.desiredHeading = nil
                }
            }

            refreshSpeedButtons(at: timestamp)

            let targetSpeed: CGFloat
            if timestamp < brakeUntil {
                targetSpeed = cruiseSpeed * brakeSpeedFactor
            } else if timestamp < boostUntil {
                targetSpeed = boostSpeed
            } else {
                targetSpeed = cruiseSpeed
            }
            let speedStep = acceleration * step
            speed += min(max(targetSpeed - speed, -speedStep), speedStep)
            // Cruise never drops below 85%; a brake is allowed to crawl to its target.
            speed = max(speed, min(targetSpeed, cruiseSpeed * 0.85))

            if continueGraceRemaining > 0 {
                continueGraceRemaining = max(0, continueGraceRemaining - TimeInterval(step))
            }

            head.x += cos(heading) * speed * step
            head.y += sin(heading) * speed * step
            updateCamera()

            if isOutOfWorld(head) {
                if continueGraceRemaining > 0 {
                    clampHeadInsideWorld()
                } else {
                    die()
                    return
                }
            }

            updateTrail(with: head)
        }

        if hasWon {
            advanceFireworks(step: step, now: timestamp)
        }

        rebuildHeadingCache()
        advanceChain(step: step)
        layoutGlyphs()
        maintainClassicLocalField()

        // A letter already being shoved out doesn't count against the chain. So the chain reaches the
        // length of the word only while everything it holds is staying, and if it isn't spelling the
        // word by then, it is carrying a letter that never belonged, and it snaps.
        if mode == .dailyWord, !hasWon, stayingCount >= word.count {
            die()
        }
        if mode == .classic, !hasWon, !isDead, continueGraceRemaining <= 0, headHitsBody() {
            die()
        }

        advanceIngests(step: step)
    }

    private func tickTimeAttack(step: TimeInterval) {
        timeAttackElapsed = min(timeAttackElapsed + step, timeAttackDuration)
        let remaining = max(timeAttackDuration - timeAttackElapsed, 0)
        let seconds = Int(ceil(remaining - 0.0001))
        if seconds != timeRemainingSeconds {
            timeRemainingSeconds = seconds
        }
        if remaining <= 0, !hasWon {
            timeRemainingSeconds = 0
            if isTutorial { return }
            die(
                epitaph: GameOverCopy.timeUpLine(words: wordsScored.count),
                shatter: false,
                timedOut: true
            )
        }
    }

    private func updateCamera() {
        cameraOrigin = CGPoint(
            x: head.x - viewportSize.width / 2,
            y: head.y - viewportSize.height / 2
        )
    }

    /// Last speed override wins: starting a boost clears a live brake, and the reverse.
    @discardableResult
    func tryBoost() -> Bool {
        guard !isDead, !hasWon, !isTimeUp else { return false }
        let now = lastTimestamp ?? Date().timeIntervalSinceReferenceDate
        guard now >= boostReadyAt else { return false }
        brakeUntil = 0
        boostUntil = now + boostDuration
        boostReadyAt = boostUntil + boostCooldown
        refreshSpeedButtons(at: now)
        return true
    }

    @discardableResult
    func tryBrake() -> Bool {
        guard !isDead, !hasWon, !isTimeUp else { return false }
        let now = lastTimestamp ?? Date().timeIntervalSinceReferenceDate
        guard now >= brakeReadyAt else { return false }
        boostUntil = 0
        brakeUntil = now + brakeDuration
        brakeReadyAt = brakeUntil + brakeCooldown
        refreshSpeedButtons(at: now)
        return true
    }

    var isBraking: Bool {
        let now = lastTimestamp ?? Date().timeIntervalSinceReferenceDate
        return now < brakeUntil
    }

    var isBoosting: Bool {
        let now = lastTimestamp ?? Date().timeIntervalSinceReferenceDate
        return now < boostUntil
    }

    private func refreshSpeedButtons(at timestamp: TimeInterval) {
        let boostReady = !isDead && !hasWon && !isTimeUp && timestamp >= boostReadyAt
        let brakeReady = !isDead && !hasWon && !isTimeUp && timestamp >= brakeReadyAt
        if canBoost != boostReady { canBoost = boostReady }
        if canBrake != brakeReady { canBrake = brakeReady }
    }

    // MARK: Death

    private func die(epitaph prepared: String? = nil, shatter: Bool = true, timedOut: Bool = false) {
        if let prepared {
            epitaph = prepared
        } else {
            let snakeLetters = body.count(where: { $0.departure == nil }) + swallowing.count
            epitaph = GameOverCopy.line(
                collectedBeyondSeed: max(0, snakeLetters - seedLength),
                snakeLetters: snakeLetters,
                remaining: mode == .classic
                    ? floaters.filter { !$0.isDebris && !$0.isCollected }.count
                    : word.count - revealedSlots.count
            )
        }
        isDead = true
        isTimeUp = timedOut
        desiredHeading = nil
        cancelIngests()
        // Keep the field crawling at hint speed instead of freezing the frame.
        timeScale = 0.2
        canPurge = false
        canBoost = false
        canBrake = false
        boostUntil = 0
        brakeUntil = 0
        purgeWaveIndex = nil
        pendingTimeAttackPurge = false
        speed = 0
        if shatter {
            breakApart()
            glyphs = []
            trail = []
            trailHeadings = []
        }
    }

    /// Resume after a rewarded continue. Time Attack can add bonus seconds; Classic keeps the snake.
    func continueRun(extraTime: TimeInterval = 0) {
        guard isDead || isTimeUp, !hasWon else { return }
        isDead = false
        isTimeUp = false
        epitaph = nil
        timeScale = 1
        speed = cruiseSpeed
        lastTimestamp = nil
        continueGraceRemaining = 1.6
        boostUntil = 0
        brakeUntil = 0
        let now = Date().timeIntervalSinceReferenceDate
        boostReadyAt = now
        brakeReadyAt = now
        refreshSpeedButtons(at: now)
        refreshCanPurge()
        if extraTime > 0, mode == .timeAttack {
            timeAttackDuration += extraTime
            let remaining = max(timeAttackDuration - timeAttackElapsed, 0)
            timeRemainingSeconds = max(Int(ceil(remaining - 0.0001)), 0)
        }
        if isOutOfWorld(head) {
            clampHeadInsideWorld()
        }
        if trail.isEmpty {
            fillTrailBehindHead()
            layoutGlyphs()
        }
    }

    private func clampHeadInsideWorld() {
        let dx = head.x - worldCenter.x
        let dy = head.y - worldCenter.y
        let dist = hypot(dx, dy)
        let limit = worldRadius - edgeInset - 16
        guard dist > limit, dist > 0 else { return }
        let scale = limit / dist
        head = CGPoint(x: worldCenter.x + dx * scale, y: worldCenter.y + dy * scale)
        heading = atan2(-dy, -dx)
        updateCamera()
        updateTrail(with: head)
        layoutGlyphs()
    }

    /// Snaps the chain on impact: every letter keeps the momentum it had and joins the field.
    private func breakApart() {
        guard !glyphs.isEmpty else { return }
        let impact = max(speed, cruiseSpeed)
        let letterSize = font.pointSize
        let letterRadius = radius(for: letterSize)
        let last = CGFloat(max(glyphs.count - 1, 1))

        for (index, glyph) in glyphs.enumerated() {
            // The head absorbs the hit; letters further back still carry their travel speed.
            let share = CGFloat(index) / last
            let travel = glyph.angle - .pi
            let launch = impact * (0.3 + 0.55 * share)
            let sideways = CGFloat.random(in: -0.4...0.4) * impact

            var debris = Floater(
                character: glyph.character,
                position: glyph.position,
                velocity: CGPoint(
                    x: cos(travel) * launch - sin(travel) * sideways,
                    y: sin(travel) * launch + cos(travel) * sideways
                ),
                angle: randomFloaterTilt(),
                spin: CGFloat.random(in: -floaterDriftSpin...floaterDriftSpin),
                fontSize: letterSize,
                radius: letterRadius,
                isDebris: true
            )
            bounceOffRim(&debris)
            floaters.append(debris)
        }
    }

    private func isOutOfWorld(_ point: CGPoint) -> Bool {
        hypot(point.x - worldCenter.x, point.y - worldCenter.y) > worldRadius - edgeInset
    }

    // MARK: Floaters

    private func radius(for fontSize: CGFloat) -> CGFloat {
        fontSize * 0.42
    }

    /// A random lean between 25° and 40°, clockwise or counterclockwise.
    private func randomFloaterTilt() -> CGFloat {
        let magnitude = CGFloat.random(in: floaterMinTilt...floaterMaxTilt)
        return Bool.random() ? magnitude : -magnitude
    }

    /// Keeps a background letter inside the 25°–40° band on whichever side it already leans.
    private func clampFloaterTilt(_ floater: inout Floater) {
        let sign: CGFloat = floater.angle >= 0 ? 1 : -1
        var magnitude = abs(floater.angle)
        if magnitude > floaterMaxTilt {
            magnitude = floaterMaxTilt
            if floater.spin * sign > 0 {
                floater.spin = -floater.spin
            }
        } else if magnitude < floaterMinTilt {
            magnitude = floaterMinTilt
            if floater.spin * sign < 0 {
                floater.spin = -floater.spin
            }
        }
        floater.angle = sign * magnitude
    }

    /// Uniform sample inside the arena, held clear of the rim.
    private func randomWorldPoint() -> CGPoint {
        let limit = worldRadius - 80
        let bearing = CGFloat.random(in: 0 ..< (2 * .pi))
        let distance = sqrt(CGFloat.random(in: 0...1)) * limit
        return CGPoint(
            x: worldCenter.x + cos(bearing) * distance,
            y: worldCenter.y + sin(bearing) * distance
        )
    }

    /// Ambient drift handed to a letter when it is scattered or sent back into the world.
    private func randomDrift() -> CGPoint {
        let bearing = CGFloat.random(in: 0 ..< (2 * .pi))
        let speed = CGFloat.random(in: 16...52)
        return CGPoint(x: cos(bearing) * speed, y: sin(bearing) * speed)
    }

    private func makeFloater(at position: CGPoint) -> Floater {
        let fontSize = CGFloat.random(in: floaterMinSize...floaterMaxSize)
        return Floater(
            character: floaterAlphabet.randomElement() ?? "a",
            position: position,
            velocity: randomDrift(),
            angle: randomFloaterTilt(),
            spin: CGFloat.random(in: -floaterDriftSpin...floaterDriftSpin),
            fontSize: fontSize,
            radius: radius(for: fontSize),
            isDebris: false,
            life: floaterLife
        )
    }

    /// Rim of the opening camera plus a nearby ring — enough to play immediately.
    private func spawnTimeAttackOpeningField() {
        let view = CGRect(origin: cameraOrigin, size: viewportSize)
        let spacing = openingLetterSpacing
        var sites = hexSites(
            in: view.insetBy(dx: 28, dy: 28),
            spacing: spacing,
            jitter: spacing * 0.16
        ).filter { site in
            guard !isInOpeningKeepout(site) else { return false }
            let toEdge = min(
                site.x - view.minX,
                view.maxX - site.x,
                site.y - view.minY,
                view.maxY - site.y
            )
            return toEdge <= openingEdgeBand
        }

        let nearby = view.insetBy(dx: -floaterActiveMargin, dy: -floaterActiveMargin)
        var extras = 0
        var attempts = 0
        while extras < 220, attempts < 1_800 {
            attempts += 1
            let point = randomWorldPoint()
            guard nearby.contains(point) else { continue }
            guard !view.contains(point) else { continue }
            guard !isInOpeningKeepout(point) else { continue }
            sites.append(point)
            extras += 1
        }

        floaters = sites.map { makeFloater(at: $0) }
    }

    /// Classic starts near spawn with a finite pool, then walks that leftover pool forward as the snake roams.
    private func spawnClassicField() {
        let spacing = openingLetterSpacing
        let openingCount = classicLocalFieldCap
        let packedArea = CGFloat(openingCount) * spacing * spacing * sqrt(3) / 2
        var radius = max(
            sqrt(packedArea / .pi),
            hypot(viewportSize.width, viewportSize.height)
        )
        var sites: [CGPoint] = []
        for _ in 0..<6 {
            let bounds = CGRect(
                x: worldCenter.x - radius,
                y: worldCenter.y - radius,
                width: radius * 2,
                height: radius * 2
            )
            sites = hexSites(
                in: bounds,
                spacing: spacing,
                jitter: spacing * 0.10
            ).filter { site in
                hypot(site.x - worldCenter.x, site.y - worldCenter.y) <= radius - 80
                    && !isInOpeningKeepout(site)
            }
            if sites.count >= openingCount { break }
            radius *= 1.12
        }
        if sites.count > openingCount {
            sites.sort {
                hypot($0.x - worldCenter.x, $0.y - worldCenter.y)
                    < hypot($1.x - worldCenter.x, $1.y - worldCenter.y)
            }
            sites.removeLast(sites.count - openingCount)
        }
        floaters = sites.map { makeFloater(at: $0) }
        classicLetterQuota = floaters.count
        classicLettersRemaining = classicLetterQuota
    }

    private func winClassic() {
        guard !hasWon, !isDead else { return }
        hasWon = true
        desiredHeading = nil
        canBoost = false
        canBrake = false
        boostUntil = 0
        brakeUntil = 0
        setVictoryCopy(GameOverCopy.clearWinLine())
        pendingClassicClearGlow = true
        for index in body.indices where body[index].departure == nil && !body[index].isPurging {
            body[index].wordGlow = 0.001
        }
    }

    private func maintainClassicLocalField() {
        guard mode == .classic, !hasWon, !isDead, !isTimeUp else { return }
        guard viewportSize.width > 0, viewportSize.height > 0 else { return }

        let visible = CGRect(origin: cameraOrigin, size: viewportSize)
            .insetBy(dx: -floaterMaxSize, dy: -floaterMaxSize)
        let nearby = CGRect(origin: cameraOrigin, size: viewportSize)
            .insetBy(dx: -floaterActiveMargin, dy: -floaterActiveMargin)
        let spacing = classicOpeningViewSpacing
        let occupy = spacing * 0.45
        let sites = hexSites(
            in: nearby,
            spacing: spacing,
            jitter: 0
        ).filter { site in
            !visible.contains(site)
                && !isInOpeningKeepout(site, extra: floaterMaxSize)
                && isInsidePlayableField(site, radius: floaterMaxSize)
        }

        var used = Set<Int>()
        var empty: [CGPoint] = []

        for site in sites {
            var nearest: Int?
            var nearestSquared = occupy * occupy
            for index in floaters.indices where !used.contains(index) {
                let floater = floaters[index]
                guard !floater.isDebris, !floater.isCollected, !floater.isIngesting else { continue }
                let dx = floater.position.x - site.x
                let dy = floater.position.y - site.y
                let squared = dx * dx + dy * dy
                if squared < nearestSquared {
                    nearestSquared = squared
                    nearest = index
                }
            }
            if let nearest {
                used.insert(nearest)
            } else {
                empty.append(site)
            }
        }

        guard !empty.isEmpty else { return }
        empty.shuffle()

        let center = CGPoint(x: nearby.midX, y: nearby.midY)
        var donors = floaters.indices.filter { index in
            guard !used.contains(index) else { return false }
            guard !floaters[index].isDebris, !floaters[index].isCollected, !floaters[index].isIngesting else { return false }
            return !visible.contains(floaters[index].position)
        }
        donors.sort { a, b in
            let aPoint = floaters[a].position
            let bPoint = floaters[b].position
            let aDistance = hypot(aPoint.x - center.x, aPoint.y - center.y)
            let bDistance = hypot(bPoint.x - center.x, bPoint.y - center.y)
            return aDistance > bDistance
        }

        for (site, index) in zip(empty, donors) {
            resetFloater(index, at: site)
        }
    }

    /// Head against later body letters. Nearby neck glyphs always overlap, so they are skipped.
    private func headHitsBody() -> Bool {
        guard glyphs.count > 4, let mouth = glyphs.first else { return false }
        let mouthRadius = radius(for: font.pointSize)
        let limit = mouthRadius * 1.55
        let limitSquared = limit * limit
        // Coiled classic snakes get long; skip glyphs clearly outside the hit radius.
        for glyph in glyphs.dropFirst(4) {
            let dx = mouth.position.x - glyph.position.x
            let dy = mouth.position.y - glyph.position.y
            if dx * dx + dy * dy < limitSquared {
                return true
            }
        }
        return false
    }

    private func fillTimeAttackFieldIfNeeded() {
        guard mode == .timeAttack, floaters.count < timeAttackFloaterCount else { return }
        let visible = CGRect(origin: cameraOrigin, size: viewportSize)
            .insetBy(dx: -floaterMaxSize, dy: -floaterMaxSize)
        let add = min(400, timeAttackFloaterCount - floaters.count)
        floaters.reserveCapacity(timeAttackFloaterCount)
        var added = 0
        var attempts = 0
        while added < add, attempts < add * 8 {
            attempts += 1
            let point = randomWorldPoint()
            guard !visible.contains(point) else { continue }
            floaters.append(makeFloater(at: point))
            added += 1
        }
    }

    /// Lays the field on a jittered hexagonal lattice so coverage is even. Count stays
    /// at `fieldLetterCount`; the opening camera is filled later by `populateOpeningView()`.
    private func spawnFloaters() {
        let limit = worldRadius - 80
        let spacing = packedFloaterSpacing * 0.98
        let rowHeight = spacing * sqrt(3) / 2
        let jitter = spacing * 0.2

        var sites: [CGPoint] = []
        sites.reserveCapacity(fieldLetterCount + 64)

        let rows = Int((2 * limit / rowHeight).rounded(.up)) + 2
        let cols = Int((2 * limit / spacing).rounded(.up)) + 2
        let originX = worldCenter.x - limit
        let originY = worldCenter.y - limit

        for row in 0...rows {
            let y = originY + CGFloat(row) * rowHeight
            let xShift: CGFloat = row.isMultiple(of: 2) ? 0 : spacing / 2
            for col in 0...cols {
                let x = originX + CGFloat(col) * spacing + xShift
                let candidate = CGPoint(
                    x: x + CGFloat.random(in: -jitter...jitter),
                    y: y + CGFloat.random(in: -jitter...jitter)
                )
                let dx = candidate.x - worldCenter.x
                let dy = candidate.y - worldCenter.y
                guard dx * dx + dy * dy <= limit * limit else { continue }
                sites.append(candidate)
            }
        }

        if sites.count > fieldLetterCount {
            sites.shuffle()
            sites.removeLast(sites.count - fieldLetterCount)
        }

        floaters = sites.map { site in
            makeFloater(at: site)
        }
    }

    /// Grace still runs if the spat letter has already left the camera, otherwise Daily
    /// would freeze the mouth-ignore timer and the letter could never be eaten again.
    private func tickPurgedFloaterGrace(step: CGFloat) {
        for index in floaters.indices {
            guard floaters[index].swallowGrace > 0 else { continue }
            floaters[index].swallowGrace = max(0, floaters[index].swallowGrace - step)
            guard mode == .dailyWord else { continue }
            let recovered = 1 - floaters[index].swallowGrace / purgeSwallowGrace
            let start = LetterMatch.foreign.opacity
            floaters[index].opacity = start + (1 - start) * min(1, max(0, recovered))
        }
    }

    private func updateFloaters(step: CGFloat) {
        tickPurgedFloaterGrace(step: step)
        refreshActiveFloaters()

        let decay = exp(-floaterDrag * step)
        for index in activeFloaters {
            var floater = floaters[index]
            if floater.isIngesting { continue }
            floater.position.x += floater.velocity.x * step
            floater.position.y += floater.velocity.y * step
            floater.angle += floater.spin * step
            clampFloaterTilt(&floater)

            if floater.isEjecting {
                let view = CGRect(origin: cameraOrigin, size: viewportSize)
                    .insetBy(dx: -floaterMaxSize * 3, dy: -floaterMaxSize * 3)
                if !view.contains(floater.position) {
                    floater.isEjecting = false
                    floater.isCollected = true
                }
                floaters[index] = floater
                continue
            }

            // Bleed off impact energy without ever stalling the ambient drift.
            let speed = hypot(floater.velocity.x, floater.velocity.y)
            if speed > floaterDriftSpeed {
                let scale = (floaterDriftSpeed + (speed - floaterDriftSpeed) * decay) / speed
                floater.velocity.x *= scale
                floater.velocity.y *= scale
            }
            let spin = abs(floater.spin)
            if spin > floaterDriftSpin {
                floater.spin *= (floaterDriftSpin + (spin - floaterDriftSpin) * decay) / spin
            }

            bounceOffRim(&floater)
            if CGRect(origin: cameraOrigin, size: viewportSize).contains(floater.position) {
                floater.seenByCamera = true
            }
            floaters[index] = floater
        }

        if victoryParadeActive { return }

        // Eat before shouldering, or the neck would flick a letter away from the mouth.
        swallowFloaters()
        shoulderFloatersAside()
        resolveFloaterCollisions()
        expireFloaters(step: step)
        refreshNearbyFloaterLetters()
    }

    /// Indices of floaters near the camera. Rebuilt every frame as Classic relocates the leftover pool.
    private func refreshActiveFloaters() {
        if victoryParadeActive {
            activeFloaters.removeAll(keepingCapacity: true)
            for index in floaters.indices where floaters[index].isEjecting {
                activeFloaters.append(index)
            }
            return
        }
        let window = CGRect(origin: cameraOrigin, size: viewportSize)
            .insetBy(dx: -floaterActiveMargin, dy: -floaterActiveMargin)
        activeFloaters.removeAll(keepingCapacity: true)
        for index in floaters.indices {
            let floater = floaters[index]
            guard !floater.isCollected else { continue }
            guard window.contains(floater.position) else { continue }
            activeFloaters.append(index)
        }
    }

    /// Eating a letter never takes it out of circulation: it drifts back in somewhere off-camera,
    /// so the world always holds the same letters and every word stays spellable.
    private func recycle(_ index: Int) {
        guard floaters.indices.contains(index) else { return }
        if floaters[index].isDebris { return }
        let offCamera = CGRect(origin: cameraOrigin, size: viewportSize)
            .insetBy(dx: -floaterActiveMargin, dy: -floaterActiveMargin)
        let wanted = packedFloaterSpacing * 0.5

        var best: CGPoint?
        var bestClearance: CGFloat = -1

        for _ in 0 ..< 24 {
            let candidate = randomWorldPoint()
            guard !offCamera.contains(candidate) else { continue }
            let clearance = nearestFloaterDistance(to: candidate, ignoring: index)
            if clearance > bestClearance {
                bestClearance = clearance
                best = candidate
                if clearance >= wanted { break }
            }
        }

        floaters[index].position = best ?? randomWorldPoint()
        // Fresh drift, so it doesn't carry the wake the head just gave it.
        floaters[index].velocity = randomDrift()
        floaters[index].spin = CGFloat.random(in: -floaterDriftSpin...floaterDriftSpin)
        floaters[index].character = floaterAlphabet.randomElement() ?? "a"
        floaters[index].mixedForPrefixLength = nil
        floaters[index].mixedGeneration = nil
        floaters[index].swallowGrace = 0
        floaters[index].opacity = 1
        floaters[index].isDebris = false
        floaters[index].isCollected = false
        floaters[index].isEjecting = false
        floaters[index].ingest = 0
        floaters[index].ingestOrigin = .zero
        floaters[index].visualScale = 1
        floaters[index].life = floaterLife
        floaters[index].seenByCamera = false
    }

    private func resetFloater(_ index: Int, at position: CGPoint) {
        guard floaters.indices.contains(index) else { return }
        floaters[index].position = position
        floaters[index].velocity = randomDrift()
        floaters[index].spin = CGFloat.random(in: -floaterDriftSpin...floaterDriftSpin)
        floaters[index].character = floaterAlphabet.randomElement() ?? "a"
        floaters[index].mixedForPrefixLength = nil
        floaters[index].mixedGeneration = nil
        floaters[index].swallowGrace = 0
        floaters[index].opacity = 1
        floaters[index].isDebris = false
        floaters[index].isCollected = false
        floaters[index].isEjecting = false
        floaters[index].ingest = 0
        floaters[index].ingestOrigin = .zero
        floaters[index].visualScale = 1
        floaters[index].life = floaterLife
        floaters[index].seenByCamera = false
    }

    private func isInsidePlayableField(_ point: CGPoint, radius: CGFloat) -> Bool {
        let dx = point.x - worldCenter.x
        let dy = point.y - worldCenter.y
        let limit = worldRadius - edgeInset - radius
        return dx * dx + dy * dy <= limit * limit
    }

    /// Distance from `point` to the closest other background letter.
    private func nearestFloaterDistance(to point: CGPoint, ignoring skip: Int) -> CGFloat {
        var nearest = CGFloat.greatestFiniteMagnitude
        for index in floaters.indices where index != skip {
            let dx = floaters[index].position.x - point.x
            let dy = floaters[index].position.y - point.y
            let squared = dx * dx + dy * dy
            if squared < nearest {
                nearest = squared
            }
        }
        return sqrt(nearest)
    }

    private func expireFloaters(step: CGFloat) {
        guard mode == .timeAttack else { return }
        let visible = CGRect(origin: cameraOrigin, size: viewportSize)
            .insetBy(dx: -floaterMaxSize, dy: -floaterMaxSize)
        let ttl = floaterLife
        for index in activeFloaters {
            guard floaters.indices.contains(index) else { continue }
            guard !floaters[index].isDebris, !floaters[index].isIngesting else { continue }
            if visible.contains(floaters[index].position) || floaters[index].seenByCamera { continue }
            if floaters[index].life.isInfinite {
                floaters[index].life = ttl
            }
            floaters[index].life -= step
            if floaters[index].life <= 0 {
                recycle(index)
            }
        }
    }

    private func scanTimeAttackWords() {
        guard mode == .timeAttack, swallowing.isEmpty, !isDead, !hasWon, !isTimeUp else { return }
        guard pendingTimeAttackWordLength == nil else { return }
        let letters = timeAttackUnscoredSequence()
        let minLen = mode.minimumWordLength
        guard letters.count >= minLen else {
            retargetTimeAttackBranchesIfPrefixChanged()
            return
        }
        // Check every start in the open tail so a long uncapped chain still scores the first
        // playable 3–12 letter word as soon as it appears (not only at offset 0 / 1).
        let lastStart = letters.count - minLen
        for startOffset in 0...lastStart {
            if let length = firstPlayableLength(in: Array(letters.dropFirst(startOffset))) {
                lockTimeAttackWord(length: length, startOffset: startOffset)
                return
            }
        }
        retargetTimeAttackBranchesIfPrefixChanged()
    }

    private func firstPlayableLength(in letters: [Character]) -> Int? {
        let minLen = mode.minimumWordLength
        let maxLen = min(mode.maximumWordLength, letters.count)
        guard letters.count >= minLen else { return nil }
        for length in minLen ... maxLen {
            if lexicon.isPlayableWord(Array(letters.prefix(length))) {
                return length
            }
        }
        return nil
    }

    private func lockTimeAttackWord(length: Int, startOffset: Int) {
        let letters = timeAttackUnscoredSequence()
        guard startOffset >= 0, length > 0, startOffset + length <= letters.count else { return }
        let text = String(letters[startOffset ..< (startOffset + length)])

        var skipped = 0
        var marked = 0
        let glowFrom = timeAttackCommittedCount + startOffset
        for index in body.indices {
            guard body[index].departure == nil, !body[index].isPurging else { continue }
            if skipped < glowFrom {
                skipped += 1
                continue
            }
            body[index].wordGlow = 0.001
            marked += 1
            if marked == length { break }
        }

        pendingTimeAttackWordLength = length
        // Offset 0 keeps the last letter as the next seed. Offset 1 also locks the unused leftover.
        timeAttackCommittedCount += startOffset + length - 1
        wordsScored.append(text)
        onWordScored?(text)
        refreshCanPurge()
        retargetTimeAttackBranches()
        refreshNearbyFloaterLetters()
        refreshDisplayedChain()

        if wordsScored.count >= mode.wordGoal {
            winTimeAttack()
        }
    }

    private func winTimeAttack() {
        guard !hasWon, !isDead else { return }
        hasWon = true
        desiredHeading = nil
        canBoost = false
        canBrake = false
        boostUntil = 0
        brakeUntil = 0
        setVictoryCopy(GameOverCopy.winLine())
    }

    private func setVictoryCopy(_ line: String) {
        epitaph = line
        beginFireworks(at: lastTimestamp ?? Date().timeIntervalSinceReferenceDate)
        beginVictoryParade()
    }

    private func beginVictoryParade() {
        victoryParadeActive = true
        timeScale = 1
        speed = cruiseSpeed
        boostUntil = 0
        brakeUntil = 0
        victoryTravel = 0
        victoryBaseHeading = heading
        desiredHeading = heading
        rebuildBody()
        spaceLetters()
        ejectOnscreenFloaters()
    }

    private func beginFireworks(at now: TimeInterval) {
        fireworkCubes = []
        fireworkLetterIndex = 0
        spawnFireworkBurst()
        nextFireworkAt = now + 1
    }

    private func advanceFireworks(step: CGFloat, now: TimeInterval) {
        if now >= nextFireworkAt {
            spawnFireworkBurst()
            nextFireworkAt = now + 1
        }

        let drag = max(0, 1 - 0.9 * step)
        let gravity = 160 * step
        for index in fireworkCubes.indices {
            fireworkCubes[index].age += step
            fireworkCubes[index].position.x += fireworkCubes[index].velocity.x * step
            fireworkCubes[index].position.y += fireworkCubes[index].velocity.y * step
            fireworkCubes[index].velocity.x *= drag
            fireworkCubes[index].velocity.y = fireworkCubes[index].velocity.y * drag + gravity
            fireworkCubes[index].angle += fireworkCubes[index].spin * step
        }
        fireworkCubes.removeAll { $0.age >= $0.life }
    }

    private func spawnFireworkBurst() {
        guard viewportSize.width > 80, viewportSize.height > 80 else { return }
        let view = CGRect(origin: cameraOrigin, size: viewportSize).insetBy(dx: 28, dy: 64)
        guard view.width > 40, view.height > 40 else { return }
        let letters = fireworkSourceLetters()
        guard !letters.isEmpty else { return }
        let letter = letters[fireworkLetterIndex % letters.count]
        fireworkLetterIndex += 1
        let origin = CGPoint(
            x: CGFloat.random(in: view.minX...view.maxX),
            y: CGFloat.random(in: view.minY...view.maxY)
        )
        let life: CGFloat = 1
        let count = Int.random(in: 8...12)
        for _ in 0..<count {
            let theta = CGFloat.random(in: 0 ..< (2 * .pi))
            let speed = CGFloat.random(in: 70...150)
            fireworkCubes.append(
                FireworkCube(
                    character: letter,
                    position: origin,
                    velocity: CGPoint(x: cos(theta) * speed, y: sin(theta) * speed),
                    angle: CGFloat.random(in: -0.35...0.35),
                    spin: CGFloat.random(in: -4...4),
                    size: CGFloat.random(in: 16...22),
                    age: 0,
                    life: life
                )
            )
        }
        onFireworkBurst?()
    }

    /// Letters currently on the win snake; fall back to the puzzle or last scored word.
    private func fireworkSourceLetters() -> [Character] {
        let live = body.compactMap { letter -> Character? in
            guard letter.departure == nil else { return nil }
            return letter.character
        }
        if !live.isEmpty { return live }
        if !word.isEmpty { return word }
        if let last = wordsScored.last, !last.isEmpty { return Array(last) }
        return []
    }

    /// Same steering as a finger-drag: cruise, weave an S, turn away before the rim.
    private func advanceVictoryParade(step: CGFloat) {
        speed = cruiseSpeed
        victoryTravel += speed * step
        let turnLimit = min(maxTurnRate, max(speed, cruiseSpeed) / turnRadius) * step
        steerVictoryDragAwayFromEdges(turnLimit: turnLimit)

        let wavelength: CGFloat = 320
        let swing: CGFloat = 0.85
        let woven = victoryBaseHeading + swing * sin(2 * .pi * victoryTravel / wavelength)
        let aim = headingKeepingHeadOnScreen(woven)
        desiredHeading = aim
        let difference = Self.normalizedAngle(aim - heading)
        heading += min(max(difference, -turnLimit), turnLimit)
        if abs(Self.normalizedAngle(aim - heading)) < 0.02 {
            desiredHeading = nil
        }

        head.x += cos(heading) * speed * step
        head.y += sin(heading) * speed * step
        updateTrail(with: head)
    }

    /// Visible screen minus half a letter, so the head glyph stays on-pixel.
    private func victoryScreenPad() -> CGRect {
        let pad = max(font.pointSize, 28) * liveGlyphScale * 0.5
        return CGRect(origin: cameraOrigin, size: viewportSize).insetBy(dx: pad, dy: pad)
    }

    /// Rotate the drag heading toward the interior when a look-ahead would leave the phone.
    private func steerVictoryDragAwayFromEdges(turnLimit: CGFloat) {
        let safe = headingKeepingHeadOnScreen(victoryBaseHeading)
        let difference = Self.normalizedAngle(safe - victoryBaseHeading)
        victoryBaseHeading += min(max(difference, -turnLimit), turnLimit)
    }

    /// Finger-style: keep this heading if it stays on-screen, otherwise aim inward.
    private func headingKeepingHeadOnScreen(_ angle: CGFloat) -> CGFloat {
        let pad = victoryScreenPad()
        guard pad.width > 40, pad.height > 40 else { return angle }

        let look = turnRadius * 2.4
        let future = CGPoint(
            x: head.x + cos(angle) * look,
            y: head.y + sin(angle) * look
        )
        let margin = turnRadius

        func push(_ value: CGFloat, minBound: CGFloat, maxBound: CGFloat) -> CGFloat {
            if value < minBound { return 1 }
            if value > maxBound { return -1 }
            let innerMin = minBound + margin
            let innerMax = maxBound - margin
            guard innerMax > innerMin else { return 0 }
            if value < innerMin { return (innerMin - value) / margin }
            if value > innerMax { return (innerMax - value) / margin }
            return 0
        }

        let px = push(future.x, minBound: pad.minX, maxBound: pad.maxX)
            + 0.4 * push(head.x, minBound: pad.minX, maxBound: pad.maxX)
        let py = push(future.y, minBound: pad.minY, maxBound: pad.maxY)
            + 0.4 * push(head.y, minBound: pad.minY, maxBound: pad.maxY)
        guard abs(px) + abs(py) > 0.02 else { return angle }
        return atan2(sin(angle) + py, cos(angle) + px)
    }

    private func ejectOnscreenFloaters() {
        let view = CGRect(origin: cameraOrigin, size: viewportSize)
        let ejectSpeed: CGFloat = 560
        for index in floaters.indices {
            var floater = floaters[index]
            guard !floater.isDebris, !floater.isCollected, !floater.isIngesting else { continue }
            guard view.contains(floater.position) else { continue }
            let p = floater.position
            let left = p.x - view.minX
            let right = view.maxX - p.x
            let top = p.y - view.minY
            let bottom = view.maxY - p.y
            let nearest = min(left, right, top, bottom)
            let dir: CGPoint
            if nearest == left {
                dir = CGPoint(x: -1, y: 0)
            } else if nearest == right {
                dir = CGPoint(x: 1, y: 0)
            } else if nearest == top {
                dir = CGPoint(x: 0, y: -1)
            } else {
                dir = CGPoint(x: 0, y: 1)
            }
            floater.velocity = CGPoint(x: dir.x * ejectSpeed, y: dir.y * ejectSpeed)
            floater.isEjecting = true
            floaters[index] = floater
        }
    }

    private func retargetTimeAttackBranchesIfPrefixChanged() {
        guard timeAttackMixPrefixes != lastMixPrefixes else { return }
        retargetTimeAttackBranches()
        refreshNearbyFloaterLetters()
    }

    /// Next letters of the chain prefix, and of a fresh word started after the leftover seed.
    private func retargetTimeAttackBranches() {
        guard mode == .timeAttack else { return }
        var next = Set<Character>()
        for prefix in timeAttackMixPrefixes {
            let minLen = max(mode.minimumWordLength, prefix.count + 1)
            next.formUnion(
                lexicon.playableNextLetters(
                    after: prefix,
                    minLength: minLen,
                    maxLength: mode.maximumWordLength
                )
            )
        }
        timeAttackIntendedLetters = Array(next)
        lastMixPrefixes = timeAttackMixPrefixes
        mixGeneration += 1
    }

    /// Restamps letters in the ring around the camera. Anything already on (or peeking into) the
    /// screen is left alone, so the player never sees a glyph change in place.
    private func refreshNearbyFloaterLetters(includingOnScreen: Bool = false) {
        guard viewportSize != .zero, mode != .classic else { return }

        if mode == .timeAttack, timeAttackMixPrefixes != lastMixPrefixes {
            retargetTimeAttackBranches()
        }

        let prefixLength = sequentialPrefixLength
        let frozen = includingOnScreen
            ? CGRect.null
            : CGRect(origin: cameraOrigin, size: viewportSize)
                .insetBy(dx: -floaterMaxSize, dy: -floaterMaxSize)
        let nearby = CGRect(origin: cameraOrigin, size: viewportSize)
            .insetBy(dx: -floaterActiveMargin, dy: -floaterActiveMargin)

        for index in floaters.indices {
            guard !floaters[index].isDebris, floaters[index].swallowGrace <= 0, !floaters[index].isIngesting else { continue }
            let position = floaters[index].position
            if frozen.contains(position) { continue }
            if floaters[index].seenByCamera { continue }
            if nearby.contains(position) {
                stampFloaterMix(at: index)
            } else if floaters[index].mixedForPrefixLength != nil || floaters[index].mixedGeneration != nil {
                floaters[index].mixedForPrefixLength = nil
                floaters[index].mixedGeneration = nil
            }
        }

        if mode == .timeAttack {
            ensureTimeAttackContinuationsVisible()
        } else if isTutorial {
            ensureTutorialRemainingLettersVisible(includingOnScreen: includingOnScreen)
        }

        #if DEBUG
        if mode == .dailyWord {
            let correct = prefixLength < word.count ? word[prefixLength] : nil
            let decoys = lexicon.decoyLetters(after: word.prefix(prefixLength), excluding: correct)
            if decoys.isEmpty, prefixLength < word.count, loggedEmptyDecoyPrefix != prefixLength {
                loggedEmptyDecoyPrefix = prefixLength
                let shown = String(word.prefix(prefixLength))
                print("Snakespeare: decoys ran out for '\(String(word))' at prefix '\(shown)'")
            }
        }
        #endif
    }

    /// Puts every playable next letter just off camera so `ea` actually shows `t`, `r`, and the rest.
    /// Letters already on screen are left alone so glyphs never change in place.
    private func ensureTimeAttackContinuationsVisible() {
        let needed = timeAttackIntendedLetters
        guard !needed.isEmpty else { return }

        let frozen = CGRect(origin: cameraOrigin, size: viewportSize)
            .insetBy(dx: -floaterMaxSize, dy: -floaterMaxSize)
        let nearby = CGRect(origin: cameraOrigin, size: viewportSize)
            .insetBy(dx: -floaterActiveMargin, dy: -floaterActiveMargin)

        var copies: [Character: Int] = [:]
        var candidates: [Int] = []
        for index in floaters.indices {
            guard !floaters[index].isDebris, !floaters[index].isIngesting else { continue }
            let position = floaters[index].position
            guard nearby.contains(position) else { continue }
            copies[floaters[index].character, default: 0] += 1
            if frozen.contains(position) || floaters[index].seenByCamera { continue }
            candidates.append(index)
        }
        candidates.shuffle()

        let minimumCopies = isTutorial ? 10 : 4
        var slot = 0
        for letter in needed {
            while copies[letter, default: 0] < minimumCopies, slot < candidates.count {
                let index = candidates[slot]
                slot += 1
                copies[floaters[index].character, default: 0] -= 1
                floaters[index].character = letter
                floaters[index].mixedGeneration = mixGeneration
                copies[letter, default: 0] += 1
            }
        }
    }

    private func remainingWordLetters() -> [Character] {
        word.indices.compactMap { slot in
            revealedSlots.contains(slot) ? nil : word[slot]
        }
    }

    /// Keeps several copies of every leftover puzzle letter near the camera so the tutorial can end.
    private func ensureTutorialRemainingLettersVisible(includingOnScreen: Bool) {
        let needed = remainingWordLetters()
        guard !needed.isEmpty else { return }

        var unique: [Character] = []
        var seen = Set<Character>()
        for letter in needed where seen.insert(letter).inserted {
            unique.append(letter)
        }

        let frozen = includingOnScreen
            ? CGRect.null
            : CGRect(origin: cameraOrigin, size: viewportSize)
                .insetBy(dx: -floaterMaxSize, dy: -floaterMaxSize)
        let nearby = CGRect(origin: cameraOrigin, size: viewportSize)
            .insetBy(dx: -floaterActiveMargin, dy: -floaterActiveMargin)

        var copies: [Character: Int] = [:]
        var candidates: [Int] = []
        for index in floaters.indices {
            guard !floaters[index].isDebris, !floaters[index].isCollected, !floaters[index].isIngesting else { continue }
            let position = floaters[index].position
            guard nearby.contains(position) else { continue }
            copies[floaters[index].character, default: 0] += 1
            if frozen.contains(position) || floaters[index].seenByCamera { continue }
            candidates.append(index)
        }
        candidates.shuffle()

        let minimumCopies = 8
        var slot = 0
        for letter in unique {
            while copies[letter, default: 0] < minimumCopies, slot < candidates.count {
                let index = candidates[slot]
                slot += 1
                copies[floaters[index].character, default: 0] -= 1
                floaters[index].character = letter
                floaters[index].mixedForPrefixLength = sequentialPrefixLength
                copies[letter, default: 0] += 1
            }
        }
    }

    private func stampFloaterMix(at index: Int) {
        let prefixLength = sequentialPrefixLength
        let needsStamp: Bool
        if mode == .timeAttack {
            needsStamp = floaters[index].mixedGeneration != mixGeneration
        } else {
            needsStamp = floaters[index].mixedForPrefixLength != prefixLength
        }
        guard needsStamp else { return }

        let intended: [Character]
        let decoys: [Character]
        if mode == .timeAttack {
            intended = timeAttackIntendedLetters
            decoys = []
        } else {
            let correct = prefixLength < word.count ? word[prefixLength] : nil
            if isTutorial {
                intended = remainingWordLetters()
            } else {
                intended = correct.map { [$0] } ?? []
            }
            decoys = lexicon.decoyLetters(after: word.prefix(prefixLength), excluding: correct)
        }

        floaters[index].character = mixCharacter(intended: intended, decoys: decoys)
        floaters[index].mixedForPrefixLength = prefixLength
        floaters[index].mixedGeneration = mixGeneration
    }

    /// Daily Word: 10% the next letter, 45% a letter that continues a different word, 45% noise.
    /// Daily tutorial: leftover puzzle letters are most of the nearby field.
    /// Time Attack: most of the nearby field is every playable next letter of the live prefix.
    /// Time Attack tutorial: nearly all nearby letters continue a playable word.
    private func mixCharacter(intended: [Character], decoys: [Character]) -> Character {
        let roll = Double.random(in: 0 ..< 1)
        if !intended.isEmpty, roll < mixCorrectShare {
            return intended.randomElement() ?? intended[0]
        }
        if roll < mixCorrectShare + mixDecoyShare, let decoy = decoys.randomElement() {
            return decoy
        }

        var blocked = Set(decoys)
        blocked.formUnion(intended)
        let noise = floaterAlphabet.filter { !blocked.contains($0) }
        return (noise.isEmpty ? floaterAlphabet : noise).randomElement() ?? "a"
    }

    /// The head is the only mouth: letters it touches join the chain, everything else gets shouldered aside.
    private func swallowFloaters() {
        guard !isDead, !hasWon, !isTimeUp, let mouth = glyphs.first else { return }
        let mouthRadius = radius(for: font.pointSize) + floaterGap + mouthReach
        let capacity: Int
        switch mode {
        case .timeAttack:
            // Uncapped collection; words of 3–12 letters are scored from the open tail as they form.
            capacity = timeAttackSlotCeiling
        case .classic:
            capacity = 10_000
        case .dailyWord:
            capacity = word.count
        }

        var eaten: [(index: Int, squaredDistance: CGFloat)] = []
        for index in activeFloaters {
            let floater = floaters[index]
            guard !floater.isDebris, !floater.isCollected, !floater.isIngesting else { continue }
            guard floater.swallowGrace <= 0 else { continue }
            let dx = floater.position.x - mouth.position.x
            let dy = floater.position.y - mouth.position.y
            let minimum = mouthRadius + floater.radius
            let squared = dx * dx + dy * dy
            if squared < minimum * minimum {
                eaten.append((index, squared))
            }
        }
        guard !eaten.isEmpty else { return }

        // Nearest first, so a letter cluster is scored in the order the head actually met it.
        eaten.sort { $0.squaredDistance < $1.squaredDistance }
        var reserved = ingestingCount
        for morsel in eaten {
            guard !hasWon, !isDead, !isTimeUp else { break }
            guard floaters.indices.contains(morsel.index) else { continue }
            guard !floaters[morsel.index].isCollected, !floaters[morsel.index].isIngesting else { continue }
            // Letters still travelling down the body, or already in the mouth, count against the limit.
            guard body.count + swallowing.count + reserved < capacity else { break }
            beginIngest(at: morsel.index)
            reserved += 1
        }
    }

    private var ingestingCount: Int {
        var count = 0
        for index in activeFloaters where floaters.indices.contains(index) && floaters[index].isIngesting {
            count += 1
        }
        return count
    }

    /// Locks a field letter to the mouth. The eat sound fires now; the chain swell waits until it arrives.
    private func beginIngest(at index: Int) {
        guard floaters.indices.contains(index) else { return }
        floaters[index].ingest = 0.0001
        floaters[index].ingestOrigin = floaters[index].position
        floaters[index].velocity = .zero
        floaters[index].visualScale = 1
        onLetterEaten?()
    }

    /// Pulls caught letters into the head, then starts the existing swallow-down-the-body swell.
    private func advanceIngests(step: CGFloat) {
        let mouth = glyphs.first?.position ?? head
        var finished: [Int] = []
        for index in activeFloaters {
            guard floaters.indices.contains(index), floaters[index].isIngesting else { continue }
            var floater = floaters[index]
            floater.ingest = min(1, floater.ingest + step / ingestDuration)
            let t = floater.ingest
            // Ease-in cubic: hangs for a beat, then snaps into the mouth.
            let pull = t * t * t
            floater.position = CGPoint(
                x: floater.ingestOrigin.x + (mouth.x - floater.ingestOrigin.x) * pull,
                y: floater.ingestOrigin.y + (mouth.y - floater.ingestOrigin.y) * pull
            )
            floater.visualScale = 1 - 0.92 * pull
            floater.spin += (14 + 40 * pull) * step
            floaters[index] = floater
            if t >= 1 {
                finished.append(index)
            }
        }
        for index in finished {
            finishIngest(at: index)
        }
    }

    private func finishIngest(at index: Int) {
        guard floaters.indices.contains(index) else { return }
        let character = floaters[index].character
        swallow(character)
        if isDead {
            return
        }
        if mode == .classic {
            floaters[index].isCollected = true
            floaters[index].ingest = 0
            floaters[index].visualScale = 1
            refreshActiveFloaters()
        } else {
            recycle(index)
        }
    }

    /// Death and shatter drop anything mid-suck back onto the field at its last drawn place.
    private func cancelIngests() {
        for index in floaters.indices where floaters[index].isIngesting {
            floaters[index].ingest = 0
            floaters[index].visualScale = 1
            if floaters[index].velocity == .zero {
                floaters[index].velocity = randomDrift()
            }
        }
    }

    /// The body nudges letters out of its path, so nothing is ever drawn on top of the snake.
    /// Spatial grid keeps this near O(floaters + glyphs) instead of O(floaters × glyphs).
    private func shoulderFloatersAside() {
        guard glyphs.count > 1, !activeFloaters.isEmpty else { return }
        let bodyRadius = radius(for: font.pointSize)
        let cellSize = max(bodyRadius * 2 + floaterGap + floaterMaxSize, 56)

        var grid: [Int: [Int]] = [:]
        grid.reserveCapacity(glyphs.count)
        for glyphIndex in 1 ..< glyphs.count {
            let position = glyphs[glyphIndex].position
            let key = Self.spatialKey(x: position.x, y: position.y, cellSize: cellSize)
            grid[key, default: []].append(glyphIndex)
        }

        for index in activeFloaters {
            guard floaters.indices.contains(index) else { continue }
            var floater = floaters[index]
            if floater.swallowGrace > 0 || floater.isCollected || floater.isIngesting { continue }

            let cellX = Int(floor(floater.position.x / cellSize))
            let cellY = Int(floor(floater.position.y / cellSize))
            for dy in -1 ... 1 {
                for dx in -1 ... 1 {
                    guard let neighbors = grid[Self.packSpatialKey(cellX + dx, cellY + dy)] else { continue }
                    for glyphIndex in neighbors {
                        let glyph = glyphs[glyphIndex]
                        let gdx = floater.position.x - glyph.position.x
                        let gdy = floater.position.y - glyph.position.y
                        let minimum = bodyRadius + floater.radius + floaterGap
                        let squared = gdx * gdx + gdy * gdy
                        guard squared < minimum * minimum else { continue }

                        let distance = max(sqrt(squared), 0.0001)
                        let nx = gdx / distance
                        let ny = gdy / distance
                        let push = min(minimum - distance, maxSeparationPerFrame)
                        floater.position.x += nx * push
                        floater.position.y += ny * push

                        // Carry a little of the body's momentum so it glides clear instead of snapping.
                        let along = floater.velocity.x * nx + floater.velocity.y * ny
                        let wake = speed * 0.45
                        if along < wake {
                            floater.velocity.x += nx * (wake - along) * 0.25
                            floater.velocity.y += ny * (wake - along) * 0.25
                        }
                    }
                }
            }
            bounceOffRim(&floater)
            floaters[index] = floater
        }
    }

    private func bounceOffRim(_ floater: inout Floater) {
        let limit = worldRadius - edgeInset - floater.radius
        let dx = floater.position.x - worldCenter.x
        let dy = floater.position.y - worldCenter.y
        let distance = hypot(dx, dy)
        guard distance > limit, distance > 0.0001 else { return }

        let nx = dx / distance
        let ny = dy / distance
        floater.position.x = worldCenter.x + nx * limit
        floater.position.y = worldCenter.y + ny * limit

        let alongNormal = floater.velocity.x * nx + floater.velocity.y * ny
        guard alongNormal > 0 else { return }
        floater.velocity.x -= (1 + floaterRestitution) * alongNormal * nx
        floater.velocity.y -= (1 + floaterRestitution) * alongNormal * ny
        // Glancing contact adds spin; tilt is still capped to 25°–40°.
        let alongTangent = -floater.velocity.x * ny + floater.velocity.y * nx
        floater.spin += alongTangent * 0.0016
    }

    /// Elastic pass over the on-screen letters. Mass scales with area, so big letters shove small ones.
    /// Spatial hashing keeps pair tests near-linear when many floaters share the camera.
    private func resolveFloaterCollisions() {
        guard activeFloaters.count > 1 else { return }

        let cellSize = max(floaterMaxSize * 2 + floaterGap, 48)
        var grid: [Int: [Int]] = [:]
        grid.reserveCapacity(activeFloaters.count)
        for floaterIndex in activeFloaters {
            guard floaters.indices.contains(floaterIndex) else { continue }
            let position = floaters[floaterIndex].position
            let key = Self.spatialKey(x: position.x, y: position.y, cellSize: cellSize)
            grid[key, default: []].append(floaterIndex)
        }

        var checked: Set<UInt64> = []
        checked.reserveCapacity(activeFloaters.count * 2)

        for floaterIndex in activeFloaters {
            guard floaters.indices.contains(floaterIndex) else { continue }
            let position = floaters[floaterIndex].position
            let cellX = Int(floor(position.x / cellSize))
            let cellY = Int(floor(position.y / cellSize))
            for dy in -1 ... 1 {
                for dx in -1 ... 1 {
                    guard let neighbors = grid[Self.packSpatialKey(cellX + dx, cellY + dy)] else { continue }
                    for otherIndex in neighbors where otherIndex > floaterIndex {
                        let pair = (UInt64(floaterIndex) << 32) | UInt64(otherIndex)
                        guard checked.insert(pair).inserted else { continue }
                        guard floaters.indices.contains(floaterIndex), floaters.indices.contains(otherIndex) else { continue }
                        var first = floaters[floaterIndex]
                        var second = floaters[otherIndex]
                        if first.isIngesting || second.isIngesting { continue }

                        let sepX = second.position.x - first.position.x
                        let sepY = second.position.y - first.position.y
                        let minimum = first.radius + second.radius + floaterGap
                        let squared = sepX * sepX + sepY * sepY
                        guard squared < minimum * minimum else { continue }

                        let distance = max(sqrt(squared), 0.0001)
                        let nx = sepX / distance
                        let ny = sepY / distance
                        let massA = first.fontSize * first.fontSize
                        let massB = second.fontSize * second.fontSize
                        let total = massA + massB

                        let push = min(minimum - distance, maxSeparationPerFrame)
                        first.position.x -= nx * push * (massB / total)
                        first.position.y -= ny * push * (massB / total)
                        second.position.x += nx * push * (massA / total)
                        second.position.y += ny * push * (massA / total)

                        let relativeX = second.velocity.x - first.velocity.x
                        let relativeY = second.velocity.y - first.velocity.y
                        let closing = relativeX * nx + relativeY * ny
                        if closing < 0 {
                            let impulse = -(1 + floaterRestitution) * closing / total
                            first.velocity.x -= impulse * massB * nx
                            first.velocity.y -= impulse * massB * ny
                            second.velocity.x += impulse * massA * nx
                            second.velocity.y += impulse * massA * ny

                            // Off-centre hits trade a little angular momentum.
                            let alongTangent = -relativeX * ny + relativeY * nx
                            first.spin -= alongTangent * 0.0025
                            second.spin += alongTangent * 0.0025
                        }

                        floaters[floaterIndex] = first
                        floaters[otherIndex] = second
                    }
                }
            }
        }
    }

    // MARK: Trail

    /// Lays the body out behind the head as a gentle wave so the whole word is visible at spawn.
    private func fillTrailBehindHead() {
        let length = bodyLength + 40
        let wavelength: CGFloat = 280
        let swing: CGFloat = 0.9

        var points: [CGPoint] = []
        var headings: [CGFloat] = []
        var point = head
        var travelled: CGFloat = 0

        // Tip first (will reverse at the end).
        points.append(point)
        headings.append(heading)

        while travelled < length {
            travelled += trailSampleSpacing
            let angle = heading + swing * sin(2 * .pi * travelled / wavelength)
            point.x -= cos(angle) * trailSampleSpacing
            point.y -= sin(angle) * trailSampleSpacing
            points.append(point)
            headings.append(angle)
        }

        trail = points.reversed()
        trailHeadings = headings.reversed()
        headingCache.removeAll(keepingCapacity: true)
    }

    /// Keeps the trail tip glued to the live head every frame (no discrete snapping),
    /// and commits a new sample only once the open segment reaches `trailSampleSpacing`.
    private func updateTrail(with point: CGPoint) {
        if trail.isEmpty {
            trail = [point]
            trailHeadings = [heading]
            return
        }

        let tipIndex = trail.count - 1
        if tipIndex == 0 {
            let dist = hypot(point.x - trail[0].x, point.y - trail[0].y)
            if dist < trailSampleSpacing {
                trail[0] = point
                trailHeadings[0] = heading
            } else {
                trail.append(point)
                trailHeadings.append(heading)
            }
            return
        }

        let prev = trail[tipIndex - 1]
        let committedLength = hypot(trail[tipIndex].x - prev.x, trail[tipIndex].y - prev.y)

        if committedLength < trailSampleSpacing {
            // Still forming the current segment — slide the tip to the live head.
            trail[tipIndex] = point
            trailHeadings[tipIndex] = heading
        } else {
            // Segment is long enough; freeze it and open a new tip at the head.
            trail.append(point)
            trailHeadings.append(heading)
        }

        trimTrail()
    }

    private func trimTrail() {
        let swallowSlack = CGFloat(swallowing.count) * (font.pointSize + tracking)
        let keep = bodyLength + swallowSlack + 120
        var length: CGFloat = 0
        var cut = 0
        var index = trail.count - 1
        while index > 0 {
            let a = trail[index]
            let b = trail[index - 1]
            length += hypot(a.x - b.x, a.y - b.y)
            if length > keep {
                cut = index - 1
                break
            }
            index -= 1
        }
        if cut > 0 {
            trail.removeFirst(cut)
            trailHeadings.removeFirst(cut)
        }
    }

    // MARK: Layout

    /// Samples trail headings every `headingCacheStep` points back from the tip so bend spacing
    /// is O(1) per letter instead of re-walking the polyline for each gap.
    private func rebuildHeadingCache() {
        headingCache.removeAll(keepingCapacity: true)
        guard trail.count >= 2, trail.count == trailHeadings.count else { return }

        headingCache.reserveCapacity(Int(bodyLength / headingCacheStep) + 64)
        var nextSample: CGFloat = 0
        var index = trail.count - 1
        var walked: CGFloat = 0

        while index > 0 {
            let near = trail[index]
            let far = trail[index - 1]
            let dx = near.x - far.x
            let dy = near.y - far.y
            let segment = hypot(dx, dy)
            if segment > 0.0001 {
                let headingNear = trailHeadings[index]
                let headingFar = trailHeadings[index - 1]
                while nextSample <= walked + segment {
                    let t = (nextSample - walked) / segment
                    headingCache.append(Self.lerpAngle(headingNear, headingFar, t))
                    nextSample += headingCacheStep
                }
                walked += segment
            }
            index -= 1
        }

        if headingCache.isEmpty, let tip = trailHeadings.last {
            headingCache.append(tip)
        }
    }

    /// Heading of the trail at `offset` back from the head. Nil until there is a path to sample.
    private func heading(at offset: CGFloat) -> CGFloat? {
        if headingCache.isEmpty {
            rebuildHeadingCache()
        }
        guard !headingCache.isEmpty else { return nil }
        let i = min(max(Int(offset / headingCacheStep), 0), headingCache.count - 1)
        return headingCache[i]
    }

    /// Extra tracking only for the pair currently sitting on a curve. Straight gaps stay at `tracking`.
    private func extraTrackingAtBend(around offset: CGFloat) -> CGFloat {
        let halfWindow = bendHeadingWindow / 2
        guard let behind = heading(at: max(0, offset - halfWindow)),
              let ahead = heading(at: offset + halfWindow)
        else { return 0 }
        let turn = abs(Self.normalizedAngle(ahead - behind))
        let amount = min(turn / (.pi / 2), 1)
        return bendExtraTracking * amount * amount
    }

    /// Walks the trail from the head backwards, dropping a glyph at each letter's current offset.
    private func layoutGlyphs() {
        guard trail.count >= 2, trail.count == trailHeadings.count, !body.isEmpty else { return }

        // Classic/Time Attack grow by appending, so offsets are usually already sorted.
        let order: [Int]
        var sorted = true
        for index in 1 ..< body.count {
            if body[index].offset < body[index - 1].offset {
                sorted = false
                break
            }
        }
        if sorted {
            order = Array(body.indices)
        } else {
            // A letter emerging starts out on top of the one ahead of it, so visit by distance.
            // Ties break toward the front, keeping the head first for the mouth.
            order = body.indices.sorted { (body[$0].offset, $0) < (body[$1].offset, $1) }
        }

        var result: [Glyph] = []
        result.reserveCapacity(order.count)

        var index = trail.count - 1
        var walked: CGFloat = 0
        var cursor = 0
        var forward = CGPoint(x: cos(heading), y: sin(heading))

        while cursor < order.count, index > 0 {
            let near = trail[index]
            let far = trail[index - 1]
            let dx = near.x - far.x
            let dy = near.y - far.y
            let segment = hypot(dx, dy)

            if segment > 0.0001 {
                forward = CGPoint(x: dx / segment, y: dy / segment)
                let headingNear = trailHeadings[index]
                let headingFar = trailHeadings[index - 1]

                while cursor < order.count, body[order[cursor]].offset <= walked + segment {
                    let t = (body[order[cursor]].offset - walked) / segment
                    // Face letters toward the tail so "snakespeare" reads head → tail.
                    let travelAngle = Self.lerpAngle(headingNear, headingFar, t)
                    result.append(
                        glyph(
                            at: order[cursor],
                            position: CGPoint(x: near.x - dx * t, y: near.y - dy * t),
                            angle: travelAngle + .pi
                        )
                    )
                    cursor += 1
                }
                walked += segment
            }
            index -= 1
        }

        if cursor < order.count, let tail = trail.first {
            let travelAngle = trailHeadings.first ?? atan2(forward.y, forward.x)
            while cursor < order.count {
                let back = body[order[cursor]].offset - walked
                result.append(
                    glyph(
                        at: order[cursor],
                        position: CGPoint(x: tail.x - forward.x * back, y: tail.y - forward.y * back),
                        angle: travelAngle + .pi
                    )
                )
                cursor += 1
            }
        }

        glyphs = result
    }

    private func glyph(at index: Int, position: CGPoint, angle: CGFloat) -> Glyph {
        let letter = body[index]
        return Glyph(
            character: letter.character,
            position: position,
            angle: angle,
            opacity: letter.opacity,
            scale: drawnScale(of: letter),
            glow: sin(.pi * letter.wordGlow)
        )
    }

    // MARK: Helpers

    private static func spatialKey(x: CGFloat, y: CGFloat, cellSize: CGFloat) -> Int {
        packSpatialKey(Int(floor(x / cellSize)), Int(floor(y / cellSize)))
    }

    private static func packSpatialKey(_ cellX: Int, _ cellY: Int) -> Int {
        // Cantor-style mix that stays stable for negative world coords.
        let x = cellX &+ 0x7FFF
        let y = cellY &+ 0x7FFF
        return (x &<< 16) &+ y
    }

    private static func width(of character: Character, in font: UIFont) -> CGFloat {
        (String(character) as NSString).size(withAttributes: [.font: font]).width
    }

    private static func normalizedAngle(_ angle: CGFloat) -> CGFloat {
        atan2(sin(angle), cos(angle))
    }

    /// Cubic ease-out: quick off the mark, gentle into place.
    private static func easeOut(_ t: CGFloat) -> CGFloat {
        let clamped = min(max(t, 0), 1)
        return 1 - pow(1 - clamped, 3)
    }

    /// Shortest-path interpolation between two angles.
    private static func lerpAngle(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat {
        a + normalizedAngle(b - a) * t
    }

    private func distance(from point: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let abx = b.x - a.x
        let aby = b.y - a.y
        let lengthSquared = abx * abx + aby * aby
        guard lengthSquared > 0.0001 else {
            return hypot(point.x - a.x, point.y - a.y)
        }
        let t = min(max(((point.x - a.x) * abx + (point.y - a.y) * aby) / lengthSquared, 0), 1)
        return hypot(point.x - (a.x + t * abx), point.y - (a.y + t * aby))
    }
}
