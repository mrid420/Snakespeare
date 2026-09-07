//
//  GameOverCopy.swift
//  Snakespeare
//

import Foundation

/// Shakespearean send-off when a run ends. Win, near-miss, far-miss, and barely-played
/// lines live in separate banks; the shuffled banks deal without immediate repeats.
enum GameOverCopy {
    private static let win: [String] = [
        "Well spoken, wordsmith! The snake hath found its glory.",
        "Thy quill hath conquered, a victory worthy of the bard himself!",
        "Huzzah! Not a letter wasted, not a word unearned.",
        "The alphabet bows before thee, o master of verse!",
        "A triumph most eloquent, thy wit hath no equal this eve.",
        "Thou hast spoken true, and fortune smiles upon thy snake.",
        "Snakespeare himself would weep with pride, good player.",
        "Victory! Thy words shall echo through the ages.",
        "Well met, clever one, the letters yield to thy command.",
        "A masterstroke! Even kings envy such wordplay.",
        "All hail, victorious champion! Thee wonneth the game!",
        "Hark! The heavens ring with thy praise, valorous champion!",
        "By my troth, a magnificent conquest! Valorous champion!",
        "Joy and fair fortune attend thee! Thou hast mastered the field, champion!",
    ]

    /// Close: only one or two letters still missing from the word.
    private static let nearMiss: [String] = [
        "Fear not, thy tale is but half told.",
        "A worthy fall, good bard. E'en the greatest scribes did blot their pages first.",
        "Thou hast stumbled, not failed — rise, and spell anew!",
        "The tail grew short, but thy wit grows longer with each try.",
        "Alas, poor snake! Yet fortune favors those\nwho play again.",
        "This be not thine end, but merely Act One's close.",
        "Thy words did falter, but thy spirit did not.",
        "A gentle defeat, dear player, the next word calleth thy name.",
    ]

    /// Far: more than two letters still missing, and the snake grew past a single bite.
    private static let farMiss: [String] = [
        "Alack, thy vocabulary hath the depth of a puddle.",
        "Thy snake did perish in shame, as did thine dignity.",
        "Even the village fool doth know more words than thee.",
        "A tragedy worthy of the stage, thy skill, that is.",
        "Thou hast brought dishonor upon the entire language, good sir.",
        "Verily, a snail outpaceth thy wit this eve.",
        "The letters themselves did flee, fearing thy incompetence.",
        "One word? Prithee, didst thou even attempt to try?",
        "Thy performance hath moved me, to laughter, not tears.",
    ]

    private static var winDeck: [String] = []
    private static var nearDeck: [String] = []
    private static var farDeck: [String] = []
    private static var lastWin: String?
    private static var lastNear: String?
    private static var lastFar: String?

    static func timeUpLine(words: Int) -> String {
        if words <= 0 {
            return breakingSentences("The clock hath run out, and not a word to thy name.")
        }
        if words == 1 {
            return breakingSentences("Time's up. One word, and the rest left unsaid.")
        }
        return breakingSentences("Time's up. \(words) words, spoken against the clock.")
    }

    static func winLine() -> String {
        breakingSentences(draw(from: win, deck: &winDeck, last: &lastWin))
    }

    /// Classic: the board is empty, nothing was spelled, but the run still sings.
    static func clearWinLine() -> String {
        breakingSentences("The field is thine! Not a letter left unclaimed.")
    }

    /// Used when the player spent every text clue, then took every leftover letter from hint.
    static func copiedWinLine() -> String {
        breakingSentences("Congratulations! Thou hast successfully copied what I told thee, letter by letter.")
    }

    static func line(collectedBeyondSeed: Int, snakeLetters: Int, remaining: Int) -> String {
        if snakeLetters <= 1 {
            return breakingSentences("A single letter? And thou callest that a word?")
        }
        if collectedBeyondSeed <= 1 {
            let count = snakeLetters == 2 ? "Two" : "Three"
            return breakingSentences("\(count) letters, good sir? A jester spelleth better drunk.")
        }
        if remaining <= 2 {
            return breakingSentences(draw(from: nearMiss, deck: &nearDeck, last: &lastNear))
        }
        return breakingSentences(draw(from: farMiss, deck: &farDeck, last: &lastFar))
    }

    /// Shuffle through a bank; after a full pass, reshuffle and skip the line just used.
    private static func draw(from bank: [String], deck: inout [String], last: inout String?) -> String {
        if deck.isEmpty {
            deck = bank.shuffled()
            if deck.count > 1, deck.last == last {
                deck.swapAt(deck.count - 1, 0)
            }
        }
        let line = deck.removeLast()
        last = line
        return line
    }

    /// Puts each sentence on its own line. A comma also breaks, but only when the
    /// clause before it already has at least three words.
    private static func breakingSentences(_ text: String) -> String {
        var lines: [String] = []
        var current = ""
        for character in text {
            if character.isNewline {
                let trimmed = current.trimmingCharacters(in: .whitespaces)
                if !trimmed.isEmpty { lines.append(trimmed) }
                current = ""
                continue
            }
            current.append(character)
            let shouldBreak: Bool
            if ".!?".contains(character) {
                shouldBreak = true
            } else if character == "," {
                let clause = current.dropLast().trimmingCharacters(in: .whitespaces)
                shouldBreak = wordCount(clause) >= 3
            } else {
                shouldBreak = false
            }
            guard shouldBreak else { continue }
            let trimmed = current.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty { lines.append(trimmed) }
            current = ""
        }
        let leftover = current.trimmingCharacters(in: .whitespaces)
        if !leftover.isEmpty { lines.append(leftover) }
        return lines.joined(separator: "\n")
    }

    private static func wordCount(_ text: String) -> Int {
        text.split(whereSeparator: \.isWhitespace).count
    }
}
