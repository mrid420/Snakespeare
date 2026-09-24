//
//  DailyProgress.swift
//  Snakespeare
//

import Foundation

/// One word and one Daily score per personal day, unlimited retries until a win.
/// HUD keeps the day's best; career only gains when that best rises; a win locks it.
/// A day is 24 hours from when this install first started, not local midnight,
/// so two players who begin at different times roll over at different hours.
@Observable
@MainActor
final class DailyProgress {
    /// Testing: a new Daily word on each app launch. Set `false` for production (one word per personal day).
    static let dealNewWordOnLaunch = false

    private(set) var todaysWord: [Character] = Array("lantern")
    private(set) var todaysScore = 0
    private(set) var isScoreLocked = false

    private let epochKey = "snakespeare.daily.epoch"
    private let periodKey = "snakespeare.daily.period"
    private let wordKey = "snakespeare.daily.word"
    private let scoreKey = "snakespeare.daily.score"
    private let lockedKey = "snakespeare.daily.locked"
    private static let dayLength: TimeInterval = 24 * 60 * 60
    private var hasDealtThisLaunch = false

    init() {
        rollIfNeeded()
    }

    func rollIfNeeded() {
        if Self.dealNewWordOnLaunch {
            guard !hasDealtThisLaunch else { return }
            hasDealtThisLaunch = true
            dealNewWord()
            return
        }

        let defaults = UserDefaults.standard
        let now = Date().timeIntervalSince1970
        let epoch = personalEpoch(now: now, defaults: defaults)
        let period = Int(floor((now - epoch) / Self.dayLength))

        if defaults.object(forKey: periodKey) as? Int == period,
           let stored = defaults.string(forKey: wordKey), !stored.isEmpty {
            todaysWord = Array(stored)
            todaysScore = max(0, defaults.integer(forKey: scoreKey))
            isScoreLocked = defaults.bool(forKey: lockedKey)
            return
        }

        dealNewWord(period: period)
    }

    /// Floor HUD: never below today's best, never above it after a win.
    func displayedScore(runScore: Int) -> Int {
        if isScoreLocked { return todaysScore }
        return max(todaysScore, max(0, runScore))
    }

    /// Banks `max(best, this run)` and locks on a win. Returns career points to add.
    @discardableResult
    func applyAttempt(score: Int, didWin: Bool) -> Int {
        if isScoreLocked { return 0 }
        let raised = max(todaysScore, max(0, score))
        let delta = raised - todaysScore
        todaysScore = raised
        if didWin {
            isScoreLocked = true
        }
        persistScore()
        return delta
    }

    private func dealNewWord(period: Int? = nil) {
        let word = WordBank.shared.next()
        todaysWord = word
        todaysScore = 0
        isScoreLocked = false
        let defaults = UserDefaults.standard
        if let period {
            defaults.set(period, forKey: periodKey)
        }
        defaults.set(String(word), forKey: wordKey)
        persistScore()
    }

    private func persistScore() {
        let defaults = UserDefaults.standard
        defaults.set(todaysScore, forKey: scoreKey)
        defaults.set(isScoreLocked, forKey: lockedKey)
    }

    /// First-launch timestamp for this install. Returning players without an
    /// epoch keep their current word and start their 24-hour clock now.
    private func personalEpoch(now: TimeInterval, defaults: UserDefaults) -> TimeInterval {
        if let stored = defaults.object(forKey: epochKey) as? Double {
            return stored
        }
        defaults.set(now, forKey: epochKey)
        defaults.set(0, forKey: periodKey)
        return now
    }
}
