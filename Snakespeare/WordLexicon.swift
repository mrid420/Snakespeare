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
        /// True when this node is the end of at least one dictionary word.
        var isTerminal = false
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
        let blocked: Set<Character> = correct.map { [$0] } ?? []
        return decoyLetters(after: prefix, excluding: blocked)
    }

    func decoyLetters(after prefix: ArraySlice<Character>, excluding blocked: Set<Character>) -> [Character] {
        guard let node = node(after: prefix) else { return [] }
        return node.children.keys.filter { !blocked.contains($0) }
    }

    func isWord(_ letters: [Character]) -> Bool {
        guard let node = node(after: letters[...]) else { return false }
        return node.isTerminal
    }

    func isPrefix(_ letters: [Character]) -> Bool {
        node(after: letters[...]) != nil
    }

    func hasExtensions(_ letters: [Character]) -> Bool {
        guard let node = node(after: letters[...]) else { return false }
        return !node.children.isEmpty
    }

    /// Two or three real dictionary completions of `prefix`, biased toward different next letters.
    /// Used only to weight the field — never as a hidden target the player must spell.
    func samplePlausibleWords(after prefix: [Character], count: Int, minLength: Int, maxLength: Int = 12) -> [[Character]] {
        let wanted = min(max(count, 0), 3)
        guard wanted > 0, let start = node(after: prefix[...]) else { return [] }

        var results: [[Character]] = []
        var seen = Set<[Character]>()
        let children = start.children.shuffled()

        for (letter, child) in children {
            guard results.count < wanted else { break }
            if let word = randomCompletion(from: child, soFar: prefix + [letter], minLength: minLength, maxLength: maxLength),
               seen.insert(word).inserted {
                results.append(word)
            }
        }

        if results.count < wanted {
            for _ in 0 ..< 8 {
                guard results.count < wanted else { break }
                guard let (letter, child) = start.children.randomElement() else { break }
                if let word = randomCompletion(from: child, soFar: prefix + [letter], minLength: minLength, maxLength: maxLength),
                   seen.insert(word).inserted {
                    results.append(word)
                }
            }
        }

        return results
    }

    private func randomCompletion(from start: Node, soFar: [Character], minLength: Int, maxLength: Int) -> [Character]? {
        var node = start
        var word = soFar
        if word.count > maxLength { return nil }
        for _ in 0 ..< 16 {
            if node.isTerminal, word.count >= minLength, word.count <= maxLength, node.children.isEmpty {
                return word
            }
            if node.isTerminal, word.count >= minLength, word.count <= maxLength, Double.random(in: 0 ..< 1) < 0.4 {
                return word
            }
            if word.count >= maxLength {
                return node.isTerminal && word.count >= minLength ? word : nil
            }
            guard let next = weightedChild(of: node) else {
                return node.isTerminal && word.count >= minLength && word.count <= maxLength ? word : nil
            }
            word.append(next.0)
            node = next.1
        }
        return node.isTerminal && word.count >= minLength && word.count <= maxLength ? word : nil
    }

    private func weightedChild(of node: Node) -> (Character, Node)? {
        let total = node.children.values.reduce(0) { $0 + max($1.wordCount, 1) }
        guard total > 0 else { return node.children.randomElement().map { ($0.key, $0.value) } }
        var ticket = Int.random(in: 0 ..< total)
        for (letter, child) in node.children {
            ticket -= max(child.wordCount, 1)
            if ticket < 0 { return (letter, child) }
        }
        return node.children.randomElement().map { ($0.key, $0.value) }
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
        node.isTerminal = true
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
