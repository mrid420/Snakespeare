//
//  WordLexicon.swift
//  Snakespeare
//

import Foundation
import NaturalLanguage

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

    /// Load the dictionary while the start menu is up so Time Attack does not hitch on tap.
    /// Do not walk playable-next-letters here: that path constructs NLTagger for many
    /// words and has aborted launch on a background fault queue.
    static func prewarm() {
        _ = bundled
    }

    private let root = Node()

    init(words: [String]) {
        for word in words {
            insert(word)
        }
        // So 3-letter words that live only in the hardcoded set still
        // have prefix paths for field bait and continuation checks.
        for word in Self.commonThreeLetterWords {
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

    /// Time Attack scoring. Length 3–12, not a run of one letter (`aaa`),
    /// and not three identical letters in a row (`xxiii`).
    /// Three-letter words may come from `words.txt` or `commonThreeLetterWords`.
    /// Longer words must be in the bundled dictionary. Proper names stay out.
    func isPlayableWord(_ letters: [Character]) -> Bool {
        guard letters.count >= 3, letters.count <= 12 else { return false }
        guard Set(letters).count >= 2 else { return false }
        guard !hasTripleLetterRun(letters) else { return false }
        let text = String(letters)
        if letters.count == 3 {
            guard isWord(letters) || Self.commonThreeLetterWords.contains(text) else { return false }
        } else {
            guard isWord(letters) else { return false }
        }
        if let cached = playableCache[text] { return cached }
        let allowed = !isProperName(text)
        playableCache[text] = allowed
        return allowed
    }

    /// `xxiii`, `xxxii` — any three identical letters in a row.
    private func hasTripleLetterRun(_ letters: [Character]) -> Bool {
        var run = 1
        for index in 1..<letters.count {
            if letters[index] == letters[index - 1] {
                run += 1
                if run >= 3 { return true }
            } else {
                run = 1
            }
        }
        return false
    }

    private var playableCache: [String: Bool] = [:]
    private let nameTagger = NLTagger(tagSchemes: [.nameType])

    private func isProperName(_ word: String) -> Bool {
        let tagged = word.capitalized
        nameTagger.string = tagged
        let (tag, _) = nameTagger.tag(at: tagged.startIndex, unit: .word, scheme: .nameType)
        switch tag {
        case .personalName, .placeName, .organizationName:
            return true
        default:
            return false
        }
    }

    func isPrefix(_ letters: [Character]) -> Bool {
        node(after: letters[...]) != nil
    }

    /// True when `prefix` is already a playable word or can still grow into one in `minLength...maxLength`.
    func canReachPlayableWord(_ prefix: [Character], minLength: Int, maxLength: Int) -> Bool {
        let key = "\(String(prefix))|\(minLength)|\(maxLength)"
        if let cached = reachCache[key] { return cached }
        guard let start = node(after: prefix[...]) else {
            reachCache[key] = false
            return false
        }
        let reachable = reachesPlayable(from: start, soFar: prefix, minLength: minLength, maxLength: maxLength)
        reachCache[key] = reachable
        return reachable
    }

    /// Next letters that stay on a path to a playable word.
    func playableNextLetters(after prefix: [Character], minLength: Int, maxLength: Int) -> [Character] {
        let key = "\(String(prefix))|\(minLength)|\(maxLength)"
        if let cached = nextLetterCache[key] { return cached }
        guard let start = node(after: prefix[...]) else {
            nextLetterCache[key] = []
            return []
        }
        let letters = start.children.keys.filter { letter in
            canReachPlayableWord(prefix + [letter], minLength: minLength, maxLength: maxLength)
        }
        let ordered = Array(letters)
        nextLetterCache[key] = ordered
        return ordered
    }

    private var reachCache: [String: Bool] = [:]
    private var nextLetterCache: [String: [Character]] = [:]

    private func reachesPlayable(from node: Node, soFar: [Character], minLength: Int, maxLength: Int) -> Bool {
        if soFar.count > maxLength { return false }
        if soFar.count >= minLength, node.isTerminal, isPlayableWord(soFar) {
            return true
        }
        if soFar.count >= maxLength { return false }
        for (letter, child) in node.children {
            if reachesPlayable(from: child, soFar: soFar + [letter], minLength: minLength, maxLength: maxLength) {
                return true
            }
        }
        return false
    }

    func hasExtensions(_ letters: [Character]) -> Bool {
        guard let node = node(after: letters[...]) else { return false }
        return !node.children.isEmpty
    }

    /// Up to three real dictionary completions of `prefix`, biased toward different next letters.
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

    /// A short, everyday playable completion of `prefix` in `minLength...maxLength`.
    /// Prefers common three-letter words, then shorter words. Nil when none exist.
    func easiestPlayableCompletion(after prefix: [Character], minLength: Int, maxLength: Int) -> [Character]? {
        guard minLength <= maxLength, let start = node(after: prefix[...]) else { return nil }
        var found: [[Character]] = []
        collectPlayable(
            from: start,
            soFar: prefix,
            minLength: minLength,
            maxLength: maxLength,
            into: &found
        )
        return found.min { easeRank($0) < easeRank($1) }
    }

    private func collectPlayable(
        from node: Node,
        soFar: [Character],
        minLength: Int,
        maxLength: Int,
        into found: inout [[Character]],
        limit: Int = 64
    ) {
        if found.count >= limit { return }
        if soFar.count > maxLength { return }
        if soFar.count >= minLength, node.isTerminal, isPlayableWord(soFar) {
            found.append(soFar)
        }
        if soFar.count >= maxLength { return }
        for (letter, child) in node.children {
            collectPlayable(
                from: child,
                soFar: soFar + [letter],
                minLength: minLength,
                maxLength: maxLength,
                into: &found,
                limit: limit
            )
            if found.count >= limit { return }
        }
    }

    /// Common 3-letter words first, then shorter words, then more distinct letters.
    private func easeRank(_ word: [Character]) -> (Int, Int, Int) {
        let common3 = (word.count == 3 && Self.commonThreeLetterWords.contains(String(word))) ? 0 : 1
        return (common3, word.count, -Set(word).count)
    }

    private func randomCompletion(from start: Node, soFar: [Character], minLength: Int, maxLength: Int) -> [Character]? {
        var node = start
        var word = soFar
        if word.count > maxLength { return nil }
        for _ in 0 ..< 16 {
            if node.isTerminal, word.count >= minLength, word.count <= maxLength, node.children.isEmpty {
                return isPlayableWord(word) ? word : nil
            }
            if node.isTerminal, word.count >= minLength, word.count <= maxLength, Double.random(in: 0 ..< 1) < 0.4 {
                if isPlayableWord(word) { return word }
            }
            if word.count >= maxLength {
                return node.isTerminal && word.count >= minLength && isPlayableWord(word) ? word : nil
            }
            guard let next = weightedChild(of: node) else {
                return node.isTerminal && word.count >= minLength && word.count <= maxLength && isPlayableWord(word) ? word : nil
            }
            word.append(next.0)
            node = next.1
        }
        return node.isTerminal && word.count >= minLength && word.count <= maxLength && isPlayableWord(word) ? word : nil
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

    /// Everyday English three-letter words. Particles, names, and dictionary fluff stay out.
    private static let commonThreeLetterWords: Set<String> = [
        "ace", "act", "add", "ado", "aft", "age", "ago", "aha", "aid", "aim", "air",
        "ale", "all", "and", "ant", "any", "ape", "apt", "arc", "are", "ark", "arm",
        "art", "ash", "ask", "ate", "awe", "axe",
        "bad", "bag", "ban", "bar", "bat", "bay", "bed", "bee", "beg", "bet", "bid",
        "big", "bin", "bit", "boa", "bog", "boo", "bop", "bow", "box", "boy", "bra",
        "bud", "bug", "bum", "bun", "bus", "but", "buy", "bye",
        "cab", "cad", "cam", "can", "cap", "car", "cat", "caw", "cob", "cod", "cog",
        "con", "coo", "cop", "cot", "cow", "coy", "cry", "cub", "cud", "cue", "cup",
        "cut",
        "dab", "dad", "dam", "day", "den", "dew", "did", "die", "dig", "dim", "din",
        "dip", "doc", "doe", "dog", "don", "dot", "dry", "dub", "dud", "due", "dug",
        "duh", "dye",
        "ear", "eat", "ebb", "eel", "egg", "ego", "elf", "elk", "elm", "emu", "end",
        "eon", "era", "eve", "ewe", "eye",
        "fad", "fan", "far", "fat", "fax", "fed", "fee", "fen", "few", "fib", "fig",
        "fin", "fir", "fit", "fix", "flu", "fly", "fob", "foe", "fog", "for", "fox",
        "fro", "fry", "fun", "fur",
        "gab", "gag", "gap", "gas", "gay", "gel", "gem", "get", "gig", "gin", "gnu",
        "gob", "god", "got", "gum", "gun", "gut", "guy", "gym",
        "had", "hag", "ham", "has", "hat", "hay", "hem", "hen", "her", "hex", "hey",
        "hid", "him", "hip", "his", "hit", "hob", "hog", "hop", "hot", "how", "hub",
        "hue", "hug", "huh", "hum", "hut",
        "ice", "icy", "ill", "imp", "ink", "inn", "ion", "ire", "irk", "its", "ivy",
        "jab", "jag", "jam", "jar", "jaw", "jay", "jet", "jig", "job", "jog", "jot",
        "joy", "jug",
        "keg", "ken", "key", "kid", "kin", "kit",
        "lab", "lad", "lag", "lap", "law", "lax", "lay", "led", "leg", "let", "lid",
        "lie", "lip", "lit", "lob", "log", "lot", "low", "lox",
        "mad", "man", "map", "mar", "mat", "maw", "may", "men", "met", "mid", "mix",
        "mob", "mod", "mom", "moo", "mop", "mow", "mud", "mug", "mum",
        "nab", "nag", "nap", "net", "new", "nib", "nil", "nip", "nit", "nix", "nod",
        "nor", "not", "now", "nun", "nut",
        "oak", "oar", "oat", "odd", "ode", "off", "oft", "ohm", "oil", "old", "one",
        "orb", "ore", "our", "out", "ova", "owe", "owl", "own",
        "pad", "pal", "pan", "pap", "par", "pat", "paw", "pay", "pea", "pee", "peg", "pen",
        "pep", "per", "pet", "pew", "pie", "pig", "pin", "pip", "pit", "ply", "pod",
        "poi", "pop", "pot", "pow", "pox", "pro", "pry", "pub", "pug", "pun", "pup",
        "pus", "put",
        "rad", "rag", "ram", "ran", "rap", "rat", "raw", "ray", "red", "ref", "rep",
        "rib", "rid", "rig", "rim", "rip", "rob", "rod", "roe", "rot", "row", "rub",
        "rue", "rug", "rum", "run", "rut", "rye",
        "sac", "sad", "sag", "sap", "sat", "saw", "sax", "say", "sea", "see", "set",
        "sew", "she", "shy", "sin", "sip", "sir", "sis", "sit", "six", "ski", "sky",
        "sly", "sob", "sod", "son", "sop", "sot", "sow", "soy", "spa", "spy", "sty",
        "sub", "sue", "sum", "sun", "sup",
        "tab", "tad", "tag", "tan", "tap", "tar", "tat", "tax", "tea", "ten", "the",
        "thy", "tic", "tie", "tin", "tip", "toe", "ton", "too", "top", "tot", "tow",
        "toy", "try", "tub", "tug", "tux", "two",
        "ugh", "ump", "urn", "use",
        "van", "vat", "vet", "vex", "via", "vie", "vim", "vow",
        "wad", "wag", "wan", "war", "was", "wax", "way", "web", "wed", "wee", "wet",
        "who", "why", "wig", "win", "wit", "woe", "wok", "won", "woo", "wow",
        "yak", "yam", "yap", "yaw", "yay", "yea", "yen", "yes", "yet", "yew", "yip",
        "you", "yuk", "yum",
        "zap", "zen", "zig", "zip", "zit", "zoo",
    ]
}
