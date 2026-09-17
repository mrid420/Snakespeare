//
//  DailyProgress.swift
//  Snakespeare
//

import Foundation

/// Free tier: one word per personal day, unlimited retries.
/// A day is 24 hours from when this install first started, not local midnight,
/// so two players who begin at different times roll over at different hours.
@Observable
@MainActor
final class DailyProgress {
    /// Testing: a new Daily word on each app launch. Set `false` for production (one word per personal day).
    static let dealNewWordOnLaunch = false

    private(set) var todaysWord: [Character] = Array("lantern")

    private let epochKey = "snakespeare.daily.epoch"
    private let periodKey = "snakespeare.daily.period"
    private let wordKey = "snakespeare.daily.word"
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
            return
        }

        dealNewWord(period: period)
    }

    private func dealNewWord(period: Int? = nil) {
        let word = WordBank.shared.next()
        todaysWord = word
        let defaults = UserDefaults.standard
        if let period {
            defaults.set(period, forKey: periodKey)
        }
        defaults.set(String(word), forKey: wordKey)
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
