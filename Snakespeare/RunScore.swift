//
//  RunScore.swift
//  Snakespeare
//

import Foundation

/// Tracks score for a single run. Letter pickups live-update; clean-run bonus applies only on a win.
@Observable
@MainActor
final class RunScoreTracker {
    static let pointsPerLetter = 10
    static let hintPenalty = 5
    static let purgePenalty = 3
    static let streakThreshold = 3
    static let streakBonus = 3
    static let streakPenalty = 3

    private(set) var correctLettersCollected = 0
    private(set) var hintsUsed = 0
    private(set) var purgesUsed = 0

    private var hadIncorrectLetter = false
    private var consecutiveCorrect = 0
    private var consecutiveIncorrect = 0
    private var streakBonusTotal = 0
    private var streakPenaltyTotal = 0

    private var wordBonus = 0

    var wordLength: Int

    init(wordLength: Int) {
        self.wordLength = wordLength
    }

    func reset(wordLength: Int) {
        self.wordLength = wordLength
        correctLettersCollected = 0
        hintsUsed = 0
        purgesUsed = 0
        hadIncorrectLetter = false
        consecutiveCorrect = 0
        consecutiveIncorrect = 0
        streakBonusTotal = 0
        streakPenaltyTotal = 0
        wordBonus = 0
    }

    func recordLetter(isCorrect: Bool) {
        if isCorrect {
            correctLettersCollected += 1
            consecutiveIncorrect = 0
            consecutiveCorrect += 1
            if consecutiveCorrect >= Self.streakThreshold {
                streakBonusTotal += Self.streakBonus
                consecutiveCorrect = 0
            }
        } else {
            hadIncorrectLetter = true
            consecutiveCorrect = 0
            consecutiveIncorrect += 1
            if consecutiveIncorrect >= Self.streakThreshold {
                streakPenaltyTotal += Self.streakPenalty
                consecutiveIncorrect = 0
            }
        }
    }

    func recordWord(_ word: String) {
        wordBonus += word.count * Self.pointsPerLetter
    }

    func recordHint() {
        hintsUsed += 1
    }

    func recordPurge() {
        purgesUsed += 1
    }

    var isCleanRun: Bool {
        hintsUsed == 0 && purgesUsed == 0 && !hadIncorrectLetter
    }

    /// Half the base value of spelling the full word (e.g. 30 for a six-letter word).
    var cleanRunBonus: Int {
        wordLength * Self.pointsPerLetter / 2
    }

    func score(didWin: Bool) -> Int {
        var total = correctLettersCollected * Self.pointsPerLetter
            + wordBonus
            + streakBonusTotal
            - streakPenaltyTotal
            - hintsUsed * Self.hintPenalty
            - purgesUsed * Self.purgePenalty
        if didWin, isCleanRun {
            total += cleanRunBonus
        }
        return max(0, total)
    }
}
