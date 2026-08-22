//
//  WordLexicon.swift
//  Snakespeare
//

import Foundation

/// English words used to bait the field with letters that continue a different
/// word than the one the snake is spelling.
final class WordLexicon {
    private final class Node {
        var children: [Character: Node] = [:]
        /// Complete dictionary words that pass through this node.
        var wordCount = 0
    }

    static let bundled = WordLexicon(words: WordLexicon.loadBundledWords())

    private let root = Node()

    init(words: [String]) {
        for word in words {
            insert(word)
        }
    }

    /// Next letters of dictionary words that share `prefix`, minus the intended continuation.
    func decoyLetters(after prefix: ArraySlice<Character>, excluding correct: Character?) -> [Character] {
        guard let node = node(after: prefix) else { return [] }
        return node.children.keys.filter { $0 != correct }
    }

    /// Other dictionary words that share `prefix` but continue with a letter other than `correct`.
    func branchingWordCount(after prefix: ArraySlice<Character>, excluding correct: Character?) -> Int {
        guard let node = node(after: prefix) else { return 0 }
        return node.children.reduce(0) { total, pair in
            pair.key == correct ? total : total + pair.value.wordCount
        }
    }

    /// Highest sibling-word count across prefixes the player actually hunts from.
    /// `fromPrefixLength` skips letters the run gives away for free (the seed).
    func decoyRichness(of word: [Character], fromPrefixLength: Int = 1) -> Int {
        guard word.count > fromPrefixLength else { return 0 }
        var best = 0
        for length in fromPrefixLength ..< word.count {
            let count = branchingWordCount(
                after: word.prefix(length),
                excluding: word[length]
            )
            if count > best { best = count }
        }
        return best
    }

    func passesDecoyRichness(_ word: [Character], minimumOtherWords: Int = 2, fromPrefixLength: Int = 1) -> Bool {
        decoyRichness(of: word, fromPrefixLength: fromPrefixLength) >= minimumOtherWords
    }

    private func node(after prefix: ArraySlice<Character>) -> Node? {
        var node = root
        for character in prefix {
            guard let next = node.children[character] else { return nil }
            node = next
        }
        return node
    }

    private func insert(_ word: String) {
        var node = root
        node.wordCount += 1
        for character in word {
            if let existing = node.children[character] {
                node = existing
            } else {
                let created = Node()
                node.children[character] = created
                node = created
            }
            node.wordCount += 1
        }
    }

    private static func loadBundledWords() -> [String] {
        guard let url = Bundle.main.url(forResource: "words", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8)
        else {
            return []
        }
        return text.split(whereSeparator: \.isNewline).map(String.init)
    }
}
