//
//  ScoreStore.swift
//  Snakespeare
//

import Foundation

/// Persists completed run scores in `UserDefaults`.
enum ScoreStore {
    struct Entry: Codable, Identifiable, Sendable {
        let id: UUID
        let word: String
        let score: Int
        let didWin: Bool
        let timestamp: Date
    }

    private static let storageKey = "snakespeare.scores"
    private static let careerKey = "snakespeare.careerScore"
    private static let careerSeededKey = "snakespeare.careerScore.seeded"
    private static let lastPushedKey = "snakespeare.careerScore.lastPushed"
    private static let maxEntries = 200

    /// Running total across Daily Word, Classic, and Time Attack.
    static var careerScore: Int {
        UserDefaults.standard.integer(forKey: careerKey)
    }

    /// One-time fill from saved run history so existing installs are not stuck at 0.
    static func ensureCareerSeeded() {
        guard !UserDefaults.standard.bool(forKey: careerSeededKey) else { return }
        if careerScore == 0 {
            let sum = load().reduce(0) { $0 + max($1.score, 0) }
            if sum > 0 {
                UserDefaults.standard.set(sum, forKey: careerKey)
            }
        }
        UserDefaults.standard.set(true, forKey: careerSeededKey)
    }

    static func addCareerPoints(_ points: Int) {
        guard points > 0 else { return }
        UserDefaults.standard.set(careerScore + points, forKey: careerKey)
    }

    static func replaceCareerScore(_ value: Int) {
        UserDefaults.standard.set(max(0, value), forKey: careerKey)
    }

    /// Career total last written to CloudKit. Unsynced local points are `careerScore - lastPushed`.
    static var lastPushedCareerScore: Int {
        UserDefaults.standard.integer(forKey: lastPushedKey)
    }

    static func setLastPushedCareerScore(_ value: Int) {
        UserDefaults.standard.set(max(0, value), forKey: lastPushedKey)
    }

    static func save(word: String, score: Int, didWin: Bool) {
        var entries = load()
        entries.insert(
            Entry(
                id: UUID(),
                word: word,
                score: score,
                didWin: didWin,
                timestamp: Date()
            ),
            at: 0
        )
        if entries.count > maxEntries {
            entries.removeLast(entries.count - maxEntries)
        }
        guard let data = try? JSONEncoder().encode(entries) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }

    static func load() -> [Entry] {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let entries = try? JSONDecoder().decode([Entry].self, from: data) else {
            return []
        }
        return entries
    }
}
