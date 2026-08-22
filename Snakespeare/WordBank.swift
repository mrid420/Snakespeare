//
//  WordBank.swift
//  Snakespeare
//

import Foundation

/// Deals a puzzle word for each run. New players get a short consecutive opening
/// of long everyday words so the first runs have distance in them; moderate words
/// mix in after a few wins. Hard and Expert join later. Letter-spawn mix is
/// untouched — this only picks the word.
final class WordBank {
    static let shared = WordBank()

    /// Total wins required before moderate everyday words join the opening pool.
    static let moderateUnlockWins = 6
    /// Easy + moderate wins required before Hard words join the rotation.
    static let hardUnlockWins = 12
    /// Total wins required before Expert (Hardcore vocabulary) joins the rotation.
    static let expertUnlockWins = 40

    /// Six sentences, hardest first. Letter facts stay out — the HUD already shows those.
    struct Puzzle {
        let word: String
        let hints: [String]

        init(_ word: String, _ hints: [String]) {
            self.word = word
            self.hints = hints
        }
    }

    private enum Tier {
        case easy, moderate, hard, expert
    }

    private struct Entry {
        let letters: [Character]
        let tier: Tier
        let hints: [String]
    }

    private let catalog: [Entry]
    private var remaining: [[Character]] = []
    /// How many opening long-words have already been dealt to this install.
    private var openingCursor: Int

    private var moderateWins: Int
    private var totalWins: Int
    private var solvedWords: Set<String>

    private let moderateWinsKey = "snakespeare.moderateWins"
    private let totalWinsKey = "snakespeare.totalWins"
    private let solvedWordsKey = "snakespeare.solvedWords"
    private let openingCursorKey = "snakespeare.openingCursor"
    /// Same key DailyProgress uses; presence means this install already had a day dealt.
    private let dailyWordKey = "snakespeare.daily.word"

    private init() {
        let defaults = UserDefaults.standard
        moderateWins = defaults.integer(forKey: moderateWinsKey)
        totalWins = defaults.integer(forKey: totalWinsKey)
        solvedWords = Set(defaults.stringArray(forKey: solvedWordsKey) ?? [])

        catalog = Self.buildCatalog()

        if defaults.object(forKey: openingCursorKey) == nil {
            let returning = totalWins > 0
                || !solvedWords.isEmpty
                || defaults.string(forKey: dailyWordKey) != nil
            openingCursor = returning ? Self.openingPuzzles.count : 0
            defaults.set(openingCursor, forKey: openingCursorKey)
        } else {
            openingCursor = defaults.integer(forKey: openingCursorKey)
        }

        remaining = shuffledPool(excludingOpening: openingCursor < Self.openingPuzzles.count)
    }

    func next(avoiding previous: [Character]? = nil) -> [Character] {
        if openingCursor < Self.openingPuzzles.count {
            let letters = Array(Self.openingPuzzles[openingCursor].word)
            openingCursor += 1
            UserDefaults.standard.set(openingCursor, forKey: openingCursorKey)
            remaining.removeAll { $0 == letters }
            return letters
        }
        if remaining.isEmpty {
            remaining = shuffledPool(excludingOpening: false)
        }
        if let previous {
            remaining.removeAll { $0 == previous }
            if remaining.isEmpty {
                remaining = shuffledPool(excludingOpening: false).filter { $0 != previous }
            }
        }
        guard !remaining.isEmpty else {
            return previous ?? catalog.first?.letters ?? Array("lantern")
        }
        return remaining.removeLast()
    }

    func hints(for word: [Character]) -> [String] {
        catalog.first { $0.letters == word }?.hints ?? []
    }

    func recordWin(for word: [Character]) {
        let key = String(word)
        guard !solvedWords.contains(key) else { return }
        solvedWords.insert(key)
        UserDefaults.standard.set(Array(solvedWords), forKey: solvedWordsKey)

        let hadModerate = isModerateUnlocked
        let hadHard = isHardUnlocked
        let hadExpert = isExpertUnlocked

        totalWins += 1
        if catalog.contains(where: { $0.letters == word && ($0.tier == .easy || $0.tier == .moderate) }) {
            moderateWins += 1
        }

        UserDefaults.standard.set(moderateWins, forKey: moderateWinsKey)
        UserDefaults.standard.set(totalWins, forKey: totalWinsKey)

        if (!hadModerate && isModerateUnlocked)
            || (!hadHard && isHardUnlocked)
            || (!hadExpert && isExpertUnlocked) {
            let already = Set(remaining)
            let stillOpening = openingCursor < Self.openingPuzzles.count
            let opening = Set(Self.openingPuzzles.map { Array($0.word) })
            let extras = activePool().filter { letters in
                !already.contains(letters)
                    && letters != word
                    && !(stillOpening && opening.contains(letters))
            }.shuffled()
            remaining.append(contentsOf: extras)
        }
    }

    private var isModerateUnlocked: Bool { totalWins >= Self.moderateUnlockWins }
    private var isHardUnlocked: Bool { moderateWins >= Self.hardUnlockWins }
    private var isExpertUnlocked: Bool { totalWins >= Self.expertUnlockWins }

    private func shuffledPool(excludingOpening: Bool) -> [[Character]] {
        let opening = Set(Self.openingPuzzles.map { Array($0.word) })
        return activePool()
            .filter { !excludingOpening || !opening.contains($0) }
            .shuffled()
    }

    private func activePool() -> [[Character]] {
        catalog.compactMap { entry in
            switch entry.tier {
            case .easy:
                return entry.letters
            case .moderate:
                return isModerateUnlocked ? entry.letters : nil
            case .hard:
                return isHardUnlocked ? entry.letters : nil
            case .expert:
                return isExpertUnlocked ? entry.letters : nil
            }
        }
    }

    private static func buildCatalog() -> [Entry] {
        let source: [(Tier, [Puzzle])] = [
            (.easy, openingPuzzles + easyPuzzles),
            (.moderate, moderatePuzzles),
            (.hard, hardPuzzles),
            (.expert, expertPuzzles),
        ]
        var catalog: [Entry] = []
        for (tier, puzzles) in source {
            for puzzle in puzzles {
                #if DEBUG
                Self.validate(puzzle)
                #endif
                catalog.append(Entry(letters: Array(puzzle.word), tier: tier, hints: puzzle.hints))
            }
        }
        return catalog
    }

    #if DEBUG
    private static func validate(_ puzzle: Puzzle) {
        if puzzle.hints.count != 6 {
            print("Snakespeare: '\(puzzle.word)' has \(puzzle.hints.count) hints, expected 6")
        }
        let folded = puzzle.word.lowercased()
        let answer = try? NSRegularExpression(pattern: "\\b\(NSRegularExpression.escapedPattern(for: folded))\\b")
        let letterCount = try? NSRegularExpression(pattern: "\\b\\d+\\s*letters?\\b", options: .caseInsensitive)
        let letterPlace = try? NSRegularExpression(pattern: "\\b(first|second|third|fourth|fifth|last)\\s+letter\\b", options: .caseInsensitive)
        for (index, hint) in puzzle.hints.enumerated() {
            let range = NSRange(hint.startIndex..., in: hint)
            if let answer, answer.firstMatch(in: hint, range: range) != nil {
                print("Snakespeare: hint \(index + 1) for '\(puzzle.word)' contains the answer")
            }
            if let letterCount, letterCount.firstMatch(in: hint, range: range) != nil {
                print("Snakespeare: hint \(index + 1) for '\(puzzle.word)' mentions letter count")
            }
            if let letterPlace, letterPlace.firstMatch(in: hint, range: range) != nil {
                print("Snakespeare: hint \(index + 1) for '\(puzzle.word)' mentions a letter position")
            }
        }
        if puzzle.hints.count >= 5, !puzzle.hints[4].contains("___") {
            print("Snakespeare: hint 5 for '\(puzzle.word)' is missing a fill-in-the-blank")
        }
    }
    #endif
}
