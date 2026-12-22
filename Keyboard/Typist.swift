// Turns key presses into text the way Apple's keyboard does: autocorrect on
// space, the period shortcut, smart quotes, undoing a correction. No UIKit, so
// Tests can run it on a Mac.

import Foundation

/// The text field, as much of it as iOS shows a keyboard.
protocol TextTarget: AnyObject {
    var textBefore: String { get }
    var textAfter: String { get }
    func insert(_ text: String)
    func deleteBackward()
}

struct TypingOptions: Equatable {
    var autocorrect = true
    var periodShortcut = true
    var smartPunctuation = true
}

final class Typist {
    var options = TypingOptions()
    unowned let target: TextTarget
    /// Asked for a correction the moment a word ends.
    var correction: (_ word: String, _ startsSentence: Bool) -> String? = { _, _ in nil }
    /// A word was finished: the word, the one before it, and whether it was corrected.
    var onWord: (_ word: String, _ previous: String?, _ corrected: Bool) -> Void = { _, _, _ in }
    var onReject: (_ word: String) -> Void = { _ in }

    /// The last autocorrection, while Delete can still bring your spelling back.
    private(set) var undoableCorrection: (typed: String, corrected: String)?
    /// The last word it changed. Typing that word again means you wanted it.
    private var lastCorrection: (typed: String, corrected: String)?
    private var deletedCorrection = false
    private var addedSpace = false
    private var lastSpace = Date.distantPast

    init(target: TextTarget) { self.target = target }

    // MARK: - Reading

    /// The word being typed, or "" when the cursor isn't at the end of one.
    var currentWord: String {
        if let next = target.textAfter.first, Self.isWordCharacter(next) { return "" }
        let word = String(target.textBefore.reversed().prefix(while: Self.isWordCharacter).reversed())
        return String(word.drop { $0 == "'" || $0 == "’" })
    }

    /// Emails, links, handles and numbers are left as typed.
    var isPlainWord: Bool {
        let chunk = target.textBefore.reversed().prefix { !$0.isWhitespace }.reversed()
        let start = chunk.dropLast(currentWord.count)
        return !chunk.contains { $0.isNumber || "@/\\_#".contains($0) } && !(start.last == "." && start.count > 1)
    }

    /// The word before the current one, or nil at the start of a sentence.
    var previousWord: String? {
        let before = target.textBefore.dropLast(currentWord.count)
        let spaces = before.reversed().prefix(while: \.isWhitespace)
        if spaces.contains(where: \.isNewline) { return nil }
        let ending = before.dropLast(spaces.count).reversed().drop { ",;:".contains($0) }
        let word = String(ending.prefix(while: Self.isWordCharacter).reversed())
        return word.isEmpty ? nil : word
    }

    static func isWordCharacter(_ character: Character) -> Bool {
        character.isLetter || character == "'" || character == "’"
    }

    // MARK: - Typing

    func type(_ text: String, at now: Date = Date()) {
        undoableCorrection = nil
        if text == " " { return space(at: now) }
        lastSpace = .distantPast

        if let character = text.first, ".,?!;:)\"”—\n".contains(character) { finishWord() }
        // A space we added ourselves makes way for punctuation.
        if addedSpace, let character = text.first, ".,?!;:)".contains(character), target.textBefore.hasSuffix(" ") {
            target.deleteBackward()
        }
        addedSpace = false

        if options.smartPunctuation, text == "-", target.textBefore.hasSuffix("-"), !target.textBefore.hasSuffix("--") {
            target.deleteBackward()
            target.insert("—")
        } else {
            target.insert(options.smartPunctuation ? curled(text) : text)
        }
    }

    private func space(at now: Date) {
        if addedSpace, target.textBefore.hasSuffix(" ") {
            addedSpace = false
            return
        }
        let before = target.textBefore
        if options.periodShortcut, now.timeIntervalSince(lastSpace) < 0.6, before.hasSuffix(" "),
           let last = before.dropLast().last, last.isLetter || last.isNumber || ")”’\"'".contains(last) {
            target.deleteBackward()
            target.insert(". ")
            lastSpace = .distantPast
            return
        }
        finishWord()
        target.insert(" ")
        lastSpace = now
    }

    func delete() {
        addedSpace = false
        lastSpace = .distantPast
        // The first Delete after a correction only takes the space, and offers
        // your own spelling back.
        if let fix = undoableCorrection, !target.textBefore.hasSuffix(fix.corrected + " ") { undoableCorrection = nil }
        noteDeletion()
        target.deleteBackward()
    }

    private func noteDeletion() {
        guard let last = lastCorrection else { return }
        let before = target.textBefore
        if before.hasSuffix(last.corrected) || before.hasSuffix(last.corrected + " ") { deletedCorrection = true }
    }

    /// Holding Delete long enough goes word by word.
    func deleteWord() {
        undoableCorrection = nil
        addedSpace = false
        noteDeletion()
        let before = target.textBefore
        guard !before.isEmpty else { return target.deleteBackward() }
        let spaces = before.reversed().prefix(while: \.isWhitespace).count
        let word = before.dropLast(spaces).reversed().prefix { !$0.isWhitespace }.count
        for _ in 0..<max(spaces + word, 1) { target.deleteBackward() }
    }

    /// Replaces the current word with a suggestion, plus a space.
    func choose(_ suggestion: Suggestion) {
        let word = currentWord, previous = previousWord
        if suggestion.kind == .literal, !word.isEmpty { onReject(suggestion.text) }
        undoableCorrection = nil
        if suggestion.text != word {
            for _ in word { target.deleteBackward() }
            target.insert(options.smartPunctuation ? curled(suggestion.text) : suggestion.text)
        }
        target.insert(" ")
        addedSpace = true
        lastSpace = .distantPast
        onWord(suggestion.text, previous, false)
    }

    /// Something else changed the text: a dictation, a moved cursor.
    func reset() {
        undoableCorrection = nil
        addedSpace = false
        lastSpace = .distantPast
    }

    private func finishWord() {
        let word = currentWord
        guard !word.isEmpty, isPlainWord else { return }
        let previous = previousWord
        guard options.autocorrect, let fix = correction(word, previous == nil), fix != word else {
            onWord(word, previous, false)
            return
        }
        if let last = lastCorrection, last.typed.lowercased() == word.lowercased(), deletedCorrection {
            lastCorrection = nil
            onReject(word)
            onWord(word, previous, false)
            return
        }
        let fitted = options.smartPunctuation ? curled(fix) : fix
        for _ in word { target.deleteBackward() }
        target.insert(fitted)
        undoableCorrection = (word, fitted)
        lastCorrection = undoableCorrection
        deletedCorrection = false
        onWord(fix, previous, true)
    }

    /// Straight quotes to curly ones, opening or closing by what's before them.
    private func curled(_ text: String) -> String {
        if text == "\"" || text == "'" {
            let opening = target.textBefore.last.map { $0.isWhitespace || "([{“‘—".contains($0) } ?? true
            return text == "\"" ? (opening ? "“" : "”") : (opening ? "‘" : "’")
        }
        return text.count > 1 ? text.replacingOccurrences(of: "'", with: "’") : text
    }
}
