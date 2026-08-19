//
//  WordHints.swift
//  Snakespeare
//

import Foundation

/// One-line clues for the live puzzle word. Each tap deals the next unused line.
/// Six clues per word, hardest first, from the WordBank entry. Extra taps stay
/// on the easiest line. None of the six name letters, counts, or positions.
final class WordHints {
    static let shared = WordHints()

    static let hintCount = 6

    private var cursors: [String: Int] = [:]

    private init() {}

    func next(for word: [Character]) -> String {
        let key = String(word)
        let sourced = WordBank.shared.hints(for: word)
        let hints = Array((sourced.isEmpty ? Self.generic : sourced).prefix(Self.hintCount))
        let index = cursors[key] ?? 0
        cursors[key] = index + 1
        return hints[min(index, hints.count - 1)]
    }

    private static let generic: [String] = [
        "Picture the everyday thing or idea, not a brand and not a person's name.",
        "It is an ordinary English word with a plain meaning you could look up.",
        "A simpler cousin of the same idea.",
        "Say it out loud and count the beats.",
        "You could drop it into a plain sentence and the sentence would still make sense.",
        "It belongs to a familiar category: nature, weather, a place, or a thing you can picture.",
    ]
}
