// Decides what a half-typed or misspelled word was meant to be. No UIKit, so
// Tests can run it on a Mac. The spelling itself comes from iOS.

import Foundation

protocol SpellingSource {
    func isWord(_ word: String) -> Bool
    /// Best first.
    func guesses(for word: String) -> [String]
    func completions(of word: String) -> [String]
}

struct Suggestion: Equatable {
    enum Kind { case literal, correction, word }
    var text: String
    var kind: Kind
}

struct WordGuess: Equatable {
    var suggestions: [Suggestion] = []
    /// What space or punctuation will turn the word into.
    var correction: String?
}

enum WordGuesser {
    static func guess(for typed: String, startsSentence: Bool, source: SpellingSource,
                      learned: Set<String> = [], shortcuts: [String: String] = [:]) -> WordGuess {
        let word = typed.replacingOccurrences(of: "’", with: "'")
        let lower = word.lowercased()
        guard !lower.isEmpty else { return WordGuess() }

        let shouting = word.count > 1 && word == word.uppercased() && word != lower
        let capitalized = !shouting && word.first!.isUppercase
        let mixedCase = !shouting && word.dropFirst().contains(where: \.isUppercase)
        func matchCase(_ text: String) -> String {
            shouting ? text.uppercased() : capitalized ? text.prefix(1).uppercased() + text.dropFirst() : text
        }

        let known = learned.contains(lower) || KnownWords.slang.contains(lower) || source.isWord(lower) || (capitalized && source.isWord(word))
        let completions = source.completions(of: lower).filter { $0.lowercased() != lower }
        let guesses = source.guesses(for: lower).filter { $0 != lower }
        var correction: String?

        if learned.contains(lower) || mixedCase {
            // Leave it alone.
        } else if let full = shortcuts[lower], full.lowercased() != lower || !source.isWord(lower) {
            // A name you know gets its capital. Never take a capital away.
            correction = full.lowercased() == lower && (capitalized || shouting) ? nil : full
        } else if KnownWords.slang.contains(lower) || KnownWords.names.contains(lower) {
            // Fine as it is.
        } else if let fixed = alwaysFixed[lower] {
            correction = matchCase(fixed)
        } else if capitalized, !startsSentence {
            // A capital you typed yourself is probably a name.
        } else if let fixed = KnownWords.misspellings[lower] {
            correction = matchCase(fixed)
        } else if !known {
            // Not a word it knows. That's usually a name or slang, so only fix
            // it when a finger clearly slipped.
            correction = guesses.prefix(4).first { isSafe($0, for: lower) }.map(matchCase)
        }
        if correction == word { correction = nil }

        // Apple's order: what you typed, then the best guess, then another.
        var others: [String] = []
        let yours = lower.count < 3 ? [] : shortcuts.filter { $0.key.hasPrefix(lower) && $0.key != lower && $0.value.lowercased() == $0.key }.values.sorted()
            + learned.filter { $0.hasPrefix(lower) && $0 != lower && shortcuts[$0] == nil }.sorted().map(matchCase)
        // An unknown word's likeliest fix first, so it's one tap away.
        let close = known || lower.count < 4 ? [] : guesses.prefix(3).filter { cost(of: lower, becoming: $0.lowercased()) <= 0.8 }.prefix(1)
        let rest = close + completions + guesses
        for text in yours.prefix(1) + rest.map(matchCase) {
            if text != word, text != correction, !others.contains(text) { others.append(text) }
        }
        var suggestions = [Suggestion(text: typed, kind: .literal)]
        if let correction { suggestions.append(Suggestion(text: correction, kind: .correction)) }
        suggestions += others.map { Suggestion(text: $0, kind: .word) }
        return WordGuess(suggestions: Array(suggestions.prefix(3)), correction: correction)
    }

    /// Fixed even though some of these are words ("wont", "cant").
    private static let alwaysFixed: [String: String] = {
        var fixes = ["i": "I", "im": "I'm", "ive": "I've", "wont": "won't", "cant": "can't"]
        for word in ["i'm", "i've", "i'll", "i'd"] { fixes[word] = "I" + word.dropFirst() }
        for word in ["don't", "didn't", "doesn't", "isn't", "aren't", "wasn't", "weren't", "hasn't", "haven't",
                     "hadn't", "couldn't", "shouldn't", "wouldn't", "that's", "what's", "you're", "they're",
                     "you've", "they've", "we've", "you'll", "they'll", "there's", "who's", "y'all"] {
            fixes[word.replacingOccurrences(of: "'", with: "")] = word
        }
        return fixes
    }()

    // MARK: - How likely a slip is

    private static func isSafe(_ guess: String, for typed: String) -> Bool {
        let meant = guess.lowercased()
        // Never turn one name into another.
        if guess != meant, typed != meant, !KnownWords.datesWithCapitals.contains(meant) { return false }
        // "okayy" and "pleaseee" are on purpose.
        if typed.hasPrefix(meant), let last = meant.last, typed.dropFirst(meant.count).allSatisfy({ $0 == last }) { return typed == meant }
        return isSlip(typed: typed, meant: meant)
    }

    /// Longer words can be further off, because fewer other words are close.
    /// Names are mostly short, so short words need to match closely.
    static func isSlip(typed: String, meant: String) -> Bool {
        guard !meant.contains(" "), !meant.contains("-") else { return false }
        if typed == meant { return true }  // only a capital was missing
        guard typed.first == meant.first else { return false }
        let limit = typed.count < 5 ? 0.1 : typed.count < 7 ? 0.5 : typed.count < 9 ? 0.8 : 1.3
        return cost(of: typed, becoming: meant) <= limit
    }

    /// Edit distance where the mistakes thumbs make cost less: hitting the key
    /// next door, swapping two letters, or missing an apostrophe.
    static func cost(of typed: String, becoming meant: String) -> Double {
        let a = Array(typed), b = Array(meant)
        guard !a.isEmpty, !b.isEmpty else { return Double(max(a.count, b.count)) }
        var table = Array(repeating: Array(repeating: 0.0, count: b.count + 1), count: a.count + 1)
        for i in 1...a.count { table[i][0] = Double(i) * 0.8 }
        for j in 1...b.count { table[0][j] = table[0][j - 1] + (b[j - 1] == "'" ? 0.1 : 0.8) }
        for i in 1...a.count {
            for j in 1...b.count {
                let same = a[i - 1] == b[j - 1]
                let swap = same ? 0 : areNeighbors(a[i - 1], b[j - 1]) ? 0.5 : 1
                let extra = i > 1 && a[i - 1] == a[i - 2] ? 0.3 : 0.8
                let missing = b[j - 1] == "'" ? 0.1 : j > 1 && b[j - 1] == b[j - 2] ? 0.3 : 0.8
                var best = min(table[i - 1][j - 1] + swap, table[i - 1][j] + extra, table[i][j - 1] + missing)
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { best = min(best, table[i - 2][j - 2] + 0.5) }
                table[i][j] = best
            }
        }
        return table[a.count][b.count]
    }

    private static let positions: [Character: (x: Double, y: Double)] = {
        var positions: [Character: (Double, Double)] = [:]
        for (y, row) in [("qwertyuiop", 0.0), ("asdfghjkl", 0.5), ("zxcvbnm", 1.5)].enumerated() {
            for (x, letter) in row.0.enumerated() { positions[letter] = (Double(x) + row.1, Double(y)) }
        }
        return positions
    }()

    private static func areNeighbors(_ a: Character, _ b: Character) -> Bool {
        guard let p = positions[a], let q = positions[b] else { return false }
        return hypot(p.x - q.x, p.y - q.y) < 1.3
    }
}
