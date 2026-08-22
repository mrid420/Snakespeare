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
    private static let maxEntries = 200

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
