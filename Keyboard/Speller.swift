// iOS's spelling checker, run off the main thread because its first answers
// can take a while.

import UIKit

private struct SystemSpelling: SpellingSource {
    let checker = UITextChecker()
    let language = UITextChecker.availableLanguages.first { $0 == Locale.current.identifier && $0.hasPrefix("en") } ?? "en_US"

    private func range(_ word: String) -> NSRange { NSRange(location: 0, length: word.utf16.count) }

    func isWord(_ word: String) -> Bool {
        checker.rangeOfMisspelledWord(in: word, range: range(word), startingAt: 0, wrap: false, language: language).location == NSNotFound
    }
    func guesses(for word: String) -> [String] { checker.guesses(forWordRange: range(word), in: word, language: language) ?? [] }
    func completions(of word: String) -> [String] { checker.completions(forPartialWordRange: range(word), in: word, language: language) ?? [] }
}

final class Speller: @unchecked Sendable {
    private struct Question: Equatable {
        var word: String
        var startsSentence: Bool
        var learned: Set<String>
    }

    private let queue = DispatchQueue(label: "speller", qos: .userInitiated)
    private lazy var spelling = SystemSpelling()  // only touched on `queue`
    private let lock = NSLock()
    private var newest = 0
    private var answered: (question: Question, guess: WordGuess)?
    private var lexicon: [String: String] = [:]
    private var yourWords: [String: String] = [:]

    /// Text replacements from Settings, and names from your contacts.
    func use(_ lexicon: UILexicon) {
        var found: [String: String] = [:]
        for entry in lexicon.entries where !entry.userInput.isEmpty { found[entry.userInput.lowercased()] = entry.documentText }
        lock.withLock { (self.lexicon, answered) = (found, nil) }
    }

    /// Your own list from the app, and the right spellings of words dictation gets wrong.
    func use(yourWords list: String, replacements: String) {
        let fixes = replacements.split(whereSeparator: \.isNewline).compactMap { $0.split(separator: "=").dropFirst().first }
        var found: [String: String] = [:]
        for word in list.split(whereSeparator: { $0.isNewline || $0 == "," }) + fixes {
            let word = word.trimmingCharacters(in: .whitespaces)
            if !word.isEmpty, !word.contains(" ") { found[word.lowercased()] = word }
        }
        lock.withLock { (yourWords, answered) = (found, nil) }
    }

    func warmUp() {
        queue.async { _ = self.spelling.isWord("hello"); _ = self.spelling.completions(of: "th") }
    }

    /// Answers on the main thread, unless a newer question comes first.
    func guess(_ word: String, startsSentence: Bool, learned: Set<String>, then: @escaping @MainActor (WordGuess) -> Void) {
        let question = Question(word: word, startsSentence: startsSentence, learned: learned)
        let number: Int = lock.withLock { () -> Int in
            newest += 1
            return newest
        }
        queue.async {
            guard self.lock.withLock({ self.newest == number }) else { return }
            let guess = self.answer(question)
            DispatchQueue.main.async {
                guard self.lock.withLock({ self.newest == number }) else { return }
                MainActor.assumeIsolated { then(guess) }
            }
        }
    }

    /// The answer right now, for when space is pressed. Gives up rather than
    /// make the key feel slow.
    func guessNow(_ word: String, startsSentence: Bool, learned: Set<String>) -> WordGuess? {
        let question = Question(word: word, startsSentence: startsSentence, learned: learned)
        if let answered = lock.withLock({ answered }), answered.question == question { return answered.guess }
        let done = DispatchSemaphore(value: 0)
        queue.async { _ = self.answer(question); done.signal() }
        guard done.wait(timeout: .now() + 0.12) == .success else { return nil }
        return lock.withLock { answered?.question == question ? answered?.guess : nil }
    }

    func isWord(_ word: String, then: @escaping @MainActor (Bool) -> Void) {
        queue.async {
            let known = self.spelling.isWord(word.replacingOccurrences(of: "’", with: "'"))
            DispatchQueue.main.async { MainActor.assumeIsolated { then(known) } }
        }
    }

    private func answer(_ question: Question) -> WordGuess {
        let shortcuts = lock.withLock { lexicon.merging(yourWords) { $1 } }
        let last = lock.withLock { answered }
        if let last, last.question == question { return last.guess }
        let guess = WordGuesser.guess(for: question.word, startsSentence: question.startsSentence, source: spelling,
                                      learned: question.learned, shortcuts: shortcuts)
        lock.withLock { answered = (question, guess) }
        return guess
    }
}
