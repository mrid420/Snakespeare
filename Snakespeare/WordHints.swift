//
//  WordHints.swift
//  Snakespeare
//

import Foundation

/// One-line clues for the live puzzle word. Six clues per word, hardest first,
/// from the WordBank entry. After those are spent, further hint taps reveal
/// remaining letters one by one (handled by the engine).
final class WordHints {
    static let shared = WordHints()

    static let hintCount = 6

    private init() {}

    /// Clue at `index` for `word` (0 = hardest). Indices past the bank fall back to the easiest line.
    func clue(for word: [Character], at index: Int) -> String {
        let sourced = WordBank.shared.hints(for: word)
        let hints = Array((sourced.isEmpty ? Self.generic : sourced).prefix(Self.hintCount))
        guard !hints.isEmpty else { return Self.generic[min(index, Self.generic.count - 1)] }
        return hints[min(max(index, 0), hints.count - 1)]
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
